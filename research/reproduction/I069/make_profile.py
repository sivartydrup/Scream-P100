#!/usr/bin/env python3
"""I069-r01: build the evaluation copy agent-profile-5000-dual.json (I067 5,000 profile + FNX_CKPT_BASEEND=3)
and record its normalized diff and sha256. The I067 profile and the shared profile are not modified."""
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path("/home/trav/p100-research/artifacts/I069/r01")
I067 = Path("/home/trav/p100-research/artifacts/I067/r01/agent-profile-5000.json")
SHARED = Path("/home/trav/inference/scream-flash-next/profile.json")
B_EXE = "/home/trav/p100-research/i065/build/split/strata-split-2"
B_CWD = "/home/trav/p100-research/i065/engine"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def norm(p, drop_cache=False):
    p = json.loads(json.dumps(p))
    for k in ("exe", "cwd", "log", "port"):
        p.pop(k, None)
    if drop_cache:
        i = p["args"].index("--conversation-cache-mib") + 1
        p["args"][i] = "CACHE"
    return p


def diff(a, b, path=""):
    out = []
    if isinstance(a, dict) and isinstance(b, dict):
        for k in sorted(set(a) | set(b)):
            if k not in a:
                out.append(f"+ {path}{k} = {b[k]!r}")
            elif k not in b:
                out.append(f"- {path}{k} = {a[k]!r}")
            else:
                out += diff(a[k], b[k], f"{path}{k}.")
    elif isinstance(a, list) and isinstance(b, list):
        if a != b:
            out.append(f"~ {path[:-1]} = {a!r} -> {b!r}")
    elif a != b:
        out.append(f"~ {path[:-1]} = {a!r} -> {b!r}")
    return out


def main():
    base = json.load(open(I067, encoding="utf-8"))
    turn = json.loads(json.dumps(base))
    turn["exe"] = B_EXE
    turn["cwd"] = B_CWD
    turn["log"] = str(ROOT / "agent-engine-dual.log")
    turn["port"] = 19800
    turn["env"]["FNX_CKPT_BASEEND"] = "4"
    out = ROOT / "agent-profile-5000-dual.json"
    json.dump(turn, open(out, "w", encoding="utf-8"), indent=1)

    shared = json.load(open(SHARED, encoding="utf-8"))
    lines = [f"evaluation_profile={out}", f"sha256={sha(out)}",
             f"base_i067_sha256={sha(I067)}", f"shared_profile_sha256={sha(SHARED)}",
             "diff_vs_i067 (exe/cwd/log excluded):"]
    d = diff(norm(base, drop_cache=True), norm(turn, drop_cache=True))
    lines += [f"  {x}" for x in d] or ["  (none)"]
    lines.append("diff_vs_shared (exe/cwd/log/port/cache excluded):")
    d2 = diff(norm(shared, drop_cache=True), norm(turn, drop_cache=True))
    lines += [f"  {x}" for x in d2] or ["  (none)"]
    lines.append("checks:")
    expected = "+ env.FNX_CKPT_BASEEND = '4'"
    lines.append(f"  only_FNX_CKPT_BASEEND_added_vs_i067={d == [expected]}")
    text = "\n".join(lines) + "\n"
    (ROOT / "preflight" / "profile-diff.txt").write_text(text, encoding="utf-8")
    print(text, end="")


if __name__ == "__main__":
    main()
