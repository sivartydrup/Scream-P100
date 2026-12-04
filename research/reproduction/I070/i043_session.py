#!/usr/bin/env python3
"""I043-r01: multi-turn agent session replay, full re-prefill vs parked resume.

One invocation = one fresh engine load and one observation (or the record pass). The session is
a pinned Koda-style edit-in-agent transcript: the base read (~32,768 prompt tokens, a 4096
multiple so the aligned last-only checkpoint lands on the base), then nine tool/user turns of
growing history. Every request is teacher-forced: the history carries the recorded assistant
replies and the fixed tool results, so only the last assistant turn is compared between arms.

  record    run the session once on the control binary (no resume toggles, no marker) and
            store the exact per-turn message lists, replies and the branch/conv2 probes
  growing   replay the transcript, one fresh load; full prepends a fixed-length unique system
            marker per request (no prefix reuse), park sends the recorded conversation with
            FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 FNX_CKPT_ALIGN_OLD=0 at 2,000 MiB
  rollback  replay three turns, then a divergent branch replacing the last user message
  switch    conv1 (base+1 turn), a second 32K conversation, then conv1's next turn

TTFT is send -> first content/reasoning delta. Per-request engine events (restored/parked/
evicted/read) come from the engine log segment written during that request.

Usage:
  python3 i043_session.py --worktree /home/trav/p100-research/b002 --out-root ... \
    --strata-dir /home/trav/inference/scream-flash-next/strata-v0.2.9 \
    --shared-profile /home/trav/inference/scream-flash-next/profile.json \
    --cell record --arm full --rep 0 --port 19920
"""
import argparse
import hashlib
import json
import os
import re
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.request
from pathlib import Path

SYSTEM = (
    "You are Koda, a coding agent in a terminal. You change the user's files with tools. The `edit` tool replaces "
    "`oldString` with `newString` in a file: oldString must be copied verbatim from the file (without the line number "
    "and the '| ' before it, with the same indentation) and must occur in the file exactly once, unless you set "
    "replaceAll. The `write` tool writes a whole file, `read` reads one. When the task is done, say briefly what you "
    "changed, without further tool calls.")
TASK = ("\n\nWork in the repository snapshot above (src/pipeline.cpp, one numbered line per row). Task: replace the "
        "heading `## Speed switches` with `## Performance switches` using the edit tool. Reply with the exact "
        "oldString and newString, then wait for the tool result.")
BRANCH = ("Before continuing, the reviewer rejected that rename. Instead replace `## Tuning table` with "
          "`## Tuning reference`. Reply with the edit you would apply.")
CONV2_TASK = ("\n\nWork in this second repository snapshot (src/secondary.cpp). Task: list the top-level headings in "
              "order, then wait for the tool result.")
CONV2_FOLLOW = "Which heading comes last? Answer in one short sentence."

TOOL_RESULTS = [
    "read: src/pipeline.cpp has 1,204 numbered lines; the snapshot above is the whole file.",
    "edit applied: 1 replacement in src/pipeline.cpp.",
    "read: src/pipeline.cpp lines 120-260:\n{ex1}",
    "edit refused: oldString occurs 2 times; set replaceAll or choose a longer oldString.",
    "read: src/pipeline.cpp lines 260-420:\n{ex2}",
    "edit applied: 1 replacement in src/pipeline.cpp.",
    "tests: 18 passed, 0 failed.",
    "grep: 1 remaining call site at src/pipeline.cpp:1042.",
    "Make the same change at the remaining call site, then summarize the session.",
]

EVENT_RESTORED = re.compile(r"conversation cache: restored (\d+) tokens in ([\d.]+) ms")
EVENT_PARKED = re.compile(r"conversation cache: parked (\d+) tokens in ([\d.]+) ms, parked=\d+ bytes=(\d+)")
EVENT_EVICTED = re.compile(r"conversation cache: evicted (\d+) tokens")
EVENT_RETENTION = re.compile(r"conversation cache: retention: (kept|dropped) the older aligned checkpoint")
LINE_READ = re.compile(r"prompt (\d+) tokens = (\d+) reused \+ (\d+) read in ([\d.]+) ms")
LINE_DONE = re.compile(r"slot \d+: prompt (\d+) tokens = (\d+) reused \+ (\d+) read in ([\d.]+) ms, "
                       r"(\d+) generated in ([\d.]+) ms \(([\d.]+) tok/s\), drafts (\d+) of (\d+), "
                       r"(\d+) rounds \((\d+) with lookup drafts, ([\d.]+) ms a round\)")


def log(*a):
    try:
        print(time.strftime("%H:%M:%S"), *a, flush=True)
    except (BrokenPipeError, OSError):
        pass


def sha256_bytes(b):
    return hashlib.sha256(b).hexdigest()


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def corpus_text(root, chars, skip=0):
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


def stream_chat(url, messages, max_tokens=96, model="strata", timeout=1200):
    body = {"model": model, "messages": messages, "max_tokens": max_tokens, "temperature": 0.0,
            "reasoning_effort": "none", "stream": True}
    req = urllib.request.Request(url.rstrip("/") + "/v1/chat/completions", data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    t0 = time.time()
    ttft = None
    text, reasoning = [], []
    timings = usage = finish = None
    chunks = 0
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
    return {"ttft_s": None if ttft is None else round(ttft, 4), "wall_s": round(time.time() - t0, 3),
            "text": "".join(text), "reasoning": "".join(reasoning), "finish": finish,
            "usage": usage, "timings": timings, "chunks": chunks}


def read_new_log(path, offset):
    try:
        with open(path, "rb") as f:
            f.seek(offset)
            data = f.read()
    except OSError:
        return [], offset
    return [ln for ln in data.decode("utf-8", "replace").splitlines() if ln.strip()], offset + len(data)


def events(lines):
    ev = {"restored": [], "parked": [], "evicted": [], "reads": [], "retention": []}
    for ln in lines:
        m = EVENT_RESTORED.search(ln)
        if m:
            ev["restored"].append({"tokens": int(m.group(1)), "ms": float(m.group(2))})
        m = EVENT_PARKED.search(ln)
        if m:
            ev["parked"].append({"tokens": int(m.group(1)), "ms": float(m.group(2)), "bytes": int(m.group(3))})
        m = EVENT_EVICTED.search(ln)
        if m:
            ev["evicted"].append({"tokens": int(m.group(1))})
        m = LINE_READ.search(ln)
        if m:
            ev["reads"].append({"prompt": int(m.group(1)), "reused": int(m.group(2)),
                                "evaluated": int(m.group(3)), "ms": float(m.group(4))})
        m = EVENT_RETENTION.search(ln)
        if m:
            ev["retention"].append(m.group(1))
    return ev


def done_line(lines):
    for ln in reversed(lines):
        m = LINE_DONE.search(ln)
        if m:
            return {"prompt": int(m.group(1)), "reused": int(m.group(2)), "evaluated": int(m.group(3)),
                    "read_ms": float(m.group(4)), "generated": int(m.group(5)),
                    "decode_ms": float(m.group(6)), "tok_s": float(m.group(7)),
                    "drafts_accepted": int(m.group(8)), "drafts_offered": int(m.group(9)),
                    "rounds": int(m.group(10)), "lookup_rounds": int(m.group(11)),
                    "ms_round": float(m.group(12))}
    return None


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


def ram_snapshot():
    info = {}
    try:
        for ln in Path("/proc/meminfo").read_text().splitlines():
            k, v = ln.split(":", 1)
            if k in ("MemAvailable", "MemFree", "Cached"):
                info[k] = int(v.split()[0])
    except OSError:
        pass
    rss = {"engine_kb": 0, "server_kb": 0}
    try:
        out = subprocess.run(["ps", "-eo", "rss=,comm=,args="], capture_output=True, text=True, timeout=10).stdout
        for ln in out.splitlines():
            parts = ln.split(None, 2)
            if len(parts) < 3:
                continue
            kb, comm, cargs = parts
            if comm.startswith("strata-split-2"):
                rss["engine_kb"] += int(kb)
            elif "serve/server.py" in cargs:
                rss["server_kb"] += int(kb)
    except Exception:
        pass
    info.update(rss)
    return info


def marker(turn):
    return f"Session nonce {hashlib.sha256(f'i043-r01-turn-{turn}'.encode()).hexdigest()[:16]}. "


def marked(messages, turn):
    out = [dict(m) for m in messages]
    out[0]["content"] = marker(turn) + out[0]["content"]
    return out


def write_profile(shared, out, exe, worktree, run, port, placement, dyn, park):
    p = json.load(open(shared, encoding="utf-8"))
    p["exe"] = str(exe)
    p["cwd"] = str(Path(worktree) / "engine")
    p["log"] = str(run / "engine.log")
    p["port"] = port
    p["api_key"] = "none"
    env = p.setdefault("env", {})
    env["FNX_PROF"] = "0"
    env["FNX_EXPERT_PROFILE"] = str(placement)
    env["FNX_EXPERT_DYN_GIB"] = str(dyn)
    if park:
        env["FNX_CKPT_ALIGN"] = "1"
        env["FNX_RESUME_ALIGN"] = "1"
        env["FNX_CKPT_ALIGN_OLD"] = "0"
    json.dump(p, open(out, "w", encoding="utf-8"), indent=1)
    return p


def target_ok(target, total):
    """The base must be at least the 4096 boundary and close above it (the checkpoint at floor/4096)."""
    return total is not None and target <= total <= target + 8


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--worktree", required=True)
    ap.add_argument("--out-root", required=True)
    ap.add_argument("--strata-dir", required=True)
    ap.add_argument("--shared-profile", required=True)
    ap.add_argument("--placement", default="/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin")
    ap.add_argument("--dyn", default="15")
    ap.add_argument("--exe", default=None)
    ap.add_argument("--cell", required=True, choices=("record", "growing", "rollback", "switch"))
    ap.add_argument("--arm", required=True, choices=("full", "park"))
    ap.add_argument("--rep", type=int, default=0)
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--tokens", type=int, default=32768)
    ap.add_argument("--max-new", type=int, default=96)
    ap.add_argument("--transcript", default=None, help="recorded transcript.json (replay cells)")
    ap.add_argument("--cache-mib", type=int, default=2000)
    ap.add_argument("--ckpt-old", type=int, default=0, help="park: FNX_CKPT_ALIGN_OLD (0 last-only)")
    ap.add_argument("--extra-env", action="append", default=[], metavar="K=V", help="profile env override (repeats)")
    ap.add_argument("--run-tag", default=None, help="artifact subdirectory tag (default cell/arm/rep-NN)")
    ap.add_argument("--host-ram", action="store_true", help="record MemAvailable/RSS per request")
    args = ap.parse_args()

    wt = Path(args.worktree).resolve()
    exe = Path(args.exe or wt / "build/split/strata-split-2")
    if not exe.is_file():
        raise SystemExit(f"engine binary not found: {exe}")
    if not port_free(args.port):
        raise SystemExit(f"port {args.port} is not free")
    tag = args.run_tag or f"{args.cell}/{args.arm}/rep-{args.rep:02d}"
    run = Path(args.out_root) / tag
    run.mkdir(parents=True, exist_ok=True)
    park = args.arm == "park"
    started = time.strftime("%Y-%m-%dT%H:%M:%S%z")

    profile = write_profile(args.shared_profile, run / "profile.json", exe, wt, run, args.port,
                            args.placement, args.dyn, park)
    profile["args"][profile["args"].index("--conversation-cache-mib") + 1] = str(args.cache_mib)
    if park:
        profile["env"]["FNX_CKPT_ALIGN_OLD"] = str(args.ckpt_old)
    for kv in args.extra_env:
        k, _, v = kv.partition("=")
        if not k or not _:
            raise SystemExit(f"bad --extra-env {kv!r}")
        profile["env"][k] = v
    profile["env"]["FNX_DUMP_FIRST_LOGITS"] = str(run / "logits")
    json.dump(profile, open(run / "profile.json", "w", encoding="utf-8"), indent=1)

    (run / "commands.txt").write_text("\n".join([
        f"# I043-r01 {tag} {started}",
        f"cell={args.cell} arm={args.arm} rep={args.rep} port={args.port} tokens={args.tokens} cache_mib={args.cache_mib} ckpt_old={args.ckpt_old}",
        f"worktree={wt}", f"exe={exe} sha256={sha256_file(exe)}",
        f"placement={args.placement} sha256={sha256_file(args.placement)} dyn={args.dyn}",
        f"strata={args.strata_dir}", f"park_toggles={'on' if park else 'off'}",
        f"profile_sha256={sha256_file(run / 'profile.json')}",
    ]) + "\n", encoding="utf-8")

    strata = Path(args.strata_dir)
    server_log = open(run / "server.log", "w", encoding="utf-8")
    proc = subprocess.Popen(["bash", "run.sh", str(run), "--port", str(args.port), "--config", str(run / "profile.json"),
                             "--strata", str(strata)], cwd=str(wt), stdout=server_log, stderr=subprocess.STDOUT,
                            start_new_session=True)
    stop_ev = threading.Event()
    telem = Telemetry(run / "telemetry.csv", stop_ev)
    telem.start()
    url = f"http://127.0.0.1:{args.port}"
    log_path = Path(profile["log"])
    rec = {"tag": tag, "cell": args.cell, "arm": args.arm, "rep": args.rep, "started": started,
           "worktree": str(wt), "exe": str(exe), "exe_sha256": sha256_file(exe),
           "placement": args.placement, "placement_sha256": sha256_file(args.placement), "dyn": args.dyn,
           "strata_dir": str(strata), "tokens_target": args.tokens, "cache_mib": args.cache_mib,
           "ckpt_old": args.ckpt_old, "park": park, "requests": []}

    def send(messages, turn):
        off = log_path.stat().st_size if log_path.exists() else 0
        r = stream_chat(url, messages, args.max_new)
        lines, _ = read_new_log(log_path, off)
        r["events"] = events(lines)
        r["done"] = done_line(lines)
        r["messages_sha256"] = sha256_bytes(json.dumps(messages, ensure_ascii=False).encode())
        r["turn"] = turn
        if args.host_ram:
            r["host_ram"] = ram_snapshot()
        return r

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
        if args.host_ram:
            rec["host_ram_after_load"] = ram_snapshot()

        if args.cell == "record":
            # calibrate the corpus so the base prompt is at least args.tokens (a 4096 multiple).
            # prompt_n is the evaluated count; cache_n is reused, so total = prompt_n + cache_n.
            chars = 105690
            best = None
            closest = None
            for attempt in range(10):
                corpus = corpus_text(strata, chars, 0)
                base = [{"role": "system", "content": SYSTEM},
                        {"role": "user", "content": corpus + TASK}]
                r = send(base, -1 - attempt)
                t = r.get("timings") or {}
                total = (t.get("prompt_n") or 0) + (t.get("cache_n") or 0)
                if not total:
                    total = (r.get("usage") or {}).get("prompt_tokens")
                rec["requests"].append(r)
                log(f"{tag}: calibration attempt {attempt}: chars={chars} prompt_n={t.get('prompt_n')} "
                    f"cache_n={t.get('cache_n')} total={total}")
                if total is None:
                    raise SystemExit("calibration request returned no prompt token count")
                if target_ok(args.tokens, total):
                    best = (chars, corpus, base, total)
                    break
                if closest is None or abs(total - args.tokens) < abs(closest[3] - args.tokens):
                    closest = (chars, corpus, base, total)
                step = int(round((args.tokens - total) * chars / max(1, total)))
                if step == 0:
                    step = 2 if total < args.tokens else -2
                chars += step
                if chars < 10000:
                    raise SystemExit("calibration chars underflow")
            if best is None:
                if closest and target_ok(args.tokens, closest[3]):
                    best = closest
                else:
                    raise SystemExit(f"could not calibrate the base near {args.tokens} tokens "
                                     f"(closest {closest[3] if closest else 'n/a'})")
            chars, corpus, base, base_total = best
            rec["base_total_tokens"] = base_total
            ex1 = corpus[79000:80300]
            ex2 = corpus[60000:61500]
            history = [m for m in base]
            turns = []
            for i in range(10):
                messages = [dict(m) for m in history]
                r = send(messages, i)
                log(f"{tag}: turn {i}: ttft={r['ttft_s']} prompt_n={((r.get('timings') or {}).get('prompt_n'))} "
                    f"reused={((r.get('timings') or {}).get('cache_n'))}")
                reply = r["text"]
                turns.append({"index": i, "messages": messages, "reply": reply,
                              "ttft_s": r["ttft_s"], "timings": r.get("timings"),
                              "usage": r.get("usage"), "done": r.get("done"),
                              "events": r["events"], "messages_sha256": r["messages_sha256"]})
                rec["requests"].append(r)
                if i < 9:
                    tool = TOOL_RESULTS[i].format(ex1=ex1, ex2=ex2)
                    history = messages + [{"role": "assistant", "content": reply},
                                          {"role": "user", "content": "[tool] " + tool}]
            # rollback probe: branch at turn 2
            rb_messages = [dict(m) for m in turns[2]["messages"]]
            rb_messages[-1] = {"role": "user", "content": "[tool] " + BRANCH}
            rb = send(rb_messages, "branch")
            rec["requests"].append(rb)
            rec["branch"] = {"messages": rb_messages, "reply": rb["text"], "ttft_s": rb["ttft_s"],
                             "timings": rb.get("timings"), "done": rb.get("done"), "events": rb["events"]}
            # second conversation for the switch cell: same corpus length, offset content
            c2 = corpus_text(strata, chars, 40000)
            c2base = [{"role": "system", "content": SYSTEM},
                      {"role": "user", "content": c2 + CONV2_TASK}]
            r2 = send(c2base, "conv2-base")
            rec["requests"].append(r2)
            c2b_reply = r2["text"]
            c2t2 = c2base + [{"role": "assistant", "content": c2b_reply},
                             {"role": "user", "content": CONV2_FOLLOW}]
            r3 = send(c2t2, "conv2-turn2")
            rec["requests"].append(r3)
            rec["conv2"] = {"chars": chars, "skip": 40000, "corpus_sha256": sha256_bytes(c2.encode()),
                            "base_messages": c2base, "base_reply": c2b_reply,
                            "turn2_messages": c2t2, "turn2_reply": r3["text"],
                            "base_ttft_s": r2["ttft_s"], "turn2_ttft_s": r3["ttft_s"]}
            transcript = {"fixture": {"tokens_target": args.tokens, "chars": chars,
                                      "corpus_sha256": sha256_bytes(corpus.encode()),
                                      "system": SYSTEM, "task": TASK, "system_sha256": sha256_bytes(SYSTEM.encode())},
                          "turns": turns, "branch": rec["branch"], "conv2": rec["conv2"],
                          "ex1": ex1, "ex2": ex2, "max_new": args.max_new}
            out = Path(args.transcript or (run / "transcript.json"))
            out.parent.mkdir(parents=True, exist_ok=True)
            json.dump(transcript, open(out, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
            rec["transcript"] = str(out)
            rec["transcript_sha256"] = sha256_file(out)
        else:
            if not args.transcript:
                raise SystemExit("replay cells need --transcript")
            tr = json.load(open(args.transcript, encoding="utf-8"))
            rec["transcript"] = args.transcript
            rec["transcript_sha256"] = sha256_file(args.transcript)

            def request(messages, turn):
                msgs = marked(messages, turn) if args.arm == "full" else messages
                r = send(msgs, turn)
                log(f"{tag}: turn {turn}: ttft={r['ttft_s']} prompt_n={((r.get('timings') or {}).get('prompt_n'))} "
                    f"reused={((r.get('timings') or {}).get('cache_n'))} evicted={len(r['events']['evicted'])}")
                rec["requests"].append(r)
                return r

            t_session = time.time()
            if args.cell == "growing":
                for t in tr["turns"]:
                    request(t["messages"], t["index"])
                rec["session_wall_s"] = round(time.time() - t_session, 3)
                rec["final_text"] = rec["requests"][-1]["text"]
            elif args.cell == "rollback":
                for t in tr["turns"][:3]:
                    request(t["messages"], t["index"])
                request(tr["branch"]["messages"], "branch")
                rec["final_text"] = rec["requests"][-1]["text"]
                rec["session_wall_s"] = round(time.time() - t_session, 3)
            elif args.cell == "switch":
                for t in tr["turns"][:2]:
                    request(t["messages"], t["index"])
                request(tr["conv2"]["base_messages"], "conv2-base")
                request(tr["conv2"]["turn2_messages"], "conv2-turn2")
                request(tr["turns"][2]["messages"], "conv1-return")
                rec["final_text"] = rec["requests"][-1]["text"]
                rec["session_wall_s"] = round(time.time() - t_session, 3)
        rec["valid"] = True
    except BaseException as e:
        rec["valid"] = False
        rec["error"] = repr(e)
        raise
    finally:
        try:
            os.killpg(proc.pid, signal.SIGINT)
        except Exception:
            pass
        for _ in range(120):
            if proc.poll() is not None:
                break
            time.sleep(1)
        if proc.poll() is None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except Exception:
                pass
        proc.wait(timeout=60)
        stop_ev.set()
        telem.join(timeout=5)
        server_log.close()
        rec["stopped"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
        rec["gpu_after"] = subprocess.run(["nvidia-smi", "--query-gpu=index,memory.used",
                                           "--format=csv,noheader,nounits"], capture_output=True, text=True).stdout.strip()
        json.dump(rec, open(run / "result.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
        log(f"{tag}: wrote {run / 'result.json'}")


if __name__ == "__main__":
    main()
