#!/usr/bin/env python3
"""E100-r01 S5 cell: N independent fresh sessions on one freshly loaded B002 engine.

Each client sends one fixed ~8K-token prompt and up to 128 greedy tokens. Client 0 is the
same prompt in every cell/repetition (the 1-client parity control); clients 1..N-1 use a
different corpus offset and system marker so no cross-client prefix is shared. All
requests are released together; TTFT is send-to-first-token, completion is send-to-last.
"""
import argparse
import json
import os
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

E040 = Path("/home/trav/p100-research/e040/research/reproduction/E040")
sys.path.insert(0, str(E040))
from s4_fixture import SYSTEM_A, chat, corpus, http_json, port_free, stream_chat, sha256_file, sha256_text

ASK = ("\n\nNapiši obsežen Python modul z razredom Sklad in metodami push, pop, peek ter "
       "vsaj 200 vrstic kode. Vrni samo kodo.")
CHARS = 29206   # ~8,192 tokens on the S4 calibration


def gpu_mem():
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-gpu=index,memory.used", "--format=csv,noheader,nounits"],
            text=True, timeout=5)
        return [int(x.split(",")[1]) for x in out.strip().splitlines() if "," in x]
    except Exception:
        return []


def telemetry(path, stop):
    import shutil
    with open(path, "w", encoding="utf-8") as f:
        f.write("t,gpu0_mib,gpu1_mib,gpu0_util,gpu1_util,gpu0_w,gpu1_w,gpu0_c,gpu1_c,ram_used_mib,ram_avail_mib\n")
        while not stop.is_set():
            try:
                q = subprocess.check_output(
                    ["nvidia-smi", "--query-gpu=index,memory.used,utilization.gpu,power.draw,temperature.gpu",
                     "--format=csv,noheader,nounits"], text=True, timeout=5).strip().splitlines()
                v = [x.split(",") for x in q if "," in x]
                mem = [int(v[i][1]) for i in range(len(v))]
                util = [int(v[i][2]) for i in range(len(v))]
                pw = [float(v[i][3]) for i in range(len(v))]
                tc = [int(v[i][4]) for i in range(len(v))]
                free = subprocess.check_output(["free", "-m"], text=True, timeout=5).splitlines()[1].split()
                f.write(f"{time.time():.2f},{mem[0]},{mem[1] if len(mem)>1 else 0},{util[0]},{util[1] if len(util)>1 else 0},"
                        f"{pw[0]},{pw[1] if len(pw)>1 else 0},{tc[0]},{tc[1] if len(tc)>1 else 0},{free[2]},{free[6] if len(free)>6 else 0}\n")
            except Exception:
                pass
            time.sleep(0.5)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--worktree", required=True)
    ap.add_argument("--exe", required=True)
    ap.add_argument("--out-root", required=True)
    ap.add_argument("--clients", type=int, required=True, choices=(1, 2, 4))
    ap.add_argument("--rep", type=int, required=True)
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--strata-dir", required=True)
    ap.add_argument("--shared-profile", required=True)
    ap.add_argument("--placement", required=True)
    ap.add_argument("--dyn", default="15")
    ap.add_argument("--max-new", type=int, default=128)
    ap.add_argument("--model", default="strata")
    args = ap.parse_args()
    if not port_free(args.port):
        raise SystemExit(f"port {args.port} busy")
    run = Path(args.out_root) / f"cell-{args.clients}" / f"rep-{args.rep:02d}"
    run.mkdir(parents=True, exist_ok=True)
    profile = json.load(open(args.shared_profile, encoding="utf-8"))
    profile["exe"] = args.exe
    profile["cwd"] = str(Path(args.worktree) / "engine")
    profile["log"] = str(run / "engine.log")
    profile["port"] = args.port
    profile["api_key"] = "none"
    env = profile.setdefault("env", {})
    env["FNX_PROF"] = "0"
    env["FNX_EXPERT_PROFILE"] = args.placement
    env["FNX_EXPERT_DYN_GIB"] = str(args.dyn)
    cfg = run / "profile.json"
    json.dump(profile, open(cfg, "w", encoding="utf-8"), indent=1)
    (run / "commands.txt").write_text(
        f"# E100-r01 {time.strftime('%Y-%m-%dT%H:%M:%S%z')}\n"
        f"clients={args.clients} rep={args.rep} port={args.port}\n"
        f"exe={args.exe} sha256={sha256_file(args.exe)}\n"
        f"worktree={args.worktree} profile={sha256_file(cfg)}\n"
        f"strata={args.strata_dir}\n", encoding="utf-8")
    url = f"http://127.0.0.1:{args.port}"
    rec = {"clients": args.clients, "rep": args.rep, "port": args.port,
           "exe": args.exe, "exe_sha256": sha256_file(args.exe),
           "started": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "requests": [], "errors": [],
           "valid": False}
    stop = threading.Event()
    tel = threading.Thread(target=telemetry, args=(run / "telemetry.csv", stop), daemon=True)
    tel.start()
    server_log = open(run / "server.log", "w", encoding="utf-8")
    proc = subprocess.Popen(["bash", "run.sh", str(run), "--port", str(args.port), "--config", str(cfg),
                             "--strata", args.strata_dir], cwd=args.worktree, stdout=server_log,
                            stderr=subprocess.STDOUT, start_new_session=True)
    try:
        t_load = time.time()
        while True:
            if proc.poll() is not None:
                raise SystemExit("server exited during load")
            try:
                if http_json(url, "/health", timeout=5).get("loaded"):
                    break
            except Exception:
                pass
            if time.time() - t_load > 1800:
                raise SystemExit("load timeout")
            time.sleep(5)
        rec["load_s"] = round(time.time() - t_load, 1)
        rec["gpu_after_load_mib"] = gpu_mem()
        barrier = threading.Barrier(args.clients)
        results = [None] * args.clients
        texts = [None] * args.clients

        def worker(i):
            try:
                text = corpus(args.strata_dir, CHARS, i * 1000)
                messages = [{"role": "system", "content": SYSTEM_A + f" [client {i}]"},
                            {"role": "user", "content": text + ASK}]
                barrier.wait(timeout=120)
                r = stream_chat(url, messages, args.max_new, args.model)
                results[i] = r
                texts[i] = r.get("text")
            except Exception as e:
                rec["errors"].append({"client": i, "error": repr(e)})

        threads = [threading.Thread(target=worker, args=(i,), daemon=True) for i in range(args.clients)]
        t_cell = time.time()
        for th in threads:
            th.start()
        for th in threads:
            th.join(timeout=1200)
        wall = time.time() - t_cell
        gen = 0
        for i, r in enumerate(results):
            if not r:
                continue
            t = r.get("timings") or {}
            u = r.get("usage") or {}
            g = int((u.get("completion_tokens") or t.get("predicted_n") or 0))
            gen += g
            rec["requests"].append({
                "client": i, "ttft_s": r.get("ttft_s"), "wall_s": r.get("wall_s"),
                "text_sha256": sha256_text(r.get("text") or ""), "text": r.get("text"),
                "finish": r.get("finish"), "usage": u,
                "cache_n": t.get("cache_n"), "prompt_n": t.get("prompt_n"),
                "predicted_n": t.get("predicted_n"), "predicted_ms": t.get("predicted_ms"),
                "decode_tok_s": (t.get("predicted_n") / (t.get("predicted_ms") / 1000.0)
                                 if t.get("predicted_ms") else None)})
        rec["wall_s"] = round(wall, 3)
        rec["generated_tokens"] = gen
        rec["aggregate_tok_s"] = round(gen / wall, 3) if wall > 0 else None
        rec["cache_n"] = [x.get("cache_n") for x in rec["requests"]]
        rec["valid"] = not rec["errors"] and len(rec["requests"]) == args.clients
    finally:
        try:
            if proc.poll() is None:
                os.killpg(os.getpgid(proc.pid), signal.SIGINT)
                for _ in range(180):
                    if proc.poll() is not None:
                        break
                    time.sleep(1)
                if proc.poll() is None:
                    os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
                    time.sleep(5)
                if proc.poll() is None:
                    os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait(timeout=60)
        stop.set()
        tel.join(timeout=5)
        server_log.close()
        rec["gpu_after_mib"] = gpu_mem()
        rec["ended"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
        json.dump(rec, open(run / "result.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    print(json.dumps({k: rec.get(k) for k in ("clients", "rep", "load_s", "wall_s",
                                             "generated_tokens", "aggregate_tok_s", "cache_n", "valid")},
                     ensure_ascii=False))
    return 0 if rec["valid"] else 1


if __name__ == "__main__":
    sys.exit(main())
