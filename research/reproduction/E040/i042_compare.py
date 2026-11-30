#!/usr/bin/env python3
"""I042: compare the first-token logits of full-re-prefill and parked-restore arms.

The E040 S4 fixture can set the engine's existing FNX_DUMP_FIRST_LOGITS, which writes the
full-vocabulary float32 logits of every request's first generated token to PATH.<n>. In an
observation the requests are base read, distractor, measured follow-up, live repeat, so the
measured dump is PATH.2 (the fixture records that path in result.json).

  python3 i042_compare.py --root /home/trav/p100-research/artifacts/I042/r01 \
      --strata-dir /home/trav/inference/scream-flash-next/strata-v0.2.9 \
      --tokenizer /home/trav/inference/scream-flash-next/prep/tokenizer

Writes summary.json and summary.md under --root. Classification (predeclared in the
register before the timed runs):
  exact          all full-vocabulary logits are bitwise equal
  within         same top-1 and max |delta| <= 0.05
  near_tie       top-1 differs, each top-1 is within the other's top 5, max |delta| <= 0.5
                 and KL(full||park) + KL(park||full) <= 1e-3
  divergent      anything else
Variants are read from the path: a run under a directory named rw0 is the matched-path
control (FNX_READ_WINDOWS=0); everything else is the production profile.
"""
import argparse
import heapq
import json
import math
import statistics
import struct
import sys
from pathlib import Path

WITHIN_ABS = 0.05
NEAR_ABS = 0.5
NEAR_KL = 1e-3
TOP_K = 20


def load_vec(path):
    b = Path(path).read_bytes()
    if len(b) % 4:
        raise ValueError(f"{path}: {len(b)} bytes is not float32")
    return struct.unpack(f"<{len(b) // 4}f", b)


def top_ids(v, k):
    return heapq.nlargest(k, range(len(v)), key=v.__getitem__)


def rank_of(v, token):
    x = v[token]
    return 1 + sum(1 for y in v if y > x)


def softmax_log_z(v):
    m = max(v)
    return m, m + math.log(sum(math.exp(x - m) for x in v))


def kl_from(v_from, v_to):
    """KL(softmax(v_from) || softmax(v_to)) over the full vocabulary."""
    m1, lz1 = softmax_log_z(v_from)
    m2, lz2 = softmax_log_z(v_to)
    total = 0.0
    for i, a in enumerate(v_from):
        logp = a - lz1
        p = math.exp(logp)
        total += p * (logp - (v_to[i] - lz2))
    return total


def decode(tok, ids):
    out = []
    for i in ids:
        try:
            out.append(tok.decode([i]))
        except Exception:
            out.append(f"<{i}>")
    return out


def load_tokenizer(path, strata_dir):
    import json as _json
    sys.path.insert(0, str(Path(strata_dir) / "tools"))
    from strata_tokenizer import Tokenizer
    vocab = _json.load(open(Path(path) / "vocab.json", encoding="utf-8"))
    tokens = [None] * len(vocab)
    for t, i in vocab.items():
        tokens[i] = t
    merges = [m for m in (Path(path) / "merges.txt").read_text(encoding="utf-8").splitlines()
              if m and not m.startswith("#")]
    types = _json.load(open(Path(path) / "token_type.json", encoding="utf-8"))
    return Tokenizer(tokens, merges, types)


def classify(m):
    if m["max_abs_delta"] == 0.0:
        return "exact"
    if m["top1_equal"]:
        return "within" if m["max_abs_delta"] <= WITHIN_ABS else "shifted"
    if (not m["top1_equal"] and m["rank_park_top1_in_full"] <= 5 and m["rank_full_top1_in_park"] <= 5
            and m["max_abs_delta"] <= NEAR_ABS and m["kl_full_park"] + m["kl_park_full"] <= NEAR_KL):
        return "near_tie"
    return "divergent"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--strata-dir", default="/home/trav/inference/scream-flash-next/strata-v0.2.9")
    ap.add_argument("--tokenizer", default="/home/trav/inference/scream-flash-next/prep/tokenizer")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    tok = load_tokenizer(args.tokenizer, args.strata_dir)

    obs = []
    for p in sorted(root.rglob("result.json")):
        if p.parent.name != "full" and p.parent.name != "park":
            continue
        r = json.load(open(p, encoding="utf-8"))
        r["_path"] = str(p)
        r["_variant"] = "matched" if "rw0" in p.relative_to(root).parts else "production"
        obs.append(r)

    groups = {}
    for r in obs:
        groups.setdefault((r["_variant"], r["stratum"], r["pair"]), {})[r["mode"]] = r

    pairs = []
    for (variant, stratum, pair), m in sorted(groups.items()):
        f, p = m.get("full"), m.get("park")
        if not f or not p:
            continue
        fl, pl = f.get("measured_logits"), p.get("measured_logits")
        if not fl or not pl:
            pairs.append({"variant": variant, "stratum": stratum, "pair": pair,
                          "error": "missing measured_logits", "classification": "invalid"})
            continue
        a, b = load_vec(fl), load_vec(pl)
        if len(a) != len(b):
            pairs.append({"variant": variant, "stratum": stratum, "pair": pair,
                          "error": f"vocab {len(a)} vs {len(b)}", "classification": "invalid"})
            continue
        ta, tb = top_ids(a, TOP_K), top_ids(b, TOP_K)
        t1a, t1b = ta[0], tb[0]
        max_abs = max(abs(x - y) for x, y in zip(a, b))
        rms = math.sqrt(sum((x - y) ** 2 for x, y in zip(a, b)) / len(a))
        union = sorted(set(ta) | set(tb))
        union_abs = max(abs(a[i] - b[i]) for i in union)
        kl_ab = kl_from(a, b)
        kl_ba = kl_from(b, a)
        row = {
            "variant": variant, "stratum": stratum, "pair": pair,
            "prompt_tokens": (f.get("measured_summary") or {}).get("prompt_tokens"),
            "vocab": len(a),
            "top1_full": t1a, "top1_park": t1b, "top1_equal": t1a == t1b,
            "top1_text_full": decode(tok, [t1a])[0], "top1_text_park": decode(tok, [t1b])[0],
            "top5_text_full": decode(tok, ta[:5]), "top5_text_park": decode(tok, tb[:5]),
            "top1_logit_full": a[t1a], "top1_logit_park": b[t1b],
            "top1_gap_full": a[ta[0]] - a[ta[1]], "top1_gap_park": b[tb[0]] - b[tb[1]],
            "rank_park_top1_in_full": rank_of(a, t1b), "rank_full_top1_in_park": rank_of(b, t1a),
            "max_abs_delta": max_abs, "rms_delta": rms, "top20_union_max_abs": union_abs,
            "kl_full_park": kl_ab, "kl_park_full": kl_ba,
            "text_parity": ((f.get("measured") or {}).get("text") == (p.get("measured") or {}).get("text")
                            and (f.get("measured") or {}).get("finish") == (p.get("measured") or {}).get("finish")),
            "text_full": ((f.get("measured") or {}).get("text") or "")[:80],
            "text_park": ((p.get("measured") or {}).get("text") or "")[:80],
        }
        row["classification"] = classify(row)
        pairs.append(row)

    def agg(rows):
        ok = [r for r in rows if "classification" in r and r["classification"] != "invalid"]
        return {
            "pairs": len(rows), "valid": len(ok),
            "top1_equal": sum(1 for r in ok if r["top1_equal"]),
            "classifications": {c: sum(1 for r in ok if r["classification"] == c)
                                for c in ("exact", "within", "shifted", "near_tie", "divergent")},
            "max_abs_delta_median": round(statistics.median([r["max_abs_delta"] for r in ok]), 6) if ok else None,
            "max_abs_delta_range": [min(r["max_abs_delta"] for r in ok), max(r["max_abs_delta"] for r in ok)] if ok else None,
            "top20_union_max_abs_median": round(statistics.median([r["top20_union_max_abs"] for r in ok]), 6) if ok else None,
            "kl_median": round(statistics.median([r["kl_full_park"] + r["kl_park_full"] for r in ok]), 9) if ok else None,
            "text_parity": sum(1 for r in ok if r["text_parity"]), "valid_text": len(ok),
        }

    summary = {"root": str(root), "thresholds": {"within_abs": WITHIN_ABS, "near_abs": NEAR_ABS,
                                                "near_kl": NEAR_KL, "top_k": TOP_K},
               "groups": {}, "pairs": pairs}
    for variant in ("production", "matched"):
        for stratum in ("8k", "32k"):
            rows = [r for r in pairs if r["variant"] == variant and r["stratum"] == stratum]
            if rows:
                summary["groups"][f"{variant}/{stratum}"] = agg(rows)

    # Two controls, kept apart: the same variant in two loads (determinism), and the
    # production vs matched full arm (a preamble/expert-state change, not run noise).
    controls = {"same_variant": [], "cross_variant": []}
    for stratum in ("8k", "32k"):
        for mode in ("full", "park"):
            p1 = groups.get(("production", stratum, 1), {}).get(mode)
            p2 = groups.get(("production", stratum, 2), {}).get(mode)
            if p1 and p2 and p1.get("measured_logits") and p2.get("measured_logits"):
                a, b = load_vec(p1["measured_logits"]), load_vec(p2["measured_logits"])
                controls["same_variant"].append({"stratum": stratum, "mode": mode,
                                                 "max_abs_delta": max(abs(x - y) for x, y in zip(a, b)),
                                                 "equal": a == b})
        f_prod = groups.get(("production", stratum, 1), {}).get("full")
        f_match = groups.get(("matched", stratum, 1), {}).get("full")
        if f_prod and f_match and f_prod.get("measured_logits") and f_match.get("measured_logits"):
            a, b = load_vec(f_prod["measured_logits"]), load_vec(f_match["measured_logits"])
            controls["cross_variant"].append({"stratum": stratum,
                                              "max_abs_delta": max(abs(x - y) for x, y in zip(a, b)),
                                              "equal": a == b,
                                              "kl_sum": kl_from(a, b) + kl_from(b, a)})
    summary["controls"] = controls

    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I042 first-token logit parity", "", f"root: `{root}`",
             f"thresholds: within |Δ| ≤ {WITHIN_ABS}, near-tie |Δ| ≤ {NEAR_ABS} and KL ≤ {NEAR_KL}, top-1 in the other's top 5", ""]
    for g, a in summary["groups"].items():
        lines += [f"## {g}", "",
                  f"pairs {a['pairs']}, valid {a['valid']}, top-1 equal {a['top1_equal']}/{a['valid']}, "
                  f"text parity {a['text_parity']}/{a['valid_text']}, classes {a['classifications']}", "",
                  f"max |Δlogit| median {a['max_abs_delta_median']} range {a['max_abs_delta_range']}; "
                  f"top-20 union max |Δ| median {a['top20_union_max_abs_median']}; "
                  f"KL(full‖park)+KL(park‖full) median {a['kl_median']}", ""]
    lines += ["## pairs", "",
              "| variant | stratum | pair | top-1 full | top-1 park | equal | max |Δ| | top20 union |Δ| | KL sum | rank park→full / full→park | class | text parity |",
              "| --- | --- | ---: | --- | --- | --- | ---: | ---: | ---: | --- | --- | --- |"]
    for r in pairs:
        if r.get("classification") == "invalid":
            lines.append(f"| {r['variant']} | {r['stratum']} | {r['pair']} | — | — | — | — | — | — | — | invalid: {r.get('error')} | — |")
            continue
        lines.append(
            f"| {r['variant']} | {r['stratum']} | {r['pair']} | {r['top1_full']} `{r['top1_text_full']!r}` | "
            f"{r['top1_park']} `{r['top1_text_park']!r}` | {'yes' if r['top1_equal'] else 'no'} | "
            f"{r['max_abs_delta']:.6g} | {r['top20_union_max_abs']:.6g} | {r['kl_full_park'] + r['kl_park_full']:.3g} | "
            f"{r['rank_park_top1_in_full']} / {r['rank_full_top1_in_park']} | {r['classification']} | "
            f"{'yes' if r['text_parity'] else 'NO'} |")
    if controls["same_variant"]:
        lines += ["", "## same-variant control (two loads, same preamble/variant)", ""]
        for c in controls["same_variant"]:
            lines.append(f"- {c['stratum']} {c['mode']}: max |Δ| {c['max_abs_delta']:.6g}, bitwise equal {c['equal']}")
    if controls["cross_variant"]:
        lines += ["", "## cross-variant control (production full vs matched full; preamble/expert state differs)", ""]
        for c in controls["cross_variant"]:
            lines.append(f"- {c['stratum']}: max |Δ| {c['max_abs_delta']:.6g}, KL sum {c['kl_sum']:.3g}, "
                         f"bitwise equal {c['equal']}")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
