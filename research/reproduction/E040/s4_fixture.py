#!/usr/bin/env python3
"""S4 fixed-prefix/replay fixture: full re-prefill vs parked-conversation reuse.

One observation per invocation. The script starts the engine through the repository's
run.sh, waits for /health, runs a preamble and exactly one measured streaming request,
stops the server and writes result.json, engine logs and telemetry under --out-root.

The measured prompt is byte-identical in both modes; only the engine's prefix state
differs:

  park  preamble reads the measured conversation (system A + corpus), a short
        unrelated request parks it, and the measured follow-up restores it from the
        conversation cache, then reads the tail.
  full  preamble reads an unrelated conversation with the same corpus but a different
        system message, so the cached prefix diverges at token 0; the same short
        unrelated request parks it, and the measured follow-up is read from zero.

Both preambles read one long prompt (same corpus, different first message) and one
short distractor, so the expert cache is warmed to the same depth in both modes. The
measured request is the only timed one; the base read is untimed in both modes.

Measured fields: streaming TTFT (send -> first content/reasoning delta), the server's
llama.cpp-style timings (cache_n = reused prompt tokens, prompt_n = evaluated prompt
tokens, prompt_ms), the engine's own "prompt N tokens = R reused + E read in X ms"
line and, for park, its "restored N tokens in X ms" line. A repeat of the measured
prompt on the now-live conversation is recorded as exploratory (live reuse, S4
repeated prefix); it is not part of the paired claim.

Usage (one observation):
  python3 s4_fixture.py --worktree /home/trav/p100-research/e040 \
    --out-root /home/trav/p100-research/artifacts/E040/r01 \
    --strata-dir /home/trav/inference/scream-flash-next/strata-v0.2.9 \
    --shared-profile /home/trav/inference/scream-flash-next/profile.json \
    --stratum 8k --mode park --pair 1 --port 18241
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

STRATA_V029 = "c62d5e3a15b40ea51c96aae9e8d36928965f53ab"
CHARS_FOR_TOKENS = {2048: 8336, 8192: 29206, 32768: 105690}
# chars of the corpus that render to the target prompt tokens, solved with tools/strata_tokenizer.py on
# the pinned Strata checkout (the tokenizer encoding of the chat prompt is 2 tokens below the server's
# for the smoke prompt: 1605 vs 1607, so the strata land within a few tokens). Other targets fall back
# to the first window's ratio (3.565 chars/token at 29206 chars).
SYSTEM_A = "Si natančen pomočnik. Odgovarjaš kratko, v slovenščini."
SYSTEM_B = "Si natančen pomočnik. Odgovarjaš kratko, v slovenščini. [predloga B]"
DISTRACTOR = "Si pomočnik. Odgovori samo s številom."
BASE_ASK = "\n\nOdgovori samo z: V redu."
FOLLOWUP = ("Na kratko: katera datoteka se v besedilu pojavi prva? "
            "Odgovori samo z njenim imenom.")
FIXED_ASSISTANT = "V redu."

EVENT_RESTORED = re.compile(r"conversation cache: restored (\d+) tokens in ([\d.]+) ms")
EVENT_PARKED = re.compile(r"conversation cache: parked (\d+) tokens in ([\d.]+) ms")
EVENT_EVICTED = re.compile(r"conversation cache: evicted (\d+) tokens")
LINE_READ = re.compile(r"prompt (\d+) tokens = (\d+) reused \+ (\d+) read in ([\d.]+) ms")


def log(*a):
    try:
        print(time.strftime("%H:%M:%S"), *a, flush=True)
    except (BrokenPipeError, OSError):
        pass   # the schedule's tee may be gone; result.json is the record


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def sha256_text(t):
    return hashlib.sha256(t.encode("utf-8")).hexdigest()


def corpus(root, chars, skip=0):
    """docs/*.md then src/**/*.cpp in path order, each under a '=== path ===' line (as bench.py)."""
    root = Path(root)
    files = sorted(root.glob("docs/*.md"), key=lambda p: p.parts) + \
        sorted(root.glob("src/**/*.cpp"), key=lambda p: p.parts)
    parts, total = [], 0
    for f in files:
        t = f.read_text(encoding="utf-8", errors="replace")
        parts.append(f"\n\n=== {f.relative_to(root).as_posix()} ===\n{t}")
        total += len(parts[-1])
        if total >= chars + skip:
            break
    text = "".join(parts)[skip:skip + chars]
    if len(text) < chars:
        raise SystemExit(f"corpus under {root} has fewer than {chars + skip} characters")
    return text


def http_json(url, path, body=None, timeout=600):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url.rstrip("/") + path, data=data, method="POST" if body is not None else "GET",
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def chat(url, messages, max_tokens, model, timeout=900):
    body = {"model": model, "messages": messages, "max_tokens": max_tokens,
            "temperature": 0.0, "reasoning_effort": "none", "stream": False}
    t0 = time.time()
    out = http_json(url, "/v1/chat/completions", body, timeout)
    wall = time.time() - t0
    choice = (out.get("choices") or [{}])[0]
    return {"wall_s": round(wall, 3),
            "text": ((choice.get("message") or {}).get("content") or ""),
            "reasoning": ((choice.get("message") or {}).get("reasoning_content") or ""),
            "finish": choice.get("finish_reason"),
            "usage": out.get("usage"),
            "timings": out.get("timings")}


def stream_chat(url, messages, max_tokens, model, timeout=900):
    """Stream one reply; TTFT is measured from just before sending to the first non-empty delta."""
    body = {"model": model, "messages": messages, "max_tokens": max_tokens, "temperature": 0.0,
            "reasoning_effort": "none", "stream": True}
    data = json.dumps(body).encode()
    req = urllib.request.Request(url.rstrip("/") + "/v1/chat/completions", data=data,
                                 headers={"Content-Type": "application/json"})
    t0 = time.time()
    ttft = None
    text, reasoning, chunks = [], [], 0
    usage = None
    timings = None
    finish = None
    with urllib.request.urlopen(req, timeout=timeout) as r:
        for raw in r:
            line = raw.decode("utf-8", "replace").strip()
            if not line.startswith("data: "):
                continue
            payload = line[6:]
            if payload == "[DONE]":
                break
            try:
                ev = json.loads(payload)
            except ValueError:
                continue
            chunks += 1
            if ev.get("usage"):
                usage = ev["usage"]
            if ev.get("timings"):
                timings = ev["timings"]
            for ch in ev.get("choices") or []:
                if ch.get("finish_reason"):
                    finish = ch["finish_reason"]
                d = ch.get("delta") or {}
                c, rc = d.get("content") or "", d.get("reasoning_content") or ""
                if ttft is None and (c or rc):
                    ttft = time.time() - t0
                if c:
                    text.append(c)
                if rc:
                    reasoning.append(rc)
    wall = time.time() - t0
    return {"wall_s": round(wall, 3),
            "ttft_s": None if ttft is None else round(ttft, 4),
            "text": "".join(text), "reasoning": "".join(reasoning),
            "finish": finish, "usage": usage, "timings": timings, "chunks": chunks}


def read_new_log(path, offset):
    try:
        with open(path, "rb") as f:
            f.seek(offset)
            data = f.read()
    except OSError:
        return [], offset
    lines = data.decode("utf-8", "replace").splitlines()
    return [ln for ln in lines if ln.strip()], offset + len(data)


def interesting(lines):
    out = []
    for ln in lines:
        if ("conversation cache:" in ln or "sfnx: slot" in ln or LINE_READ.search(ln)
                or "prefetch probe" in ln or "K/V pool" in ln):
            out.append(ln)
    return out


def events(lines):
    ev = {"restored": [], "parked": [], "evicted": [], "reads": []}
    for ln in lines:
        m = EVENT_RESTORED.search(ln)
        if m:
            ev["restored"].append({"tokens": int(m.group(1)), "ms": float(m.group(2))})
        m = EVENT_PARKED.search(ln)
        if m:
            ev["parked"].append({"tokens": int(m.group(1)), "ms": float(m.group(2))})
        m = EVENT_EVICTED.search(ln)
        if m:
            ev["evicted"].append({"tokens": int(m.group(1))})
        m = LINE_READ.search(ln)
        if m:
            ev["reads"].append({"prompt": int(m.group(1)), "reused": int(m.group(2)),
                                "evaluated": int(m.group(3)), "ms": float(m.group(4))})
    return ev


def port_free(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        s.bind(("127.0.0.1", port))
        return True
    except OSError:
        return False
    finally:
        s.close()


class Telemetry(threading.Thread):
    def __init__(self, path, stop):
        super().__init__(daemon=True)
        self.path, self.stop_ev = path, stop

    def run(self):
        with open(self.path, "w", encoding="utf-8") as f:
            while not self.stop_ev.is_set():
                try:
                    out = subprocess.run(
                        ["nvidia-smi", "--query-gpu=index,memory.used,utilization.gpu,clocks.sm,temperature.gpu,power.draw",
                         "--format=csv,noheader,nounits"], capture_output=True, text=True, timeout=5).stdout.strip()
                    f.write(f"{time.time():.3f};{out.replace(chr(10), ';')}\n")
                    f.flush()
                except Exception:
                    pass
                self.stop_ev.wait(1.0)


def gpu_memory():
    try:
        out = subprocess.run(["nvidia-smi", "--query-gpu=index,memory.used", "--format=csv,noheader,nounits"],
                             capture_output=True, text=True, timeout=5).stdout.strip()
        return [int(ln.split(",")[1]) for ln in out.splitlines() if ln.strip()]
    except Exception:
        return []


def main():
    ap = argparse.ArgumentParser(description="S4 fixed-prefix/replay fixture (one observation).")
    ap.add_argument("--worktree", required=True, help="engine worktree to run run.sh from")
    ap.add_argument("--out-root", required=True, help="artifacts root; the observation dir is created under it")
    ap.add_argument("--strata-dir", required=True, help="pinned Strata v0.2.9 checkout (corpus + server)")
    ap.add_argument("--shared-profile", required=True, help="shared lab profile.json to start from")
    ap.add_argument("--placement", default="/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin")
    ap.add_argument("--dyn", default="15")
    ap.add_argument("--extra-env", action="append", default=[], metavar="K=V",
                    help="profile env override for a diagnostic arm (applied to both arms)")
    ap.add_argument("--dump-first-logits", action="store_true",
                    help="set FNX_DUMP_FIRST_LOGITS=PATH so the engine writes each request's first-token logits")
    ap.add_argument("--reload-probe", action="store_true",
                    help="set FNX_RELOAD_PROBE=PATH (the I044 diagnostic save/load probe)")
    ap.add_argument("--exe", default=None, help="engine binary (default <worktree>/build/split/strata-split-2)")
    ap.add_argument("--model", default="strata")
    ap.add_argument("--stratum", required=True, choices=("8k", "32k", "smoke"))
    ap.add_argument("--tokens", type=int, default=0, help="target prompt tokens (overrides --stratum; smoke)")
    ap.add_argument("--mode", required=True, choices=("full", "park"))
    ap.add_argument("--pair", type=int, required=True)
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--max-new", type=int, default=64)
    ap.add_argument("--repeat", action="store_true", default=True,
                    help="also send the measured prompt again on the live conversation (exploratory)")
    args = ap.parse_args()

    target = args.tokens or {"8k": 8192, "32k": 32768}.get(args.stratum, 2048)
    chars = CHARS_FOR_TOKENS.get(target) or int(round(target * 3.565))
    wt = Path(args.worktree).resolve()
    exe = Path(args.exe or wt / "build/split/strata-split-2")
    if not exe.is_file():
        raise SystemExit(f"engine binary not found: {exe}")
    if not port_free(args.port):
        raise SystemExit(f"port {args.port} is not free")

    tag = f"{args.stratum}/pair-{args.pair:02d}/{args.mode}"
    run = Path(args.out_root) / tag
    run.mkdir(parents=True, exist_ok=True)
    result_path = run / "result.json"
    started = time.strftime("%Y-%m-%dT%H:%M:%S%z")

    corpus_text = corpus(args.strata_dir, chars, 0)
    system_used = SYSTEM_A if args.mode == "park" else SYSTEM_B
    base_msgs = [{"role": "system", "content": system_used},
                 {"role": "user", "content": corpus_text + BASE_ASK}]
    measured_msgs = [{"role": "system", "content": SYSTEM_A},
                     {"role": "user", "content": corpus_text + BASE_ASK},
                     {"role": "assistant", "content": FIXED_ASSISTANT},
                     {"role": "user", "content": FOLLOWUP}]
    distractor = [{"role": "system", "content": DISTRACTOR},
                  {"role": "user", "content": f"Koliko je {17 + args.pair} krat {23 + args.pair}? "
                                              "Odgovori samo s številom."}]

    profile = json.load(open(args.shared_profile, encoding="utf-8"))
    profile["exe"] = str(exe)
    profile["cwd"] = str(wt / "engine")
    profile["log"] = str(run / "engine.log")
    profile["port"] = args.port
    profile["api_key"] = "none"
    env = profile.setdefault("env", {})
    env["FNX_PROF"] = "0"
    env["FNX_EXPERT_PROFILE"] = args.placement
    env["FNX_EXPERT_DYN_GIB"] = str(args.dyn)
    for kv in args.extra_env:
        k, _, v = kv.partition("=")
        if not k:
            raise SystemExit(f"bad --extra-env {kv!r}")
        env[k] = v
    if args.dump_first_logits:
        env["FNX_DUMP_FIRST_LOGITS"] = str(run / "logits")
    if args.reload_probe:
        env["FNX_RELOAD_PROBE"] = str(run / "reload")
    cfg = run / "profile.json"
    json.dump(profile, open(cfg, "w", encoding="utf-8"), indent=1)

    url = f"http://127.0.0.1:{args.port}"
    commands = [
        f"# E040 S4 fixture {time.strftime('%Y-%m-%dT%H:%M:%S%z')}",
        f"stratum={args.stratum} target_tokens={target} mode={args.mode} pair={args.pair} port={args.port}",
        f"worktree={wt}", f"exe={exe} sha256={sha256_file(exe)}",
        f"placement={args.placement} sha256={sha256_file(args.placement)} dyn={args.dyn}",
        f"profile_sha256={sha256_file(cfg)} strata={args.strata_dir}",
        f"corpus_chars={len(corpus_text)} corpus_sha256={sha256_text(corpus_text)}",
        f"system={'A' if args.mode == 'park' else 'B'} measured_prompt_sha256={sha256_text(json.dumps(measured_msgs, ensure_ascii=False))}",
        f"extra_env={' '.join(args.extra_env) or '-'}",
        f"dump_first_logits={args.dump_first_logits}",
        f"reload_probe={args.reload_probe}",
    ]
    (run / "commands.txt").write_text("\n".join(commands) + "\n", encoding="utf-8")

    server_log = open(run / "server.log", "w", encoding="utf-8")
    proc = subprocess.Popen(
        ["bash", "run.sh", str(run), "--port", str(args.port), "--config", str(cfg), "--strata", args.strata_dir],
        cwd=str(wt), stdout=server_log, stderr=subprocess.STDOUT, start_new_session=True)
    stop_ev = threading.Event()
    telem = Telemetry(run / "telemetry.csv", stop_ev)
    telem.start()

    rec = {"started": started, "stratum": args.stratum, "target_tokens": target, "mode": args.mode,
           "pair": args.pair, "port": args.port, "worktree": str(wt), "exe": str(exe),
           "exe_sha256": sha256_file(exe), "placement": args.placement,
           "placement_sha256": sha256_file(args.placement), "dyn": args.dyn,
           "profile_sha256": sha256_file(cfg), "strata_dir": args.strata_dir,
           "corpus_chars": len(corpus_text), "corpus_sha256": sha256_text(corpus_text),
           "measured_messages_sha256": sha256_text(json.dumps(measured_msgs, ensure_ascii=False)),
           "base_sha256": sha256_text(json.dumps(base_msgs, ensure_ascii=False)),
           "tags": [], "valid": False, "invalid_reasons": []}
    log_path = Path(profile["log"])
    try:
        t_load = time.time()
        deadline = t_load + 1800
        while True:
            if proc.poll() is not None:
                raise SystemExit("server exited during load; see server.log")
            try:
                if http_json(url, "/health", timeout=5).get("loaded"):
                    break
            except Exception:
                pass
            if time.time() > deadline:
                raise SystemExit("load timeout")
            time.sleep(5)
        rec["load_s"] = round(time.time() - t_load, 1)
        rec["health"] = http_json(url, "/health", timeout=10)
        rec["status_loaded"] = safe_status(url)
        log(f"{tag}: loaded in {rec['load_s']} s")

        off = log_path.stat().st_size if log_path.exists() else 0
        base = chat(url, base_msgs, 1, args.model)
        lines, off = read_new_log(log_path, off)
        rec["preamble"] = {**base, "engine_events": events(lines), "engine_lines": interesting(lines)}
        log(f"{tag}: preamble prompt_n={((base.get('timings') or {}).get('prompt_n'))}")

        off_d = off
        dist = chat(url, distractor, 8, args.model)
        lines_d, off = read_new_log(log_path, off_d)
        rec["distractor"] = {**dist, "engine_events": events(lines_d), "engine_lines": interesting(lines_d)}
        rec["status_after_park"] = safe_status(url)

        off_m = off
        meas = stream_chat(url, measured_msgs, args.max_new, args.model)
        lines_m, off = read_new_log(log_path, off_m)
        ev = events(lines_m)
        rec["measured"] = {**meas, "engine_events": ev, "engine_lines": interesting(lines_m),
                           "status_after": safe_status(url)}
        mt = meas.get("timings") or {}
        mu = meas.get("usage") or {}
        cached = (mu.get("prompt_tokens_details") or {}).get("cached_tokens")
        rec["measured_summary"] = {"ttft_s": meas.get("ttft_s"), "wall_s": meas.get("wall_s"),
                                   "prompt_tokens": mu.get("prompt_tokens"), "cached_tokens": cached,
                                   "cache_n": mt.get("cache_n"), "prompt_n": mt.get("prompt_n"),
                                   "prompt_ms": mt.get("prompt_ms"),
                                   "predicted_n": mt.get("predicted_n"),
                                   "predicted_per_second": mt.get("predicted_per_second"),
                                   "finish": meas.get("finish"),
                                   "restored": ev["restored"][-1] if ev["restored"] else None,
                                   "engine_read": ev["reads"][-1] if ev["reads"] else None}
        log(f"{tag}: measured ttft={meas.get('ttft_s')} s cache_n={mt.get('cache_n')} "
            f"prompt_n={mt.get('prompt_n')} prompt_ms={mt.get('prompt_ms')}")

        if args.repeat:
            off_r = off
            rep = stream_chat(url, measured_msgs, min(args.max_new, 16), args.model)
            lines_r, off = read_new_log(log_path, off_r)
            rt = rep.get("timings") or {}
            rec["repeat"] = {"ttft_s": rep.get("ttft_s"), "ttft_note": "live-prefix reuse after the measured request",
                             "wall_s": rep.get("wall_s"), "cache_n": rt.get("cache_n"),
                             "prompt_n": rt.get("prompt_n"), "prompt_ms": rt.get("prompt_ms"),
                             "text": rep.get("text"), "finish": rep.get("finish"),
                             "engine_events": events(lines_r), "engine_lines": interesting(lines_r)}
            log(f"{tag}: repeat (exploratory) ttft={rep.get('ttft_s')} s cache_n={rt.get('cache_n')} "
                f"prompt_n={rt.get('prompt_n')}")

        if args.dump_first_logits:
            dumps = sorted(run.glob("logits.*"), key=lambda p: int(p.name.rsplit(".", 1)[1]))
            rec["first_logits"] = {
                "mapping": ["base", "distractor", "measured", "repeat"][:len(dumps)],
                "files": [{"name": p.name, "bytes": p.stat().st_size, "sha256": sha256_file(p)} for p in dumps]}
            if len(dumps) >= 3:
                rec["measured_logits"] = str(dumps[2])
            else:
                rec["invalid_reasons"].append(f"expected at least 3 first-token dumps, got {len(dumps)}")

        if args.reload_probe:
            probes = {}
            for idx in range(4):
                trio = {}
                for part in ("live1", "restored", "live2"):
                    q = run / f"reload.{idx}.{part}"
                    if q.exists():
                        trio[part] = {"bytes": q.stat().st_size, "sha256": sha256_file(q)}
                if trio:
                    probes[str(idx)] = trio
            rec["reload_probe"] = {"files": probes, "measured_index": 2}
            if "2" not in probes or len(probes["2"]) != 3:
                rec["invalid_reasons"].append("missing reload probe dumps for the measured request")

        mt = rec["measured_summary"]
        ct = mt["cached_tokens"] if mt["cached_tokens"] is not None else mt["cache_n"]
        if args.mode == "full":
            if ct:
                rec["invalid_reasons"].append(f"full arm reused {ct} prompt tokens")
            if not ev["reads"] or ev["reads"][-1]["reused"] != 0:
                rec["invalid_reasons"].append("engine read line does not show 0 reused")
        else:
            if not ct:
                rec["invalid_reasons"].append("park arm reused no prompt tokens")
            if not ev["restored"]:
                rec["invalid_reasons"].append("no 'restored' event in the measured window")
            st = rec.get("status_after_park") or {}
            if "restores" in st and st["restores"] == 0:
                rec["invalid_reasons"].append("status reports no restore")
        if not mt["prompt_tokens"]:
            rec["invalid_reasons"].append("no prompt_tokens in the measured response")
        elif not (0.75 * target <= mt["prompt_tokens"] <= 1.25 * target):
            rec["invalid_reasons"].append(f"prompt_tokens {mt['prompt_tokens']} outside 25% of target {target}")
        if not (rec["measured"].get("text") or "").strip():
            rec["invalid_reasons"].append("measured answer is empty")
        rec["valid"] = not rec["invalid_reasons"]
        rec["tags"] = ["primary"]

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
        stop_ev.set()
        telem.join(timeout=10)
        server_log.close()
        time.sleep(2)
        rec["gpu_after_mib"] = gpu_memory()
        rec["ended"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
        json.dump(rec, open(result_path, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
        log(f"{tag}: {'valid' if rec['valid'] else 'INVALID ' + '; '.join(rec['invalid_reasons'])}; "
            f"gpu_after={rec['gpu_after_mib']}")
    return 0 if rec["valid"] else 1


def safe_status(url):
    try:
        st = http_json(url, "/v1/status", timeout=20)
    except Exception as e:
        return {"error": str(e)}
    cc = st.get("conversation_cache") or st.get("cache") or {}
    return {k: cc.get(k) for k in ("enabled", "budget_mib", "parked", "bytes", "evictions", "parks",
                                   "restores", "last_event", "last_tokens", "reused_tokens",
                                   "prompt_tokens", "requests", "requests_reused")}


if __name__ == "__main__":
    sys.exit(main())
