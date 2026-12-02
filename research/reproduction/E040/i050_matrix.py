#!/usr/bin/env python3
"""I050: S4 natural-continuation and chunk-aligned-resume observations.

One observation per invocation (scenario x stratum x arm), one fresh engine load.
Same fixture and preamble protocol as I045/I048. Two differences:

  * the corpus length can be nudged (--chars) so the base conversation's last
    message boundary lands on an absolute FNX_PF_ROWS (4096) chunk boundary;
  * the trajectory probe runs on every request (FNX_LOGIT_PROMPT unset) and the
    measured request's dumps are selected by its generate index, so an aligned
    prompt of unknown length needs no length filter.

The continuation paths are declared before the run in a JSON spec (--paths-spec):
every arm receives every path, which makes each arm's own greedy answer one of the
teacher-forced paths and the other arm's answer a cross-path check.

  python3 i050_matrix.py --worktree ... --exe ... --out-root ... --scenario branch \
      --stratum 8k --arm reuse --port 19100 --paths-spec paths-8k.json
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

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from s4_fixture import (BASE_ASK, DISTRACTOR, FIXED_ASSISTANT, FOLLOWUP, SYSTEM_A, SYSTEM_B,
                        Telemetry, chat, corpus, events, gpu_memory, http_json, interesting, log,
                        port_free, read_new_log, safe_status, sha256_file, sha256_text, stream_chat)

FOLLOWUP2 = ("Na kratko: koliko vrstic ima prva datoteka v besedilu? "
             "Odgovori samo s številom.")
EVICT_TARGET = 10
CHARS = {8192: 29206, 32768: 105690}


def msgs_base(corpus_text, system=SYSTEM_A):
    return [{"role": "system", "content": system},
            {"role": "user", "content": corpus_text + BASE_ASK}]


def msgs_branch(corpus_text, followup):
    m = msgs_base(corpus_text)
    m += [{"role": "assistant", "content": FIXED_ASSISTANT},
          {"role": "user", "content": followup}]
    return m


def msgs_unrelated(corpus_text, i):
    return [{"role": "system", "content": SYSTEM_B + f" [varianta {i}]"},
            {"role": "user", "content": corpus_text + BASE_ASK}]


def msgs_distractor(i):
    return [{"role": "system", "content": DISTRACTOR},
            {"role": "user", "content": f"Koliko je {17 + i} krat {23 + i}? Odgovori samo s številom."}]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--worktree", required=True)
    ap.add_argument("--out-root", required=True)
    ap.add_argument("--strata-dir", required=True)
    ap.add_argument("--shared-profile", required=True)
    ap.add_argument("--placement", default="/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin")
    ap.add_argument("--dyn", default="15")
    ap.add_argument("--extra-env", action="append", default=[], metavar="K=V")
    ap.add_argument("--chars", type=int, default=0,
                    help="corpus characters; 0 uses the stratum default (I050 alignment nudges this)")
    ap.add_argument("--expect-cache-n", type=int, default=-1,
                    help="require the reuse arm's measured cache_n to equal this (alignment check)")
    ap.add_argument("--cache-mib", type=int, default=0,
                    help="override --conversation-cache-mib in the profile (0 keeps the shared value)")
    ap.add_argument("--branch-chars", type=int, default=0,
                    help="branch_trunc: the measured prompt's corpus prefix in characters (base uses --chars)")
    ap.add_argument("--logit-trajectory", action="store_true",
                    help="set FNX_LOGIT_TRAJECTORY; the probe runs on every request")
    ap.add_argument("--paths-spec", default="",
                    help="JSON with paths [{id,tokens,source,arm}]; sets FNX_LOGIT_CONTINUATIONS")
    ap.add_argument("--logit-prompt", type=int, default=0,
                    help="optional FNX_LOGIT_PROMPT filter; 0 probes every request and selects by generate index")
    ap.add_argument("--exe", default=None)
    ap.add_argument("--model", default="strata")
    ap.add_argument("--stratum", required=True, choices=("8k", "32k"))
    ap.add_argument("--scenario", required=True, choices=("branch", "rollback", "evict", "branch_trunc"))
    ap.add_argument("--arm", required=True, choices=("reuse", "control"))
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--max-new", type=int, default=64)
    args = ap.parse_args()

    target = {"8k": 8192, "32k": 32768}[args.stratum]
    chars = args.chars or CHARS[target]
    paths = []
    if args.paths_spec:
        paths = json.load(open(args.paths_spec, encoding="utf-8"))["paths"]
        if not paths:
            raise SystemExit("empty paths spec")
    wt = Path(args.worktree).resolve()
    exe = Path(args.exe or wt / "build/split/strata-split-2")
    if not exe.is_file():
        raise SystemExit(f"engine binary not found: {exe}")
    if not port_free(args.port):
        raise SystemExit(f"port {args.port} is not free")
    run = Path(args.out_root) / args.scenario / args.stratum / args.arm
    run.mkdir(parents=True, exist_ok=True)
    result_path = run / "result.json"

    corpus_text = corpus(args.strata_dir, chars, 0)
    if args.scenario == "branch_trunc" and not args.branch_chars:
        raise SystemExit("branch_trunc needs --branch-chars")
    branch_text = corpus(args.strata_dir, args.branch_chars, 0) if args.branch_chars else ""
    profile = json.load(open(args.shared_profile, encoding="utf-8"))
    profile["exe"] = str(exe)
    profile["cwd"] = str(wt / "engine")
    profile["log"] = str(run / "engine.log")
    profile["port"] = args.port
    profile["api_key"] = "none"
    if args.cache_mib:
        pargs = profile.get("args") or []
        for i, a in enumerate(pargs):
            if a == "--conversation-cache-mib" and i + 1 < len(pargs):
                pargs[i + 1] = str(args.cache_mib)
        profile["args"] = pargs
    env = profile.setdefault("env", {})
    env["FNX_PROF"] = "0"
    env["FNX_EXPERT_PROFILE"] = args.placement
    env["FNX_EXPERT_DYN_GIB"] = str(args.dyn)
    for kv in args.extra_env:
        k, _, v = kv.partition("=")
        if not k:
            raise SystemExit(f"bad --extra-env {kv!r}")
        env[k] = v
    if args.logit_trajectory:
        env["FNX_LOGIT_TRAJECTORY"] = str(run / "traj")
        if paths:
            env["FNX_LOGIT_CONTINUATIONS"] = ";".join(",".join(str(t) for t in p["tokens"]) for p in paths)
        if args.logit_prompt:
            env["FNX_LOGIT_PROMPT"] = str(args.logit_prompt)
    cfg = run / "profile.json"
    json.dump(profile, open(cfg, "w", encoding="utf-8"), indent=1)
    if paths:
        json.dump({"paths": paths}, open(run / "paths.json", "w", encoding="utf-8"), indent=1)
    (run / "commands.txt").write_text(
        "\n".join([f"# I050 {time.strftime('%Y-%m-%dT%H:%M:%S%z')}",
                   f"scenario={args.scenario} stratum={args.stratum} arm={args.arm} port={args.port}",
                   f"worktree={wt}", f"exe={exe} sha256={sha256_file(exe)}",
                   f"placement={args.placement} sha256={sha256_file(args.placement)}",
                   f"chars={chars} branch_chars={args.branch_chars} expect_cache_n={args.expect_cache_n} cache_mib={args.cache_mib}",
                   f"paths={json.dumps(paths, ensure_ascii=False)}",
                   f"corpus_chars={len(corpus_text)} corpus_sha256={sha256_text(corpus_text)}"]) + "\n",
        encoding="utf-8")

    url = f"http://127.0.0.1:{args.port}"
    server_log = open(run / "server.log", "w", encoding="utf-8")
    proc = subprocess.Popen(["bash", "run.sh", str(run), "--port", str(args.port), "--config", str(cfg),
                             "--strata", args.strata_dir], cwd=str(wt), stdout=server_log,
                            stderr=subprocess.STDOUT, start_new_session=True)
    stop_ev = threading.Event()
    telem = Telemetry(run / "telemetry.csv", stop_ev)
    telem.start()
    log_path = Path(profile["log"])
    rec = {"started": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "scenario": args.scenario,
           "stratum": args.stratum, "arm": args.arm, "port": args.port, "chars": chars,
           "expect_cache_n": args.expect_cache_n, "cache_mib": args.cache_mib,
           "branch_chars": args.branch_chars, "paths": paths,
           "worktree": str(wt), "exe": str(exe), "exe_sha256": sha256_file(exe),
           "strata_dir": args.strata_dir, "shared_profile": args.shared_profile,
           "placement": args.placement, "dyn": args.dyn, "corpus_chars": len(corpus_text),
           "placement_sha256": sha256_file(args.placement),
           "corpus_sha256": sha256_text(corpus_text), "requests": {}, "valid": False,
           "invalid_reasons": []}

    gen = 0

    def do(kind, messages, max_new, stream=True):
        nonlocal off, gen
        r = stream_chat(url, messages, max_new, args.model) if stream else chat(url, messages, max_new, args.model)
        lines, off = read_new_log(log_path, off)
        r = dict(r)
        r["engine_events"] = events(lines)
        r["engine_lines"] = interesting(lines)
        r["generate_index"] = gen
        gen += 1
        rec["requests"][kind] = r
        t = r.get("timings") or {}
        u = r.get("usage") or {}
        log(f"{args.scenario}/{args.stratum}/{args.arm}: {kind} ttft={r.get('ttft_s')} "
            f"cache_n={t.get('cache_n')} prompt_n={t.get('prompt_n')} text={((r.get('text') or '')[:40])!r}")
        return r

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
        log(f"{args.scenario}/{args.stratum}/{args.arm}: loaded in {rec['load_s']} s")
        off = log_path.stat().st_size if log_path.exists() else 0

        if args.arm == "control":
            do("warm", msgs_base(corpus_text, SYSTEM_B + " [kontrola]"), 1, stream=False)
            do("distractor", msgs_distractor(0), 8, stream=False)
            if args.scenario == "branch_trunc":
                r = do("measured", msgs_base(branch_text), args.max_new)
            else:
                r = do("measured", msgs_branch(corpus_text, FOLLOWUP2), args.max_new)
        elif args.scenario == "branch_trunc":
            do("base", msgs_base(corpus_text), 1, stream=False)
            do("distractor", msgs_distractor(0), 8, stream=False)
            r = do("measured", msgs_base(branch_text), args.max_new)
        elif args.scenario == "branch":
            do("base", msgs_base(corpus_text), 1, stream=False)
            do("distractor", msgs_distractor(0), 8, stream=False)
            do("branch1", msgs_branch(corpus_text, FOLLOWUP), args.max_new)
            r = do("measured", msgs_branch(corpus_text, FOLLOWUP2), args.max_new)
        elif args.scenario == "rollback":
            do("base", msgs_base(corpus_text), 1, stream=False)
            do("distractor", msgs_distractor(0), 8, stream=False)
            do("turn1", msgs_branch(corpus_text, FOLLOWUP), args.max_new)
            r = do("measured", msgs_branch(corpus_text, FOLLOWUP2), args.max_new)
        else:   # evict
            do("base", msgs_base(corpus_text), 1, stream=False)
            do("distractor", msgs_distractor(0), 8, stream=False)
            for i in range(1, EVICT_TARGET + 1):
                do(f"unrelated{i}", msgs_unrelated(corpus_text, i), 1, stream=False)
                do(f"distractor{i}", msgs_distractor(i), 8, stream=False)
            r = do("measured", msgs_branch(corpus_text, FOLLOWUP2), args.max_new)

        mt = r.get("timings") or {}
        mu = r.get("usage") or {}
        cached = (mu.get("prompt_tokens_details") or {}).get("cached_tokens")
        rec["measured"] = {"cache_n": mt.get("cache_n"), "prompt_n": mt.get("prompt_n"),
                           "prompt_tokens": mu.get("prompt_tokens"), "cached_tokens": cached,
                           "ttft_s": r.get("ttft_s"), "text": r.get("text"),
                           "finish": r.get("finish"),
                           "generate_index": r.get("generate_index")}
        ev = rec["requests"]["measured"]["engine_events"]
        rec["measured"]["restored"] = ev["restored"][-1] if ev["restored"] else None
        rec["measured_summary"] = {
            "prompt_tokens": rec["measured"]["prompt_tokens"],
            "cached_tokens": cached, "ttft_s": rec["measured"]["ttft_s"],
            "prompt_n": rec["measured"]["prompt_n"], "prompt_ms": mt.get("prompt_ms"),
            "restored": rec["measured"]["restored"], "text": rec["measured"]["text"]}
        if args.logit_trajectory:
            idx = r.get("generate_index")
            rec["probe_index"] = idx
            probes = {}
            for q in sorted(run.glob(f"traj.{idx}.*.*")):
                parts = q.name.split(".")
                if len(parts) != 4:
                    continue
                probes.setdefault(parts[2], {})[parts[3]] = {
                    "path": str(q), "bytes": q.stat().st_size, "sha256": sha256_file(q)}
            rec["trajectory"] = probes
            # the probe indexes continuations by their position in FNX_LOGIT_CONTINUATIONS
            want = {str(i): len(p["tokens"]) + 1 for i, p in enumerate(paths)} if paths else {}
            ok_paths = sorted(probes) == sorted(want) and all(len(probes[c]) == want[c] for c in want)
            rec["trajectory_expected"] = want
            if not ok_paths:
                rec["invalid_reasons"].append(
                    f"expected probe index {idx} with {want}, got "
                    f"{sorted((c, len(v)) for c, v in probes.items())}")
            # retain only the measured request's dumps in the manifest; other indices stay on disk
            rec["trajectory_other_indices"] = sorted(
                {int(p.name.split(".")[1]) for p in run.glob("traj.*.*.*")
                 if p.name.split(".")[1] != str(idx)})
        rec["evicted"] = [e for rr in rec["requests"].values() for e in rr["engine_events"]["evicted"]]

        if args.arm == "control":
            if cached:
                rec["invalid_reasons"].append(f"control reused {cached} tokens")
        elif args.scenario == "evict":
            if cached:
                rec["invalid_reasons"].append(f"evicted conversation was reused ({cached} tokens)")
            if not rec["evicted"]:
                rec["invalid_reasons"].append("no eviction event during the fill")
        else:
            if not cached:
                rec["invalid_reasons"].append("reuse arm reused no tokens")
        if args.arm == "reuse" and args.expect_cache_n >= 0 and mt.get("cache_n") != args.expect_cache_n:
            rec["invalid_reasons"].append(
                f"alignment: cache_n {mt.get('cache_n')} != expected {args.expect_cache_n}")
        if not rec["measured"]["text"]:
            rec["invalid_reasons"].append("empty answer")
        rec["valid"] = not rec["invalid_reasons"]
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
        log(f"{args.scenario}/{args.stratum}/{args.arm}: "
            f"{'valid' if rec['valid'] else 'INVALID ' + '; '.join(rec['invalid_reasons'])}")
    return 0 if rec["valid"] else 1


if __name__ == "__main__":
    sys.exit(main())
