#!/usr/bin/env python3
"""Aggregate E040 S4 fixture observations: per-pair table, medians, paired deltas, parity.

  python3 s4_summary.py --root /home/trav/p100-research/artifacts/E040/r01

Reads every <root>/<stratum>/pair-*/<mode>/result.json, requires one full and one park
observation per pair, and writes summary.json + summary.md in --root. A pair is
comparable when both observations are valid and both measured prompts share the same
hash and prompt_tokens; the answers' text parity is reported separately.
"""
import argparse
import json
import statistics
from pathlib import Path


def load(root):
    obs = []
    for p in sorted(Path(root).glob("*/pair-*/*/result.json")):
        try:
            r = json.load(open(p, encoding="utf-8"))
        except (OSError, ValueError) as e:
            print(f"skip {p}: {e}")
            continue
        if p.parent.name != r.get("mode"):
            print(f"skip excluded attempt {p} (directory {p.parent.name})")
            continue
        r["_path"] = str(p)
        obs.append(r)
    return obs


def med(xs):
    xs = [x for x in xs if x is not None]
    return round(statistics.median(xs), 3) if xs else None


def rng(xs):
    xs = [x for x in xs if x is not None]
    return [min(xs), max(xs)] if xs else None


def fmt(x, nd=2):
    return "—" if x is None else f"{x:.{nd}f}"


def telemetry(root, stratum):
    """SM clock, temperature, power and card memory across that stratum's telemetry.csv files."""
    v = {"sm": [], "temp": [], "power": [], "mem": []}
    for p in Path(root).glob(f"{stratum}/pair-*/*/telemetry.csv"):
        try:
            lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for line in lines:
            for rec in line.split(";")[1:]:
                f = [x.strip() for x in rec.split(",")]
                if len(f) < 6:
                    continue
                try:
                    mem, sm, temp, power = float(f[1]), float(f[3]), float(f[4]), float(f[5])
                except ValueError:
                    continue
                if mem <= 0:
                    continue
                v["mem"].append(mem); v["sm"].append(sm); v["temp"].append(temp); v["power"].append(power)
    return {k: {"median": med(xs), "max": max(xs) if xs else None, "samples": len(xs)} for k, xs in v.items()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root)
    obs = load(root)

    by = {}
    for r in obs:
        key = (r["stratum"], r["pair"])
        by.setdefault(key, {})[r["mode"]] = r

    out = {"root": str(root), "strata": {}, "unpaired": [], "exploratory": {}}
    for stratum in sorted({k[0] for k in by}):
        pairs = []
        for (s, pair), m in sorted(by.items()):
            if s != stratum:
                continue
            f, p = m.get("full"), m.get("park")
            if not f or not p:
                out["unpaired"].append({"stratum": s, "pair": pair, "modes": sorted(m)})
                continue
            fs, ps = f.get("measured_summary") or {}, p.get("measured_summary") or {}
            ft, pt = f.get("measured") or {}, p.get("measured") or {}
            reasons = []
            if not f.get("valid"):
                reasons.append(f"full invalid: {f.get('invalid_reasons')}")
            if not p.get("valid"):
                reasons.append(f"park invalid: {p.get('invalid_reasons')}")
            if f.get("measured_messages_sha256") != p.get("measured_messages_sha256"):
                reasons.append("measured prompt hashes differ")
            if fs.get("prompt_tokens") != ps.get("prompt_tokens"):
                reasons.append(f"prompt_tokens differ {fs.get('prompt_tokens')} vs {ps.get('prompt_tokens')}")
            parity = (ft.get("text") == pt.get("text")) and (ft.get("finish") == pt.get("finish"))
            row = {
                "stratum": stratum, "pair": pair,
                "order": [f.get("started"), p.get("started")],
                "prompt_tokens": ps.get("prompt_tokens"),
                "full_ttft_s": fs.get("ttft_s"), "park_ttft_s": ps.get("ttft_s"),
                "ttft_saving_pct": (100.0 * (1 - ps["ttft_s"] / fs["ttft_s"])
                                    if fs.get("ttft_s") and ps.get("ttft_s") else None),
                "full_prompt_n": fs.get("prompt_n"), "park_prompt_n": ps.get("prompt_n"),
                "park_cache_n": ps.get("cache_n"),
                "full_prompt_ms": fs.get("prompt_ms"), "park_prompt_ms": ps.get("prompt_ms"),
                "full_wall_s": fs.get("wall_s"), "park_wall_s": ps.get("wall_s"),
                "full_predicted_n": fs.get("predicted_n"), "park_predicted_n": ps.get("predicted_n"),
                "full_finish": fs.get("finish"), "park_finish": ps.get("finish"),
                "park_restore": ps.get("restored"),
                "pre_park_parked": ((p.get("status_after_park") or {}).get("parked")),
                "pre_park_bytes": ((p.get("status_after_park") or {}).get("bytes")),
                "full_parked": ((f.get("status_after_park") or {}).get("parked")),
                "full_bytes": ((f.get("status_after_park") or {}).get("bytes")),
                "preamble_full_prompt_n": ((f.get("preamble") or {}).get("timings") or {}).get("prompt_n"),
                "preamble_full_wall_s": (f.get("preamble") or {}).get("wall_s"),
                "preamble_park_prompt_n": ((p.get("preamble") or {}).get("timings") or {}).get("prompt_n"),
                "preamble_park_wall_s": (p.get("preamble") or {}).get("wall_s"),
                "distractor_wall_s": (p.get("distractor") or {}).get("wall_s"),
                "parity": parity, "reasons": reasons,
                "comparable": not reasons,
            }
            pairs.append(row)

        comp = [r for r in pairs if r["comparable"]]
        s = {
            "pairs_attempted": len(pairs), "pairs_valid": len(comp),
            "prompt_tokens": med([r["prompt_tokens"] for r in comp]),
            "full_ttft_s": med([r["full_ttft_s"] for r in comp]),
            "park_ttft_s": med([r["park_ttft_s"] for r in comp]),
            "ttft_saving_pct_median": med([r["ttft_saving_pct"] for r in comp]),
            "ttft_saving_pct_range": rng([r["ttft_saving_pct"] for r in comp]),
            "full_prompt_n": med([r["full_prompt_n"] for r in comp]),
            "park_prompt_n": med([r["park_prompt_n"] for r in comp]),
            "park_cache_n": med([r["park_cache_n"] for r in comp]),
            "full_prompt_ms": med([r["full_prompt_ms"] for r in comp]),
            "park_prompt_ms": med([r["park_prompt_ms"] for r in comp]),
            "full_wall_s": med([r["full_wall_s"] for r in comp]),
            "park_wall_s": med([r["park_wall_s"] for r in comp]),
            "park_restore_ms": med([(r["park_restore"] or {}).get("ms") for r in comp]),
            "preamble_wall_s": med([r["preamble_park_wall_s"] for r in comp]),
            "distractor_wall_s": med([r["distractor_wall_s"] for r in comp]),
            "telemetry": telemetry(root, stratum),
            "parity_all": all(r["parity"] for r in pairs) and bool(pairs),
            "pairs": pairs,
        }
        out["strata"][stratum] = s

        reps = [r for r in obs if r["stratum"] == stratum and r.get("repeat")
                and r.get("valid") and r["mode"] in ("full", "park")]
        out["exploratory"][stratum] = {
            "repeat_ttft_s": med([r["repeat"].get("ttft_s") for r in reps]),
            "repeat_cache_n": med([r["repeat"].get("cache_n") for r in reps]),
            "repeat_prompt_n": med([r["repeat"].get("prompt_n") for r in reps]),
            "samples": len(reps),
        }

    json.dump(out, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# E040 S4 fixture summary", "", f"root: `{root}`", ""]
    for stratum, s in out["strata"].items():
        lines += [f"## {stratum}", "",
                  f"attempted pairs {s['pairs_attempted']}, valid pairs {s['pairs_valid']}, "
                  f"parity {'yes' if s['parity_all'] else 'NO'}", "",
                  "| pair | prompt tok | full TTFT s | park TTFT s | TTFT saved | full eval tok | "
                  "park eval tok | park reused tok | restore ms | parity |",
                  "| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |"]
        for r in s["pairs"]:
            lines.append(
                f"| {r['pair']} | {r['prompt_tokens']} | {fmt(r['full_ttft_s'], 3)} | "
                f"{fmt(r['park_ttft_s'], 3)} | {fmt(r['ttft_saving_pct'])}% | {r['full_prompt_n']} | "
                f"{r['park_prompt_n']} | {r['park_cache_n']} | "
                f"{fmt((r['park_restore'] or {}).get('ms'))} | {'yes' if r['parity'] else 'NO'} |")
        lines += ["",
                  f"median full TTFT **{fmt(s['full_ttft_s'], 3)} s**, park **{fmt(s['park_ttft_s'], 3)} s**, "
                  f"paired saving **{fmt(s['ttft_saving_pct_median'])}%** (range {s['ttft_saving_pct_range']})", "",
                  f"median evaluated tokens: full {s['full_prompt_n']}, park {s['park_prompt_n']} "
                  f"(reused {s['park_cache_n']}); prompt_ms full {s['full_prompt_ms']}, "
                  f"park {s['park_prompt_ms']}; restore {fmt(s['park_restore_ms'])} ms; "
                  f"preamble base read {fmt(s['preamble_wall_s'])} s, distractor {fmt(s['distractor_wall_s'])} s", ""]
        t = s.get("telemetry") or {}
        if (t.get("sm") or {}).get("samples"):
            lines += [f"telemetry: SM median {fmt(t['sm']['median'], 0)} MHz (max {fmt(t['sm']['max'], 0)}), "
                      f"temp max {fmt(t['temp']['max'], 0)} °C, power max {fmt(t['power']['max'], 0)} W, "
                      f"card memory max {fmt(t['mem']['max'], 0)} MiB", ""]
        e = out["exploratory"].get(stratum) or {}
        if e.get("samples"):
            lines += [f"exploratory live repeat: median TTFT {fmt(e['repeat_ttft_s'], 3)} s, "
                      f"reused {e['repeat_cache_n']} tok, evaluated {e['repeat_prompt_n']} tok "
                      f"({e['samples']} samples)", ""]
    if out["unpaired"]:
        lines += ["## unpaired observations", "", "```json",
                  json.dumps(out["unpaired"], indent=1), "```", ""]
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
