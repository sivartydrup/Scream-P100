#!/usr/bin/env python3
"""Inventory an E040 artifact root: per-observation metadata, file sizes and SHA-256.

  python3 s4_manifest.py --root /home/trav/p100-research/artifacts/E040/r01

Writes <root>/SHA256SUMS (every file, relative path) and <root>/manifest.md (the
measurement metadata table and the checksum inventory pointer). The narrative record
lives in research/BENCHMARKS.md; this keeps the archive self-describing.
"""
import argparse
import hashlib
import json
import os
import time
from pathlib import Path


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root).resolve()
    results = []
    for p in sorted(root.rglob("result.json")):
        if p.parent.name not in ("full", "park", "reuse", "control"):
            continue
        try:
            r = json.load(open(p, encoding="utf-8"))
        except (OSError, ValueError):
            continue
        results.append((p, r))

    sums = []
    for p in sorted(root.rglob("*")):
        if p.is_file() and p.name not in ("SHA256SUMS", "manifest.md"):
            sums.append(f"{sha256(p)}  {p.relative_to(root).as_posix()}")
    (root / "SHA256SUMS").write_text("\n".join(sums) + "\n", encoding="utf-8")

    lines = ["# E040 S4 artifact manifest", "",
             f"- root: `{root}`", f"- generated: {time.strftime('%Y-%m-%dT%H:%M:%S%z')}",
             f"- files: {len(sums)} (checksums in `SHA256SUMS`)", ""]
    if results:
        first = results[0][1]
        lines += ["## pinned inputs", "",
                  f"- specs/harness worktree: `{first.get('worktree')}`",
                  f"- engine binary: `{first.get('exe')}` sha256 `{first.get('exe_sha256')}`",
                  f"- placement: `{first.get('placement')}` sha256 `{first.get('placement_sha256')}`",
                  f"- dynamic expert budget: {first.get('dyn')} GiB",
                  f"- Strata checkout: `{first.get('strata_dir')}`",
                  f"- corpus sha256: `{first.get('corpus_sha256')}` "
                  f"({first.get('corpus_chars')} chars)", ""]
        lines += ["## observations", "",
                  "| stratum | pair | mode | valid | load s | prompt tok | cached tok | TTFT s | prompt_n | prompt_ms | restore ms | started |",
                  "| --- | ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |"]
        for p, r in results:
            m = r.get("measured_summary") or {}
            lines.append(
                f"| {r.get('stratum')} | {r.get('pair')} | {r.get('mode')} | "
                f"{'yes' if r.get('valid') else 'NO'} | {r.get('load_s')} | {m.get('prompt_tokens')} | "
                f"{m.get('cached_tokens')} | {m.get('ttft_s')} | {m.get('prompt_n')} | "
                f"{m.get('prompt_ms')} | {(m.get('restored') or {}).get('ms')} | {r.get('started')} |")
        lines.append("")
        bad = [(p, r) for p, r in results if not r.get("valid")]
        if bad:
            lines += ["## invalid observations", ""]
            for p, r in bad:
                lines.append(f"- `{p.relative_to(root).as_posix()}`: {r.get('invalid_reasons')}")
            lines.append("")
    (root / "manifest.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {root/'manifest.md'} and {root/'SHA256SUMS'} ({len(sums)} files, {len(results)} observations)")


if __name__ == "__main__":
    main()
