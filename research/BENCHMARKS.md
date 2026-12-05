# Benchmark register

B001-r01 established the local exact Flash-Next baseline on the Ubuntu/P100 server. The upstream README and guide contain reference figures for another host (and, for long reads, another cache state). The local baseline and experiment results are registered here.

| Record | Task | Control | Candidate | Status | Evidence |
| --- | --- | --- | --- | --- | --- |
| B001-r01 | Initial exact Flash-Next baseline, IQ3_S 256K | `1f4d1a046656ac19c4f9c9badb09abe42eab589b` | — | Passed | `/home/trav/p100-research/artifacts/B001/manifest.md` on p100-inference-server |
| B002-r01 | Pinned best-measured control (I040 stack + I054/I058 resume) | B001-r01; I040-r01 | S1 I034 `c0edbf9b` (preflight fallback); S4 I058 `06845f0b` rebuilt `ebb8ad20` on the I040 profile, last-only 2,000 MiB (older at 3,000 MiB) | passed; S1/S4 split **retained** by I060-r01; I043-r01: 10-turn session 340.2 → 70.5 s (4.83× incl. base; turns-only 9.10×), no cell-1 eviction, switch return 39.2 s; I064-r01: 3,200/3,500 MiB resume a second 32K project at 32,768 (3.14 s, bitwise) but still evict 2/1 a rep; I066-r01: 5,000 MiB is the first clean two-conversation budget (0/3; 4,500 still 1/rep) → 5,000 MiB agent profile pinned by I067-r01 (S1 flat 5/5, parity, switch clean; install/smoke pending); B002 stays 2,000; I065-r01 (branch): no stock-transparent checkpoint variant → stock path kept; I068-r01: I065 B is a growing-session-only win (turns-only 24.9 → 7.5 s, switch return 3.10 → 0.70 s) but missed the 400-token tail (+0.40%) and S1 metric gates, so it is not pinned and B002/stock stays the exact default; I069-r01: the exact dual-shape is bitwise at every turn and switch-clean but +13.9% on the base read and a session wash, while the 6-row rebuild is base +2.0% but not bitwise → closed, no pin; I070-r01: the B-enabled agent profile is installed and pinned at `/home/trav/inference/scream-flash-next/profile-agent.json` (binary `90bda05f`, canonical profile `0a27757e`), S0/smoke clean (turn 1 0.566 s, wall 53.03 s, switch 0.722 s, 0 evictions, KL 0.037/0.039, text identical), with B002/stock still the exact default | `/home/trav/p100-research/artifacts/B002/` on p100-inference-server |
| I060-r01 | S1 on the I058 binary to close B002's control split (I060) | B002-r01 S1 on `c0edbf9b` | engine `06845f0b` rebuilt `ebb8ad20`, same I040 profile, no source change | gate FAIL on the B002 min–max clause (3/5 metrics outside the 5-load range by 0.06–0.10% of median; ±0.5% clause 5/5; parity 3/3); split kept, dedup cache effect measured | `/home/trav/p100-research/artifacts/I060/` on p100-inference-server |
| E030-r04 | I021 byte-neutral hand schedule of the decode IQ3_S row kernel | E030 `ed08ef6`/I040 binary; B002-r01 | `codex/p100-exp/e030-row-schedule` at `37c9fee0` (engine `f34c1602`), `iq3s_tables`/`iq3s_fma` pipeline for `TT <= 8` | primary kernel gate passed (gu T=4 −17.86%); engine arm flat (+0.38%); T=4/T=8 parity, down guardrail and clean A/B stay unrun; **E030 line closed 2026-12-03** (no TT=16 occupancy-preserving variant, no verified T=4/T=8 window) | `/home/trav/p100-research/artifacts/E030/r04/` on p100-inference-server |
| E090-r01 | S1 speculation and lookup screen on the B002 stack | B002-r01 S1 (I034 `c0edbf9b`, `--spec 4 --lookup 15`) | same binary/profile, one runtime switch per arm: `--spec 8`, `--lookup 0`, `FNX_MTP_EXPERTS=q4_0` (C/F skipped by their conditions) | screened; no lever ≥+2 pp (B +0.07%, E +0.49%; D attribution −36.06% edits, +3.25% long write); runtime levers closed, reopening path I062 | `/home/trav/p100-research/artifacts/E090/r01/` on p100-inference-server |
| E100-r01 | S5 concurrency baseline at 1/2/4 clients | B002 | none (server-config/harness only) | passed baseline (4/1 0.954×, 1.2× gate FAIL) | `/home/trav/p100-research/artifacts/E100/r01/` on p100-inference-server |
| I043-r01 | Multi-turn agent session replay: parked resume vs full re-prefill | B002-r01 S4 binary `ebb8ad20` + full re-prefill (unique system marker) | same binary/profile, parked resume, static last-only 2,000 MiB | performance measured (whole session incl. base read 340.2 → 70.5 s, 4.83×; turns-only 9.10×; per-turn 33.1–33.9 → 2.0–2.5 s after the first follow-up; first-turn +17.1%); no eviction in cell 1; switch cell evicts and pays a 39.2 s re-read; final-text/logit parity fails under the marker (KL 0.174 > 0.05) | `/home/trav/p100-research/artifacts/I043/r01/` on p100-inference-server |
| I064-r01 | Two-conversation 32K cache budget: 2,000 vs 3,200/3,500 MiB | B002-r01 S4 binary `ebb8ad20` + 2,000 MiB (I043 switch control) | same binary/profile, 3,200/3,500 MiB last-only | 2,000 evicts (9/3 reps, return 39.16 s); 3,200/3,500 resume at 32,768 (3.15/3.14 s, bitwise parity) but still log 2/1 evictions a rep → **zero-eviction gate FAIL at both**; no default claimed; next I066 (4,500/5,000 MiB) before I052/I053 | `/home/trav/p100-research/artifacts/I064/r01/` on p100-inference-server |
| I066-r01 | Two-conversation 32K cache: 3,500 vs 4,500/5,000 MiB | I064-r01 3,500 MiB (re-measured) | same binary/profile, 4,500/5,000 MiB last-only | 3,500 and 4,500 evict 1/rep; **5,000 is clean (0/3)**: return 32,768 + 145-token tail, bitwise logits, 3.100 s, MemAvailable min 40,337 MiB → **agent-session default 5,000 MiB**; 4,500 not eligible | `/home/trav/p100-research/artifacts/I066/r01/` on p100-inference-server |
| I067-r01 | Agent-session 5,000 MiB profile validation (S1 + switch) | matched 2,000 MiB arm on `ebb8ad20` (I040 profile, agent toggles); B002 S1 historical | same binary/profile at 5,000 MiB | S1 flat vs the matched arm (5/5 within 0.5%: −0.02% fresh, +0.12% edit, −0.08% read, 0.00% write/medium), parity 6/6, switch cited clean (0 evictions, 3.100 s bitwise), MemAvailable min 33,377 MiB → **5,000 MiB agent profile pinned**; B002 control stays 2,000 | `/home/trav/p100-research/artifacts/I067/r01/` on p100-inference-server |
| I065-r01 | Base-read and turn-boundary checkpoint placement | `ebb8ad20` on agent profile 5,000 (I043 growing cell) | branch `codex/p100-exp/i065-checkpoint-placement` from `06845f0b`: A `FNX_CKPT_BASEEND=1`, A2 `=2` (revision), B `FNX_CKPT_TURN=1` | A: turn 1 1.93 s but not bitwise (max 1.544/KL 0.076); A2: bitwise final turn 3/3 (KL 0), turn 1 2.30 s, but changes the base first-turn text; B: logit gate passes (KL 0.037), 6/8 tails ≤0.62 s, the two ~400-token turns stay 2.0 s → tail gate fails; **keep stock, close**; review: B is equal/better on every turn and passes the output gate, so reopen B as I068 | `/home/trav/p100-research/artifacts/I065/r01/` on p100-inference-server |
| I068-r01 | Adopt turn-end checkpoints (I065 B) for the agent session | B002 S4 binary `ebb8ad20` on the 5,000 profile (growing/S1/switch) | rebuilt B from `85ac16c` (`90bda05f…`, `FNX_CKPT_TURN=1`; I065's `5a74ded8…` binary was overwritten by A2), same profile | growing 70.6 → 53.1 s, turns-only 24.9 → 7.5 s (3.31× vs the stock parked control; 41.2× vs the full re-prefill); B faster on 9/10 turns, the 406-token turn 3 +0.40% (1.985 vs 1.977 s) is the one genuine regression; 6/8 tails ≤1 s; KL 0.037/text identical; S1 3/5 within 0.5% (fresh 0.00, edit +0.30, read −0.09), write +0.68%, medium tok/s −9.33% but wall −16.9% (more prefix reuse: 14,701 → 11,081 evaluated); probes 6/6; switch control 3.096–3.121 s (32,768+145, bitwise vs I066 3/3), B 0.70–0.74 s (32,884+29, KL 0.039), 0 evictions both; MemAvailable min 32.59 GiB S1; **gates missed on the 400-token tail and the S1 metric → not pinned; B kept for growing sessions only, B002/stock stays default** | `/home/trav/p100-research/artifacts/I068/r01/` on p100-inference-server |
| I069-r01 | A2 dual-shape base-read checkpoint (exact) | B002 S4 `ebb8ad20` on the 5,000 profile (growing/S1/switch) | branch from `a2957a1`: `BASEEND=3` saves the stock split state + a 6-row cold rebuild; `BASEEND=4` saves it + a full 4,096-row cold rebuild | **closed.** `BASEEND=4` is bitwise at every turn (max |Δ| 0, 10/10), base text identical and turn 1 1.952 s at 32,768/72, but the base read is 36.51 → 41.60 s (**+13.9%**, over the 3% gate) and the session is a wash (71.1 vs 70.6 s) because the 4,096-row rebuild is the work turn 1 would have done; `BASEEND=3` is base +2.0% and turn 1 1.963 s but not bitwise (turn 1+ max |Δ| 1.43–1.60). Switch: 0 evictions, return 3.119–3.140 s at 32,768+145, **bitwise vs control 3/3**; extra cold state 691,941,376 B, 5,000 MiB still fits. S1 screening flat (−0.28…+0.46%); S0/CTest clean. No pin; B002/5,000 unchanged. | `/home/trav/p100-research/artifacts/I069/r01/` on p100-inference-server |
| I070-r01 | Pin the B-enabled agent profile (install + S0/smoke) | B002 S4 `ebb8ad20` on the shared 5,000 profile | I068 B binary `90bda05f` + `agent-profile-5000-turn.json` (canonical sha `0a27757e…`), installed as `/home/trav/inference/scream-flash-next/profile-agent.json` (raw `fb7b4290…`) | **pinned/served**: S0 load 141 s, greedy 391 (0.747 s), stream TTFT 0.033 s, clean shutdown; growing smoke turn 1 0.566 s / wall 53.034 s, KL 0.037, text identical; switch smoke return 0.722 s at 32,884/29, 0 evictions, KL 0.039, text identical; MemAvailable min 39.86 GiB. B002/stock and the shared profile unchanged. B is a classified variant (not bitwise); the 0.4% 406-token tail and the S1 medium-by-wall rule are documented | `/home/trav/p100-research/artifacts/I070/r01/` on p100-inference-server |
| P010-r01 | Bottleneck map and `FNX_PROF` overhead, IQ3_S 256K | `1f4d1a046656ac19c4f9c9badb09abe42eab589b` | same sources, `FNX_PROF=1` | Passed | `/home/trav/p100-research/artifacts/P010/manifest.md` on p100-inference-server |
| E010-r01 | Workload-signature expert placement, IQ3_S 256K | stock `expert-routes.bin` | placement learned from held-out S3 coding traces | Passed | `/home/trav/p100-research/artifacts/E010/manifest.md` on p100-inference-server |
| E020-r01 | Phase-specific decode/prefill budgets, IQ3_S 256K | default profile | prefetch-off below T=16, prefill tail 3400 MiB, dynamic 15 GiB | Passed | `/home/trav/p100-research/artifacts/E020/manifest.md` on p100-inference-server |
| E010-r02 | E010 placement + E020 slot budget (I015), IQ3_S 256K | stock placement, `FNX_EXPERT_DYN_GIB=13` | learned placement, `FNX_EXPERT_DYN_GIB=15` | Passed | `/home/trav/p100-research/artifacts/E010/r02/manifest.md` on p100-inference-server |
| E010-r03 | Combined-profile miss probe and DYN 14/15/16 sweep (I024, I016) | E010-r02 profile | probe arms; DYN 14 and 16 on the same placement | Passed | `/home/trav/p100-research/artifacts/E010/r03/manifest.md` on p100-inference-server |
| E010-r04 | I034 engine changes on the E010-r02 profile, re-baselined (I034 × E010-r02) | E010-r02 profile with the B001 binary | I034 binary `380f77a` on the same profile (learned placement, DYN 15) | Passed | `/home/trav/p100-research/artifacts/E010/r04/manifest.md` on p100-inference-server |
| E030-r01 | Lossless IQ3_S expert repack, IQ3_S 256K | `1f4d1a046656ac19c4f9c9badb09abe42eab589b` | 112-byte field-aligned IQ3_S blocks (`codex/p100-exp/e030-iq3s-repack` at `ed08ef6`) | Passed | `/home/trav/p100-research/artifacts/E030/manifest.md` on p100-inference-server |
| E030-r02 | Prompt-path reader for the 112-byte IQ3_S layout (I019) | `ed08ef6` (E030-r01 parent) | same branch: the prompt expert kernel's group staging and run extraction for the 112-byte blocks | Rejected | `/home/trav/p100-research/artifacts/E030/r02/manifest.md` on p100-inference-server |
| E030-r03 | Production-shape prompt gate: `k_job_v7` with the 112/128-byte IQ3_S layouts (I018, I019) | `380f77a` (I034 stack) | same branch: `jobv7_tile` group/run readers for the repacked layouts, `FNX_PF_JOBDUMP` | Rejected (gate 128 −7.18%; engine read +0.32%, edit −0.80%) | `/home/trav/p100-research/artifacts/E030/r03/manifest.md` on p100-inference-server |
| I023-r01 | Prompt expert-pass job shape and chunk-size sensitivity (I023) | B001-r01 control binary/profile | `codex/p100-exp/i023-prompt-utilization` at `8b96325` (`FNX_PF_JOBSTATS`); `FNX_PF_ROWS`, DYN and staging arms on the control binary | Passed | `/home/trav/p100-research/artifacts/I023/r01/manifest.md` on p100-inference-server |
| I026-r01 | Non-expert prompt phases and chunk/overlap attribution (I026) | B001-r01 control binary/profile | runtime arms: `FNX_PF_ROWS` 1024/2048/4096 with `FNX_PF_SP_MIN`, `FNX_PF_SP=0`, `FNX_PF_PASS` 2/8 | Passed | `/home/trav/p100-research/artifacts/I026/r01/manifest.md` on p100-inference-server |
| I028-r01 | Prompt hc sub-phase attribution (I028) | B001-r01 control binary/profile | `codex/p100-exp/i028-hc-profile` at `083fa1b` (`FNX_PF_HCSTATS`); `FNX_PF_PREP`/`FNX_PF_CONV` arms | Passed | `/home/trav/p100-research/artifacts/I028/r01/manifest.md` on p100-inference-server |
| I030-r01 | hc down/up GEMM shape and algorithm profile (I030) | B001-r01 control profile | `codex/p100-exp/i030-hc-gemm` at `2202a45`: exact down/up shapes, algorithm and layout sweep, cross-C parity | Passed | `/home/trav/p100-research/artifacts/I030/r01/manifest.md` on p100-inference-server |
| I031-r01 | Split hc down GEMM `ALGO1`→`ALGO2` (I031) | B001-r01 control binary | `codex/p100-exp/i031-hc-down-algo2` at `4496d72`: one-line `sp_algo` change | Passed | `/home/trav/p100-research/artifacts/I031/r01/manifest.md` on p100-inference-server |
| I029-r01 | Dense/attention/GDN path profile and switch screen (I029) | B001-r01 control binary/profile | `FNX_PF_ATTN_DEC`, `FNX_PF_GDN_CHUNK`, `FNX_PF_ATT_PIECES`, `FNX_PFX_ATTN_DMA` arms | Passed | `/home/trav/p100-research/artifacts/I029/r01/manifest.md` on p100-inference-server |
| I032-r01 | Dense `pf_dense_xh` dequant/GEMM split and candidate (I032) | B001-r01 control binary/profile | `codex/p100-exp/i032-dense-gemm` at `265ff5d` (`FNX_PF_DENSESTATS`) and `59c1e10` (exact-shape cuBLAS sweep) | Passed (profiled; no candidate promoted) | `/home/trav/p100-research/artifacts/I032/r01/manifest.md` on p100-inference-server |
| I033-r01 | Owner-only gate rows in `wq` (I033) | B001-r01 control binary/profile | `codex/p100-exp/i033-owner-gate` at `e2a3390`: per-card `wq` = q of all heads + gate of the card's own heads | Passed (parity; not promoted) | `/home/trav/p100-research/artifacts/I033/r01/manifest.md` on p100-inference-server |
| I034-r01 | Integration: I031 `ALGO2` + I033 owner-gate `wq` (I034) | B001-r01 control binary/profile | `codex/p100-exp/i034-integration` at `380f77a` (`0d19104` + `380f77a` on the control commit) | Passed (parity; not promoted) | `/home/trav/p100-research/artifacts/I034/r01/manifest.md` on p100-inference-server |
| I040-r01 | Four-arm cumulative run: placement profile × engine code (I040) | stock placement + DYN 13, B001 binary | learned + DYN 15 (B001 and I034 binaries) and stock + DYN 13 (I034 binary) | Passed | `/home/trav/p100-research/artifacts/I040/r01/manifest.md` on p100-inference-server |
| E040-r01 | S4 fixed-prefix replay: full re-prefill vs parked-conversation reuse at 8K/32K (E040) | I034 stack `380f77a`/`c0edbf9b…`, learned placement + DYN 15; full re-prefill | same stack; parked restore of the same conversation | Passed (performance; 8K text parity failed, attributed) | `/home/trav/p100-research/artifacts/E040/r01/summary.json` and `artifacts/E040/diag-readwindows0/` on p100-inference-server |
| I042-r01 | First-token logit parity of full re-prefill vs parked restore at 8K/32K (I042) | I034 stack `380f77a`/`c0edbf9b…`, learned placement + DYN 15; full re-prefill | same stack; parked restore; one matched-path pair per depth (`FNX_READ_WINDOWS=0`) | Passed (characterized; parity not bitwise: 0.58–1.04 max, KL 0.0007–0.028; 8K production flip is a near-tie) | `/home/trav/p100-research/artifacts/I042/r01/summary.json` on p100-inference-server |
| I044-r01 | In-process save/reload logit isolation at 8K/32K (I044) | diagnostic branch `codex/p100-exp/i044-reload-probe` at `f241221` (binary `21091efc…`); live first-token logits | same state after save→reset→load | Passed (bitwise exact) | `/home/trav/p100-research/artifacts/I044/r01/summary.json` on p100-inference-server |
| I045-r01 | S4 matrix: branching (8K/32K), rollback (8K), eviction (8K) | I034 stack; cold full-read controls | same stack; parked restore/checkpoint and eviction fallback | Passed (behavior; branch/rollback answer parity inconclusive — counting prompt not an oracle; eviction fallback + parity passed) | `/home/trav/p100-research/artifacts/I045/r01/summary.json` on p100-inference-server |
| I046-r01 | Logit-gated S4 matrix: branch/rollback/eviction first-token parity | stock binary; cold full-read controls | reuse arms with the passive `FNX_DUMP_FIRST_LOGITS` | Passed (4/4 logit gate; 8K top-1 near-tie 3 vs 1, KL 0.032; 32K KL 0.0065; eviction bitwise) | `/home/trav/p100-research/artifacts/I046/r01/summary.json` on p100-inference-server |
| I047-r01 | Later-token logit gate: branch/rollback/eviction steps 0–3 | I046 cold full-read controls | diagnostic branch `codex/p100-exp/i047-logit-trajectory` with `FNX_LOGIT_TRAJECTORY` | Passed (4/4 cells, all four steps; 8K near-tie at step 0, KL 0.027; 32K KL 0.0094; eviction bitwise) | `/home/trav/p100-research/artifacts/I047/r01/summary.json` on p100-inference-server |
| I048-r01 | Broader continuation set (3 paths) and six steps per S4 cell | I047 cold full-read controls | diagnostic branch `codex/p100-exp/i048-continuations` | Failed (1/4 cells; branch/rollback 2–7/18 steps > KL 0.05, worst 0.255; eviction bitwise) | `/home/trav/p100-research/artifacts/I048/r01/summary.json` on p100-inference-server |
| I049-r01 | Matched-path broader trajectory (`FNX_READ_WINDOWS=0`) for the I048 cells | I048 cold full-read controls | same 3 continuations × 6 steps, both arms on the prompt path | Failed (1/4 cells; matched branch 8K 6/18 KL 0.125, 32K 4/18 0.144, rollback 6/18 0.125; eviction bitwise) | `/home/trav/p100-research/artifacts/I049/r01/summary.json` on p100-inference-server |
| I050-r01 | Natural-continuation trajectory and chunk-aligned resume (I050) | I048 cold full-read controls; production prompt | same stack; each arm's own greedy answer tokens teacher-forced into both arms; aligned-checkpoint cells (base message boundary on a 4096-row chunk boundary, matched read path) | Passed as a diagnosis (aligned 2/2 cells bitwise, 24/24 dumps byte-identical; production natural paths fail 0/3, worst KL 0.2552; usable S4 gate = bitwise only for aligned resumes) | `/home/trav/p100-research/artifacts/I050/{r01,aligned}/summary.json` on p100-inference-server |
| I051-r01 | Chunk-aligned serving resume: message-boundary segments vs aligned checkpoints (I051) | I050 cold full-read controls; production fixture | engine `25041b9` (from `740c7bb`): A `FNX_SEG_ALL=1`; B `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1` | Passed the bitwise gate (A 2/2, B 2/2 cells; max Δ 0, KL 0). B 32K is bitwise with stock; B 8K differs by max Δ 2.0/KL 0.066 (same answer); A changes the cold reference (8K `1`→`41`, 32K `447`→`437`, max Δ 3.43/2.07) | `/home/trav/p100-research/artifacts/I051/{a-seg,b-align}/summary.json` and `summary-stock.{json,md}` on p100-inference-server |
| I054-r01 | Stock-transparent 8K aligned resume (I054) | I050 stock cold-read controls; I051 B as the toggled reference | engine `fc7e6ae7` (from `25041b9`): `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1`, interior aligned segments forced to the prompt path | Passed (stock-transparent at 8K and 32K: max Δ 0, KL 0 at every step; reuse vs control bitwise 2/2; 8K reuse 5.37 s, 32K 5.50 s; cache_n 4,096/28,672; held 0.93/3.22 GiB) | `/home/trav/p100-research/artifacts/I054/fix/summary.json` and `summary-stock.{json,md}` on p100-inference-server |
| I055-r01 | Minimal aligned-checkpoint retention (I055) | I050 stock cold-read controls; I054 full aligned set as the memory baseline | engine `302c6bce` (from `fc7e6ae7`): last aligned boundary + one older (`FNX_CKPT_ALIGN_OLD=1`), shared 2,000 MiB cache | Passed (stock-bitwise 2/2; 32K held 2,075,406,336 B = 98.96% of the 2,000 MiB budget, −40.0% vs I054; 8K 995,176,448 unchanged; cache_n 4,096/28,672; TTFT 5.37/5.52 s; no evictions) | `/home/trav/p100-research/artifacts/I055/fix/summary.json` and `summary-stock.{json,md}` on p100-inference-server |
| I056-r01 | Adaptive aligned retention / last-only headroom at 32K (I056) | I055 last+older; same-toggle cold reads | runtime `FNX_CKPT_ALIGN_OLD=0` on the I055 binary `99165ae8…`; branch prompt sharing 26,094 tokens | Passed (last-only normal 32K stock-bitwise, park 1,729,540,096 B = 82.47% of 2,000 MiB, 17.5% margin; branch last+older/ last-only bitwise with cache_n 24,576/16,384; the older state costs 345,866,240 B and saves 9.09 s on the 26,094 branch) | `/home/trav/p100-research/artifacts/I056/{last32,br-outer,br-last}/summary.json` on p100-inference-server |
| I057-r01 | Budget-aware aligned retention (I057) | I056 last-only at 2,000 MiB; I055 last+older | engine `8198c0d4` (from `302c6bce`): `FNX_CKPT_ALIGN_ADAPT=1`, 5% margin, exact saved-state projection; 2,000/3,000 MiB and the 26,094 branch, plus a 1,300 MiB drop revision | Partial pass: 2,000/3,000 keep the older at an exact 1,319 MiB (65.9%/44.0%), no eviction, bitwise and stock-bitwise; the 1,300 MiB revision evicted the base (branch1 full read; measured reused the live 28,672) — drop path inconclusive | `/home/trav/p100-research/artifacts/I057/{adapt2g,adapt3g,adapt3g-br,adapt13g}/summary.json` on p100-inference-server |
| I058-r01 | Fix the park/eviction held-bytes double count (I058) | I057 1,300 MiB revision (evicted); I057 keep cells | engine `06845f0b` (from `8198c0d4`): `bytes_held` counts shared checkpoint States once; 1,300/1,250 MiB and the 26,094 branch at 1,250 | Accounting fix passed (parked log exact 1,210,740,736 B); the 1,300/1,250 drop gate failed on capacity — the eviction charges the live lane (~660 MiB) as well, so the effective 32K occupancy is 1,814/1,979 MiB; the base is evicted and the branch fallback is not exercised (`cache_n` 0). The adaptive retention cannot create margin at 32K | `/home/trav/p100-research/artifacts/I058/{b13g,b12g,b12g-br}/summary.json` on p100-inference-server |

## Reproduction branches and archive

| Record | Local Git branch | Contents |
| --- | --- | --- |
| B001-r01 | `codex/p100-exp/b001-baseline-reproduction` | Baseline run and analysis scripts under `research/reproduction/B001/` |
| B002-r01 | `codex/p100-research-specs` | Harness runners and analyzers under `research/reproduction/B002/`; S1 binary from the I034 worktree `380f77a`, S4 rebuild from `06845f0b` in worktree `b002`; raw runs in `artifacts/B002/` (no engine change on this record). |
| I060-r01 | `codex/p100-research-specs` | Harness under `research/reproduction/I060/` (`run_s1.sh`, `analyze_i060.py`, `run_ctest.sh`; reuses B002's `b002_s1_arm.sh` verbatim); candidate binary from worktree `b002` at `06845f0b`, no rebuild; raw runs in `artifacts/I060/`. |
| E090-r01 | `codex/p100-research-specs` | Harness under `research/reproduction/E090/` (`e090_arm.sh`, `arms.sh`, `run_arm.sh`, `run_pair.sh`, `analyze_e090.py`); control binary from the i034 worktree `380f77a`, no rebuild; raw runs in `artifacts/E090/r01/`. |
| I043-r01 | `codex/p100-research-specs` | Harness under `research/reproduction/I043/` (`i043_session.py`, `analyze_i043.py`, `run_i043.sh`); control binary from worktree `b002` at `06845f0b`, no rebuild; raw runs and the recorded transcript in `artifacts/I043/r01/`. |
| I066-r01 | `codex/p100-research-specs` | Harness copy under `research/reproduction/I066/` (`i043_session.py`, `run_i066.sh`, `analyze_i066.py`); control binary from worktree `b002` at `06845f0b`, no rebuild; raw runs in `artifacts/I066/r01/`. |
| I067-r01 | `codex/p100-research-specs` | Harness under `research/reproduction/I067/` (`i067_s1_arm.sh`, `run_s1.sh`, `analyze_i067.py`); control binary from worktree `b002` at `06845f0b`, no rebuild; raw runs and the pinned `agent-profile-5000.json` in `artifacts/I067/r01/`. |
| E030-r04 | `codex/p100-exp/e030-row-schedule` | Engine at `37c9fee0` (build `build-sched`, binary `f34c1602…`); `engine/tools/e030_r04_micro.cu`; runners/summarizers under `research/reproduction/E030/r04/`; raw runs in `artifacts/E030/r04/`. |
| E100-r01 | `codex/p100-research-specs` | Harness under `research/reproduction/E100/` (`s5.py`, `run_e100.sh`, `summarize_e100.py`); raw cells in `artifacts/E100/r01/` (no engine change on this record). |
| P010-r01 | `codex/p100-exp/p010-profiling-reproduction` | Profiling, diagnostics and reporting scripts under `research/reproduction/P010/` |
| E010-r01 | `codex/p100-exp/e010-workload-placement` | Placement experiment and harness |
| E020-r01 | `codex/p100-exp/e020-phase-budgets` | Phase and slot budget harness |
| E010-r02 | `codex/p100-exp/e010-workload-placement` | Reuses that branch's `e010_arm.sh`; the integration runner, verdict and report scripts are in `artifacts/E010/r02/` (no code change) |
| E010-r03 | `codex/p100-exp/e010-workload-placement` | The probe binary from that branch; runner, sweep verdict and probe/sweep reports in `artifacts/E010/r03/` (no code change) |
| E010-r04 | `codex/p100-exp/i034-integration` | I034 at `380f77a`; per-arm runner, profiles and logs in `artifacts/E010/r04/` (no engine change on this record) |
| E030-r01 | `codex/p100-exp/e030-iq3s-repack` | Measured commit `ed08ef6` and a later commit with the smoke, summary and packing benchmark helpers |
| E030-r02 | `codex/p100-exp/e030-iq3s-repack` | Prompt-path fixture at `0ae6361` (`engine/tools/e030_prompt.cu`, `e030_prompt_kernel.inc`); engine sources unchanged |
| I023-r01 | `codex/p100-exp/i023-prompt-utilization` | `FNX_PF_JOBSTATS` prompt-pass CSV diagnostics at `8b96325` (`32ac7d2` plus the stage-event fix); runners and arm profiles in `artifacts/I023/r01/` |
| I026-r01 | — (control binary only) | Runtime `SP`/`SP_MIN`/`PASS` arms; runner and per-arm logs in `artifacts/I026/r01/` |
| I028-r01 | `codex/p100-exp/i028-hc-profile` | `FNX_PF_HCSTATS` sub-step timing at `083fa1b`; runners and arm profiles in `artifacts/I028/r01/` |
| I030-r01 | `codex/p100-exp/i030-hc-gemm` | Standalone `i030_hc_gemm.cu` and cross-C parity `i030_hc_gemm_cross.cu` at `2202a45`; source, CSV and manifest in `artifacts/I030/r01/` |
| I031-r01 | `codex/p100-exp/i031-hc-down-algo2` | One-line `sp_algo` change at `4496d72`; runners, profiles and logs in `artifacts/I031/r01/` |
| I029-r01 | — (control binary only) | Runtime attention/GDN switch arms; runners, profiles and logs in `artifacts/I029/r01/` |
| I032-r01 | `codex/p100-exp/i032-dense-gemm` | `FNX_PF_DENSESTATS` split at `265ff5d` and the exact-shape cuBLAS microbench at `59c1e10`; runners, CSVs and manifest in `artifacts/I032/r01/` |
| I033-r01 | `codex/p100-exp/i033-owner-gate` | Per-card `wq` row subset (`qrows_gate`) and the `qg` layout `[q all heads | gate own heads]`; runners, profiles and logs in `artifacts/I033/r01/` |
| I034-r01 | `codex/p100-exp/i034-integration` | `4496d72` (I031) then `e2a3390` (I033) on the control commit; runners, profiles and logs in `artifacts/I034/r01/` |
| I040-r01 | `codex/p100-exp/i034-integration` | Four arms from the two profiles (`expert-routes.bin` + DYN 13, `expert-routes-e010.bin` + DYN 15) and the two binaries (`a556323c…`, `c0edbf9b…`); runner, profiles and logs in `artifacts/I040/r01/` |
| E040-r01 | `codex/p100-exp/e040-context-cache` | Harness only (no engine/bench change): S4 fixed-prefix/replay fixture, schedule runner and summary/manifest tools under `research/reproduction/E040/`. Timed requests used the script set at `4ebee17` (fixture + calibrated 8K/32K corpus); the branch then adds resume support, telemetry aggregation, the artifact manifest and the parity-separated summary (`be68536`), which do not change the measured path. The `FNX_READ_WINDOWS=0` attribution pair ran from `72d362b`. |
| I042-r01 | `codex/p100-exp/e040-context-cache` | Same harness branch at `b17cb60`: `s4_fixture.py --dump-first-logits` (the engine's existing passive `FNX_DUMP_FIRST_LOGITS`), `i042_compare.py` (top-1/max-Δ/KL/classes/controls) and `run_i042.sh`; raw dumps and summaries in `artifacts/I042/r01/`. No engine or bench change. |
| I044-r01 | `codex/p100-exp/i044-reload-probe` | Engine probe at `f241221` (`FNX_RELOAD_PROBE` in `engine/src/session.cpp` and `engine/tools/sfnx.cpp`) built as binary `21091efc…`; harness `codex/p100-exp/e040-context-cache` at `86c106b`; raw `live1/restored/live2` dumps and summary in `artifacts/I044/r01/`. |
| I045-r01 | `codex/p100-exp/e040-context-cache` | `i045_matrix.py`, `i045_summary.py`, `run_i045.sh` at `dae231c`; eight observations (branch 8K/32K, rollback 8K, evict 8K; reuse + cold control) with the stock `c0edbf9b…` binary; per-observation files and summary in `artifacts/I045/r01/`. No engine or bench change. |
| I046-r01 | `codex/p100-exp/e040-context-cache` | `i045_matrix.py --dump-first-logits`, `i046_compare.py`, `run_i046.sh` at `ad2b11a`; eight observations (branch 8K/32K, rollback 8K, evict 8K; reuse + cold control) with the stock `c0edbf9b…` binary; raw first-token dumps and summary in `artifacts/I046/r01/`. No engine change. |
| I047-r01 | `codex/p100-exp/i047-logit-trajectory` | Engine trajectory probe at `050426d` (save the read state, feed the last token and 18,19,22, dump 4 steps, restore), binary `a459c21f…`; harness at `407eb0a` `i045_matrix.py --logit-trajectory`, `i047_compare.py`, `run_i047.sh` on `codex/p100-exp/e040-context-cache`; raw step dumps and summary in `artifacts/I047/r01/`. |
| I048-r01 | `codex/p100-exp/i048-continuations` | Engine probe at `740c7bb` (multi-continuation `FNX_LOGIT_CONTINUATIONS`; `PATH.<n>.<c>.<step>`), binary `88c5da64…`; harness `i045_matrix.py --logit-continuations`, `i048_compare.py`, `run_i048.sh` at `fb3058a` on `codex/p100-exp/e040-context-cache`; raw step dumps and summary in `artifacts/I048/r01/`. |
| I049-r01 | `codex/p100-exp/i048-continuations` | Diagnostic binary `88c5da64…`; harness `i045_matrix.py --extra-env FNX_READ_WINDOWS=0`, `run_i049.sh` at `17e74c3`; raw step dumps and summary in `artifacts/I049/r01/`. Both arms read the tail through the prompt path. |
| I050-r01 | `codex/p100-exp/i048-continuations` (engine unchanged) | Harness `i050_matrix.py`, `i050_compare.py`, `run_i050.sh` on `codex/p100-exp/e040-context-cache` at `045e4d4` (matrix probe-keying `58cbb4b`, schedule `df7d38d`, validity gate `045e4d4`); raw step dumps and summaries in `artifacts/I050/{r01,aligned}/` plus the retained invalid smoke in `artifacts/I050/smoke/`. |
| I051-r01 | `codex/p100-exp/i051-chunk-aligned-resume` | Engine toggles at `25041b9` on `740c7bb` (`engine/src/session.cpp`); harness `run_i051.sh`, `i051_stock.py` and the I050 matrix/comparator (`--cache-mib` at `8c37e36`) on `codex/p100-exp/e040-context-cache`; raw dumps and summaries in `artifacts/I051/{a-seg,b-align}/` plus `summary-stock.{json,md}`. |
| I054-r01 | `codex/p100-exp/i054-stock-transparent-align` | Engine `fc7e6ae7` on `25041b9` (`engine.hpp`, `prefill.cu`, `session.cpp`; binary `6f0d571b…`); harness `run_i054.sh`, `i051_stock.py --cells`, matrix/comparator at `e746c4e1` on `codex/p100-exp/e040-context-cache`; raw dumps and summaries in `artifacts/I054/fix/` plus `summary-stock.{json,md}`. |
| I055-r01 | `codex/p100-exp/i055-min-aligned-checkpoints` | Engine `302c6bce` on `fc7e6ae7` (`engine/src/session.cpp`; `FNX_CKPT_ALIGN_OLD`, binary `99165ae8…`); harness `run_i055.sh` at `6f76ab8f` + the I050 matrix/comparator and stock comparison on `codex/p100-exp/e040-context-cache`; raw dumps and summaries in `artifacts/I055/fix/`. |
| I056-r01 | `codex/p100-exp/i055-min-aligned-checkpoints` (runtime toggle) | Engine `302c6bce`/binary `99165ae8…`; harness `i050_matrix.py --branch-chars/--scenario branch_trunc`, `i050_compare.py`, `run_i056.sh` at `2a198ba4` on `codex/p100-exp/e040-context-cache`; raw dumps and summaries in `artifacts/I056/{last32,br-outer,br-last}/`. |
| I057-r01 | `codex/p100-exp/i057-adaptive-retention` | Engine `8198c0d4` on `7a0138f9` (`session.cpp`; exact `c.kv->total()` projection; `FNX_CKPT_ALIGN_ADAPT`/`_MARGIN`, binary `d32a1079…`); the first build `7a0138f9`/`f90beafb…` is retained as `attempt1-adapt2g`; harness `run_i057.sh` at `080ea035` on `codex/p100-exp/e040-context-cache`; raw dumps and summaries in `artifacts/I057/{adapt2g,adapt3g,adapt3g-br,adapt13g}/`. |
| I058-r01 | `codex/p100-exp/i058-held-bytes` | Engine `06845f0b` on `8198c0d4` (`engine/src/session.cpp`; `bytes_held` dedupes shared States; binary `1fbbe03d…`); harness `run_i058.sh` at `1f407dc3` + the I050 matrix/comparator and stock comparison on `codex/p100-exp/e040-context-cache`; raw dumps and summaries in `artifacts/I058/`. |

The archived scripts preserve the lab paths used for the original runs. The raw archive stays on the server and has a checksum-verified workstation copy in the sibling `Scream-P100-lab-artifacts` directory. The copy of the live E030 clock log is a verified snapshot through the byte offset captured during transfer.

Add one row and a detail heading per comparison, such as `E010-r01`. Use statuses `planned`, `running`, `passed`, `rejected`, `inconclusive` or `blocked`. For B001, `passed` means a reproducible control was established. Preserve completed records and link follow-on entries when a decision changes. Reference comparisons by ID from experiment commits, follow-up ideas and any PR the maintainer chooses to publish.

## Records

### B001-r01 — exact Flash-Next IQ3_S 256K baseline

- Task/status/operator/window: B001 / passed / omp agent, 2026-11-28 02:30–03:40 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start and after every repeat.
- Specs, control, candidate, parent and harness/fixture SHAs: specs `codex/p100-research-specs` at `34c92863d67eec5d3abcc6c826fe1ea68604ee24` (bundle in the archive); control `1f4d1a046656ac19c4f9c9badb09abe42eab589b`; candidate none; harness `bench/bench.py` from the control tree (byte-identical at `34c9286`); Strata v0.2.9 fixture `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`; llama.cpp headers `3cf03257f219afbe7334045ff7c6a06ac68c627d`; engine binary sha256 `a556323c583a646f04dfb94f6db447e1ef92301ebdbdc71ec03d38fa4425c738`.
- Stratum (model, profile, cards/topology, workload and cache state): ISTA-DASLab GSQ-RCO IQ3_S (two shards) + MTP `--spec 4 --lookup 15`, projector on CPU; the lab's 256K profile with 64 GB-mode semantics (`--max-context 262144`, `--conversation-cache-mib 2000`, `FNX_PLE_RAM=0`, `FNX_EXPERT_DYN_GIB=13`, `FNX_ROUTE_PRIOR=0`); 2×P100-PCIE-16GB on Gen3 x16, 200 W cap, driver 580.178.04, CUDA 12.8.93, Ubuntu 24.04.5, 94.1 GiB RAM; S1 benchmark on a fresh engine load per repeat, no global cache drops. Repeat 1 saw warm model-file page cache from earlier production use; the 26.8 GiB lookup table is read through page cache and was warm for the long read. Repeats 2–5 were measured warm; repeat 1 is retained but is the only consistent cold-ish read sample.
- Intentional differences and fixed parameters: shared profile with only `exe`/`cwd`/`log` moved to the control build and run directory, loopback `api_key: none`, `FNX_EXPERT_PROFILE` pointing at the control tree's tracked copy, port 18085. No engine switch changed; same binary, fixture, prompts and profile for all repeats.
- Suites, primary metric, guardrails, parity requirements and run budget: S0 (build, CTest 10/10, health, short greedy, clean shutdown), S1 (harness default order), S3 bounded quality set, S6 (topology/copy/disk preflight and 1 s telemetry), S7 (image prompt). Primary metric: repeatability of `fresh.tok_s` and `long.read_tok_s`; gates: greedy and streamed outputs identical across repeats, CTest pass, 0 MiB per card after shutdown. Budget: 5 valid repeats, max 6 attempts; 5 attempted, 5 valid, no S1 exclusions.
- Reproduction commands and effective configuration location: archive scripts `run_repeat.sh`, `start_repeat.sh`, `finish_repeat.sh`, `s3_bounded.sh`, `analyze.py`; per-repeat `profile.json`, `commands.txt`, `build.log`, `server.log`, `engine.log`, `bench.log`, `bench.json`, `greedy.json`, `stream.json`, telemetry; `manifest.md`.
- Archive path and manifest/checksum; retention or access limits: `/home/trav/p100-research/artifacts/B001/` on `p100-inference-server`, trav-only, retained; model asset hashes in `preflight/model-assets.sha256`; specs bundle sha256 `27212a11542a87baa1365eb115028f99a7b99b7a320da6185fbe8212519b9066`.
- Valid/attempted pairs, order, exclusions and rationale: repeats 01–05 serial in that order, all valid. Repeat 01's ssh client was disconnected after load; its S1 ran in a new shell against the same loaded engine, so the numbers are retained. Its unbounded S3 attempt was stopped after 7 min with no output to protect the window and replaced by `s3-bounded` (separate load).
- Correctness/quality and uncovered cases: greedy probe `17 × 23 = **391**` and the streamed answer were identical in 5/5 repeats; image answer `Rdeča in modra` in 5/5; CTest 10/10. Bounded S3: English 16/16, 5/5 functions (3,503 tokens, 69.66 tok/s), 5/5 edits (0 refused edits, 2/5 byte-equal to reference, 2,531 tokens, 59.71 tok/s); task self-check 45+26 reference cases pass. Not covered: S2 fixed-token streaming suite, S4 cache/checkpoint, S5 concurrency, full S3, and the 512K 96 GB profile stratum.
- Decision, limitations, and follow-up idea IDs: passed — reproducible control (S1 CV ≤0.6% on all throughput metrics). The numbers are warm-cache steady state; the +26.6% long-read and +12–18% medium deltas against the upstream 64 GB-mode reference are cache-state effects, not engine differences. 3 of 12 fresh requests hit the 300-token cap while thinking (empty answer; speed unaffected). Follow-ups: I005 (512K stratum), I006 (S2 and cold-cache protocol), I007 (harness bounds), I008 (concurrency baseline).

| Workload / metric / unit | Control median [min, max] | Candidate median [min, max] | Median paired change | Samples |
| --- | --- | --- | --- | --- |
| Fresh writing, 12 prompts × 300 tok (tok/s) | 65.70 [65.06, 65.84] | — | — | 5 |
| Edit Python, 1,197 tok (tok/s) | 92.60 [92.40, 92.70] | — | — | 5 |
| Edit Markdown, 1,224 tok (tok/s) | 98.35 [97.85, 98.45] | — | — | 5 |
| Read 38,862-tok prompt, warm PLE cache (tok/s) | 1,021.3 [1,007.0, 1,021.9] | — | — | 5 |
| Write after that read (tok/s) | 60.30 [59.30, 60.50] | — | — | 5 |
| Medium 2,029 / 3,586 / 5,259 / 7,142 / 11,081 / 14,212 / 20,243 tok (tok/s) | 739 / 851 / 910 / 840 / 1,003 / 934 / 968 | — | — | 5 each |
| Image first answer (s) | 2.97 [2.92, 3.08] | — | — | 5 |
| Image follow-up writing (tok/s) | 52.10 [50.90, 55.10] | — | — | 5 |
| Engine load to `/health` loaded (s) | 140 [106, 145] | — | — | 5 |
| Stream TTFT, short warm prompt (s) | 0.080 [0.078, 0.082] | — | — | 5 |

Against the GUIDE 64 GB-mode reference (fresh 63.8, edits 93.6/99.2, cold read 807, write 57.4, medium 628/741/795/736/898/825/862): fresh +3.0%, edits −1.1%/−0.9%, warm read +26.6%, write +5.1%, medium +17.7/+14.8/+14.5/+14.1/+11.7/+13.2/+12.3%. S6 during S1: SM 1328 MHz, 117 W median per card, 215 W peak, 66 °C max; host-to-card copy 12.42/12.43 GB/s, card-to-host 13.16 GB/s, both cards 11.77+11.77 GB/s; disk 0.833 GB/s sequential, 3,793 random 128 KiB reads/s.

### P010-r01 — bottleneck map and `FNX_PROF` overhead, IQ3_S 256K

- Task/status/operator/window: P010 / passed / omp agent, 2026-11-28 04:10–05:20 UTC, `p100-inference-server`.
- Specs/control: specs `34c9286`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b`; binary `a556323c…`; Strata server fixture `c62d5e3`; upstream split sources compared at Strata v0.2.10 `ffa80d73133ea5c548aefe57889a16e8085a938f` (`src/split/`, PROVENANCE.md).
- Stratum: same as B001-r01 (IQ3_S 256K, 64 GB-mode switches), one fresh load per arm, cards idle between arms.
- Hypothesis: `FNX_PROF=1` costs about 2% of a decode window; decode time is split between missing-expert copies/waits (`cache`) and expert row kernels (`gu`/`down`); prompt reads are compute-bound and only expose PLE file reads when the page cache is cold.
- Suites and primary metrics: S1 `fresh,edit,long,medium` on 3 alternating off/on pairs (overhead = on/off on `fresh.tok_s` and `long.read_tok_s`); phase shares from `fnx prof` decode and prompt lines; S6 topology/copy/disk and 1 s telemetry; one targeted PLE cold/warm probe. S2 fixed-token suite is absent (gap).
- Cache protocol: no global drops; the PLE probe uses `posix_fadvise(DONTNEED)` on the IQ3_S second shard only, then reads a 38,862-token prompt; a second read reuses the conversation prefix and is not a warm control.
- Budget: 6 arms, max 8; one cache-probe load.

Approach map (status from SWITCHES/HISTORY; local effects re-checked only where measured here):

| Mechanism | Switch/profile | Source | Status | Prior outcome (source) | Affected phase | Gap |
| --- | --- | --- | --- | --- | --- | --- |
| Static expert placement, RAM/VRAM split | `FNX_EXPERT_RAM_GIB=29`, `FNX_EXPERT_PROFILE`, `FNX_EXPERT_DYN_GIB=13` | `engine/src/model.cpp`, `engine/src/moe.cuh`, `engine/src/engine.cu` | Kept | 29 GiB RAM + 13 GiB dynamic; learned route profile slower (SWITCHES) | decode `cache`, `gu/down`; prompt staging | no demand-miss counters in this profile |
| Next-layer prefetch | `FNX_PREFETCH=1`, `WANT=6`, `MIN_T=4` | `engine/src/engine.cu` 1926–1943, `p100_dma_box.cuh` | Kept | edits py 91.0→97.5, md 98.5→102.9 (SWITCHES) | decode `cache` | guesses are not scored by default (`fnx: noc` needs memo/probe) |
| Copy engine + split | `FNX_P100_DMA=1`, `FNX_DMA_SPLIT=2` | `engine/src/p100_dma.cuh`, `p100_dma_box.cuh` | Kept | fresh 61.05→62.49; edits +2–3% (SWITCHES) | decode `cache` | none measured on this host |
| Prompt staging/lend, job variant | `FNX_PF_LEND=1`, `FNX_PF_STAGE_*`, `FNX_PF_TAIL_MIB=3000`, `FNX_PF_JOBV=7`, `FNX_READ_WINDOWS=144` | `engine/src/prefill.cu`, `pf_common.cuh` | Kept | read 835→906 (+mode 7 1005 at 96 rows); smaller staging reads −19–33% (SWITCHES) | prompt `gu/down`, `att`, `end` | staging/PLE overlap not separated |
| KV arena borrowing | `FNX_ARENA=1` | `engine/src/model.cpp`, `elastic.*` | Kept | 524k positions in 16 GB cards | context growth | none for 256K |
| CPU experts / exact CPU path | `FNX_CPU_EXPERTS`, `FNX_CPU_EXACT`, `FNX_CPU_SHARE` (off) | `engine/src/p100_cpu.cuh`, `cpu_experts.*` | Off | +26% fresh / +107–121% edits on a narrow-PCIe host (GUIDE) | decode misses | not measured on IQ3_S 64 GB mode here |
| MTP draft + lookup | `--spec 4`, `--lookup 15`, `FNX_ROUND_MS` | `engine/src/session.cpp` | Kept | draft ~1.4–1.9 ms/round against verify ~26–35 ms | decode `draft` | none |
| Rejected variants | router/stream/`xmad`/row blocks/LRU-LFU/learned placement/one-hop/memo/dense-h/refill | SWITCHES "Our other switches", HISTORY "Tried and dropped" | Rejected | router off critical path; kernels memory-bound; one-hop +1.4% but different bits; memo edits −7–14% | decode/prompt compute | no local re-run |
| Server scheduling/batching | Strata v0.2.9 `serve/server.py`, `FNX_BATCH_*` | Strata `serve/server.py` | Batch 1 | one request at a time | admission, TTFT | no local concurrency baseline |
| CUDA graph replay | lazy window graphs, `FNX_PRECAP*`, `FNX_CAPTURE_AFTER` | `engine/src/engine_common.cu:59–73,286–345`, `engine/src/engine.cu:1952` | On for windows | capture per row count; graph update on change (SWITCHES) | decode launch overhead | marks inside graphs still add nodes |
| Speculation and context reuse | `--spec 4`, `--lookup 15`, `FNX_CKPT*`, conversation cache | `engine/src/session.cpp`, `engine/src/prefill.cu` | On | draft ~1.4–1.9 ms/round; checkpointed reads resume near an edited turn | decode `draft`, prompt `end` | policy sweeps are E090; RAM/NVMe checkpoints are E040 |

Phase map: `PK_ROUTER`/`CACHE`/`GU`/`DOWN`/`JOIN`/`SUM` are marked in `engine/src/engine.cu:1802–1943`; attention in `1675–1705`; `PK_PLE` at `1978`; prompt keys `PF_*` in `engine/src/prefill.cu:1639–2096`. PLE table reads and token embeddings happen in `Engine::embed_rows` (`engine/src/engine.cu:1403–1450`) outside the `pf_prof` keys and partly overlap the previous prompt pass.

Instrumentation overhead (three alternating pairs, on/off, same binary/profile; S1 in harness order):

| S1 metric | `FNX_PROF=1` median change | Pair values |
| --- | ---: | --- |
| fresh writing | **−4.18%** | −4.48, −4.18, −4.09% |
| edit py | −0.59% | −0.76, −0.59, −0.22% |
| edit md | +0.36% | −0.05, +0.36, +0.41% |
| read 38,862 tok | −0.10% | −0.20, −0.06, −0.10% |
| write after read | −2.19% | −2.19, −0.35, −5.33% |
| medium 36k ch read | −0.30% | −0.30, +0.10, −0.60% |

The cost is in short decode windows: `prof_mark` inserts a stamp kernel at each phase boundary (about 15–20 marks a layer × 48 layers), which is negligible per prompt row but ~1.2 ms in a ~29 ms two-row window. Use `FNX_PROF=1` for phase attribution, never for fresh-decode throughput.

Phase map from the three profiled arms (mean ms a window; share of the window):

| Phase | T=2 (28.90 ms) | T=4 (43.31 ms) | T=16 (150.71 ms) | Prompt long pass (0.956–0.983 ms/row) |
| --- | ---: | ---: | ---: | ---: |
| `gu` expert gate/up | 7.03 (24%) | 12.36 (29%) | 46.21 (31%) | 23% |
| `down` expert down | 4.24 (15%) | 7.74 (18%) | 40.83 (27%) | 13% |
| `hc` hyper-connections | 5.45 (19%) | 6.45 (15%) | 16.29 (11%) | 12% |
| `router` route + slot plan | 2.62 (9%) | 3.09 (7%) | 7.81 (5%) | 3% |
| `qkvz+ab` mixer projections | 2.16 (7%) | 2.40 (6%) | 7.53 (5%) | 11% (`qkvz`) |
| `sum` inter-card ring | 1.44 (5%) | 3.04 (7%) | 7.33 (5%) | 3% |
| `att` attention | 1.16 (4%) | 1.51 (3%) | 3.87 (3%) | 10% |
| `cache` plan/publish (not the wait) | 0.21 (0.7%) | 1.16 (2.7%) | 2.32 (1.5%) | not a prompt key |
| `ple` PLE layer compute | 0.11 (0.4%) | 0.13 (0.3%) | 0.38 (0.3%) | not a prompt key |

Prompt long passes read at 0.956–0.983 ms/row (gu 23%, down 13%, hc 12%, qkvz 11%, att 10%, gdn 7–8%, qkv 6–7%). Expert GEMMs are the largest block in every phase (39% at T=2, 47% at T=4, 58% at T=16, 36% prompt); hyper-connections, mixer projections and the ring sum are the next tier. VRAM at the load: 12.71 GiB weights a card (4.04 GiB experts), 7.21 GiB dynamic buffers, 489 MiB free before warm-up and 207 MiB after.

Diagnostics (FNX_PROF=1 throughout; exploratory, one arm each):

| Arm | T=2 window | T=4 window | T=5 window | T=16 window | Fresh / edit py / edit md | Long read |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| default (DMA on, overlap) | 28.90 ms, cache 0.21 | 43.31 ms, cache 1.16 | 58.59 ms, cache 1.38 | 150.71 ms, cache 2.32 | 63.0 / 92.3 / 98.4 tok/s | 1,020 tok/s |
| synchronous copy (`FNX_P100_DMA=0`, `FNX_OVER_MIN_T=100`) | 29.81 ms, cache **4.92** | 46.61 ms, cache **12.88** | 67.31 ms, cache **26.28** | 192.13 ms, cache **87.93** | 59.4 / 75.9 / 78.3 tok/s | 1,020 tok/s |
| prefetch off (`FNX_PREFETCH=0`, FNX_PROF=1) | 28.75 ms, cache 0.21 | 42.29 ms, cache 0.21 | 55.45 ms, cache 0.21 | 156.66 ms, cache 0.21 | 63.6 / 89.9 / 96.1 tok/s | 1,020 tok/s |

Synchronous copies expose the copy work that the default overlap hides: +3.1% at T=2, +7.6% at T=4, +14.9% at T=5 (edit decode) and +27.5% at T=16 (lookup-accelerated edit windows), with edits 18–20% slower. This is an upper bound because the diagnostic also replaces the copy engine with the copy kernel; long-read prefill is unchanged, so prompt staging hides its copies. The 88 ms of copy at T=16 exceeds the 46 ms of compute, so overlap alone cannot hide it all.

Prefetch off costs edits 2.3–2.6% overall but is 2.4% faster at T=4 and 5.4% faster at T=5, while T=16 loses 3.9% (its `gu`+`down` rise from 87.0 to 98.2 ms as the wait returns). The profile's `FNX_PREFETCH_MIN_T=4` therefore helps lookup-accelerated windows and hurts small edit windows; per-phase prefetch budgets are a direct E020 test.

PLE cache probe: `posix_fadvise(DONTNEED)` on the IQ3_S second shard dropped `Cached` from 71.3 to 50.1 GB (21.2 GB; `MemAvailable` +1.0 GB), then a 38,862-token read ran at 983.2 tok/s against B001-r01's warm 1,021.3 tok/s (−3.7%). The second read is not a warm control: the conversation cache reused the prefix (`prompt_n=5`). On this host the loaded 64 GB-mode profile does not expose a disk bottleneck for long reads; the GUIDE's 807 tok/s cold figure is a fully cold table in a 58 GiB cgroup.

S6 re-check on the same host: each card Gen3 x16 (max x16), host→card 12.43 GB/s, card→host 13.17 GB/s, both cards 11.77+11.77 GB/s; NVMe 0.833 GB/s sequential, 3,859 random 128 KiB reads/s; SM 1328 MHz, 118–121 W median per card, 215 W peak, 66–68 °C across arms. No thermal or clock throttling.

Decision: **passed**. `FNX_PROF` is usable for phase attribution (≤0.6% on prefill and edits) but not for fresh-decode timing (−4.18%). The profile's own `cache` key understates copy work: synchronous copies put 5–88 ms a window in `cache` versus 0.2–2.3 ms reported by the overlapped default, because DMA waits sit inside `gu`/`down`.

Ranked implementation order from this evidence:

1. **E010 (predictive expert placement).** The lookup-accelerated edit path (T=16) spends 88 ms copying against 46 ms computing, and the default still exposes 41 ms (27.5% of the window); edits fall 18–20% when copies are serialized. Overlap alone cannot hide copy bytes greater than compute, so better placement/prediction is the only lever that reduces PCIe work. Add the missing wait counters first (I009).
2. **E020 (phase-specific scheduling).** T=5 edit windows still expose 14.9%; prefetch helps T=16 (+3.9% when off) but hurts T=5 (5.4% faster when off). Per-phase slot/staging budgets and prefetch thresholds are a low-risk, same-bits test. I010.
3. **E030 (native layout/kernels).** Expert GEMMs plus hyper-connections are 39–58% of decode and 36–48% of the prompt pass, the largest single block, but prior `xmad`/row-kernel variants tied or lost (memory-bound). Gate with the I011 microbenchmark before repacking.

Fresh prompts mostly hide copies (3.1% at T=2, 7.6% at T=4), so their gains must come from E030/E020 rather than placement. Long reads are compute-bound and only 3.7% slower with 21 GB of PLE evicted.

### E010-r01 — workload-signature expert placement, IQ3_S 256K

- Task/status/operator/window: E010 / passed / omp agent, 2026-11-28 05:20–07:56 UTC, `p100-inference-server`.
- Specs/control/candidate: specs `34c9286`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b`; experiment branch `codex/p100-exp/e010-workload-placement` at `a17b1e4` (adds only `FNX_PROBE_FILE` export of `FNX_PREFETCH_PROBE` counters), `aa598cc` (training/placement/timing harness), `2a0d5ed` (blend revision and reporting); timing arms use the control binary `a556323c…`; probe arms use the experiment binary `60e5482a…`.
- Stratum: B001-r01's IQ3_S 256K profile, identical pool (`FNX_EXPERT_RAM_GIB=29`, `FNX_EXPERT_DYN_GIB=13`, `FNX_EXPERT_DYN_MIN` default), exact routing (`FNX_ROUTE_PRIOR=0`), prefetch and DMA as in the profile. Only `FNX_EXPERT_PROFILE` differs.
- Hypothesis: a placement ranked by a held-out coding-agent session keeps the edit workload's hot experts resident, reducing demand misses and PCIe copy bytes on the lookup-accelerated T=16 edit path; target +5% on edit tok/s with no more than 3% regression on fresh/long reads. Placement changes residency only: router picks and weights must match.
- Training: bounded S3 coding tasks (`a`, five functions `spiral slug davcna razdeli delovni`, five edits `zaloga preimenuj valuta razvrsti strani`) through the server with `FNX_ROUTE_COUNT=1`, `FNX_ROUTE_FILE=…`; the S1 bench is held out by project and prompt set.
- Suites and metrics: S1 `fresh,edit,long,medium` on 5 alternating stock/learned pairs (3 screening + 2 confirmation); primary = arithmetic mean of the two S1 edit subtests (edit py and edit md tok/s); guardrails fresh, long read and medium 36k, each no worse than 3%; greedy parity; P010 S6 topology/copies apply. Threshold/miss/wasted counts from two `FNX_PREFETCH_PROBE=1` probe arms with `FNX_PROBE_FILE`.
- Cache protocol: one fresh engine load per arm, no cache drops; training and probe runs separate from timing arms.
- Budget: one training run, 3 screening pairs, 2 confirmation pairs (five paired timing strata), 2 probe arms, and a 2-pair blend revision screen.

Training and placement:

- Training run 05:53:21–05:59:42 UTC (6m21s including a 140 s load), S3 tasks 16/16 English, 5/5 functions, 5/5 edits; `FNX_ROUTE_COUNT=1` collected 6,907,680 decode + 4,407,190 prompt picks into a 196,608-byte trace (1,545 zero counts).
- Learned placement `8ebee633…` (stock `8d691149…`): top-quartile expert overlap 38.7% (min 21.1, max 61.7%). Residency: stock 14,599 experts (29.0 GiB) in RAM, 3,474 permanent / 6,503 dynamic; learned 14,587 in RAM, 3,470 permanent / 6,519 dynamic; both 42.0 GiB RAM experts.
- Production arms run with route counting off; training/counting cost exists only in the trace run.

Five alternating pairs (3 screening + 2 confirmation), control binary, only `FNX_EXPERT_PROFILE` differs:

| Metric | Stock median | Learned median | Median paired change | Pair values |
| --- | ---: | ---: | ---: | --- |
| fresh writing | 65.76 | 64.42 | **−1.90%** | −2.19, −2.48, −1.77, −1.81, −1.90 |
| edit py | 92.65 | 102.00 | **+10.25%** | +10.25, +10.03, +9.98, +10.48, +10.27 |
| edit md | 98.25 | 100.80 | **+2.60%** | +2.44, +3.26, +2.60, +3.23, +2.54 |
| mean of edit py+md | 95.35 | 101.40 | **+6.29%** | +6.23, +6.55, +6.18, +6.75, +6.29 |
| long read | 1,022.1 | 1,022.2 | +0.04% | +0.04, −0.03, −0.01, +0.09, +0.08 |
| long write | 59.50 | 57.50 | **−4.33%** | −0.34, −4.33, −4.54, −3.36, −4.66 |
| medium 36k read | 1,003 | 1,003 | +0.10% | +1.52, −0.10, −0.10, +0.10, +0.20 |

Probe counters (edit test, probe path, cumulative per layer-window): stock 58.36 picked, 35.50 guessed correctly (60.8% of picked), **14.33 demand misses**, 53.7% of them prefetched, **10.65 wasted copies**; learned 58.32 picked, 35.48 correct (60.8%), **12.35 demand misses (−13.8%)**, 53.4% prefetched, **9.77 wasted copies (−8.3%)**. Same 31,161 layer-windows and the same picked count: placement changed residency, not routing. Probe-path edit speed also rose (py 74.5 → 81.4, md 77.2 → 79.5 tok/s).

Decision: **passed** on the predeclared primary (mean edit +6.29%, five pairs) and guardrails (fresh −1.90%, long read +0.04%, medium +0.10%, all within 3%). The cost is writing after a long read: −4.33% median, which was not a predeclared guardrail but is large enough to flag. Greedy/streamed output is identical across all timing arms. Adoption should be scoped to edit-heavy coding sessions until the long-write trade-off is fixed.

Blend revision (α=0.5 stock/trace counts, two pairs): mean edit **+0.70%** (py +0.59, md +0.82), fresh −0.15%, long read −0.06%, long write +0.34%, medium −0.10%. **Rejected**: averaging flattens the hot/cold ranking and erases the placement gain; it removes the long-write cost but leaves no speedup. Try α≥0.8 or a broader training trace next (I012).

### E020-r01 — phase-specific decode/prefill budgets, IQ3_S 256K

- Task/status/operator/window: E020 / passed / omp agent, 2026-11-28 08:30–10:40 UTC, `p100-inference-server`.
- Specs/control/candidate: specs `34c9286`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b`; experiment branch `codex/p100-exp/e020-phase-budgets` at `0df48c6` (phase screen harness) and `9474768` (slot screen, confirmation, probe); no engine source change; control binary `a556323c…`; default 256K profile with the stock placement.
- Stratum: B001-r01; control pool `FNX_EXPERT_RAM_GIB=29`, `FNX_EXPERT_DYN_GIB=13`, exact routing, prefetch/DMA defaults. The slot arm changes `FNX_EXPERT_DYN_GIB` to 15 (2 GiB more experts dynamic, RAM 42→44 GiB; VRAM expert slots unchanged); the phase arms change only the named threshold switches.
- Hypothesis: P010 showed next-layer prefetch helps the lookup-accelerated T=16 edit windows but hurts T=4/T=5 windows; disabling it below T=16 should recover the small-window loss without losing the wide-window gain. Long-read prefill is compute-bound with copies staged; raising `FNX_PF_TAIL_MIB` from 3000 to 3400 keeps more experts during a read. After those thresholds proved flat, a slot-budget follow-up gives 2 GiB more experts a host copy so the cache can follow the edit's rotating experts.
- Arms: phase screen — control, decode `FNX_PREFETCH_MIN_T=16`, prefill `FNX_PF_TAIL_MIB=3400`, combined, two alternating orders; slot screen — control vs `FNX_EXPERT_DYN_GIB=15`, two screening + three confirmation pairs.
- Suites and metrics: S1 `fresh,edit,long,medium`; primary mean edit py+md for the decode, combined and slot arms, long read and medium 36k for the prefill and combined arms; guardrails 3% on the other metrics; greedy parity; S6 telemetry, peak VRAM/RAM from engine logs. S2 fixed-token, S3 bounded and S5 concurrency are not run (gap).
- Cache protocol: one fresh load per arm, no cache drops.
- Budget: six phase-budget pairs (two per arm: decode, prefill, combined) plus five slot-budget pairs (`FNX_EXPERT_DYN_GIB=15`: two screening, three confirmation).

Phase-budget screen (two alternating pairs, each arm vs its own control):

| Arm | mean edit | fresh | long read | long write | medium 36k |
| --- | ---: | ---: | ---: | ---: | ---: |
| decode `FNX_PREFETCH_MIN_T=16` | −0.34% | +0.33% | −0.03% | −1.40% | −0.15% |
| prefill `FNX_PF_TAIL_MIB=3400` | +0.04% | +0.22% | −0.03% | −1.55% | −0.30% |
| combined | −0.52% | +0.56% | −0.14% | −2.81% | −0.25% |

All three are in the noise or slightly negative; none meets the 5% threshold. The default prefetch and staging thresholds are already at a local optimum for this profile.

Slot budget: `FNX_EXPERT_DYN_GIB=15` (from 13), five pairs (two screening + three confirmation):

| Metric | Stock | DYN=15 | Median change | Pair values |
| --- | ---: | ---: | ---: | --- |
| fresh writing | 65.90 | 66.10 | +0.29% | +0.29, +0.23, +0.67, +0.75, −0.08 |
| edit py | 92.50 | 99.20 | **+7.24%** | +7.34, +7.46, +6.91, +7.03, +7.24 |
| edit md | 98.10 | 103.30 | **+5.11%** | +5.09, +5.30, +5.52, +5.11, +4.89 |
| mean edit py+md | 95.30 | 101.25 | **+6.18%** | +6.18, +6.35, +6.19, +6.04, +6.03 |
| long read | 1,021.8 | 1,021.1 | −0.08% | −0.08, −0.08, +0.01, −0.11, −0.05 |
| long write | 59.50 | 58.70 | −1.18% | −2.68, +0.67, +3.79, −1.18, −3.79 |
| medium 6k / 36k / 72k | 740 / 1,003 / 967 | 746 / 1,003 / 967 | +0.54 / 0.00 / +0.10% | |

Residency: permanent 3,474 → 2,453 experts (6.8 → 4.8 GiB), dynamic 6,503 → 7,524 (13.0 → 15.0 GiB); RAM holds 42.0 → 44.0 GiB of experts. VRAM free is unchanged (489 MiB after load, 299 MiB warm), context 262,144 still loads, and the expert pool size is unchanged. Greedy/streamed output is identical.

Mechanism probe (edit test, probe path, same instrumented binary): stock DYN13 14.33 demand misses and 10.65 wasted copies a layer-window; DYN15 12.87 (−10.2%) and 10.13 (−4.9%), with the same picked count (58.36 vs 58.37) and 60.8% guessed correctly. Probe-path edit speed also rose (py 74.5 → 79.9, md 77.2 → 79.8 tok/s). No direct transition-cost counter exists; the end-to-end latency and these miss/waste counts are the evidence.

Decision: **passed**. The predeclared prefetch/staging phase arms were rejected in the noise; the slot-budget follow-up clears the 5% threshold (mean edit +6.18%, five pairs) with all designated guardrails within 3% (fresh +0.29, long read −0.08, medium 0.00). Long-write is −1.18% median within a noisy ±3.8% range. Additive with E010 is untested; the two both target edit misses (I015).

### E030-r01 — lossless IQ3_S expert repack, IQ3_S 256K

- Task/status/operator/window: E030 / passed on the kernel gate, engine arm untested / omp agent, 2026-11-28 11:00–12:30 UTC, `p100-inference-server`, exclusive engine use.
- Candidate as measured: `codex/p100-exp/e030-iq3s-repack` at `ed08ef6` (branch from the control commit); microbench `build-micro/split/split_e030_micro` sha256 `afd79026e8e889c987d6cdc38770f13d558302ec463e69bf39675e7a8862c9e4`.
- Specs, control, candidate, parent and harness/fixture SHAs: specs `codex/p100-research-specs` at `0e8a3dd`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c583a646f04dfb94f6db447e1ef92301ebdbdc71ec03d38fa4425c738`); candidate `codex/p100-exp/e030-iq3s-repack` from the control commit; harness `bench/bench.py` from the control tree; Strata v0.2.9 fixture `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Stratum (model, profile, cards/topology, workload and cache state): ISTA-DASLab GSQ-RCO IQ3_S (two shards) + MTP `--spec 4 --lookup 15`; B001-r01's 256K profile unchanged (`FNX_EXPERT_RAM_GIB=29`, `FNX_EXPERT_DYN_GIB=13`, `FNX_ROUTE_PRIOR=0`, prefetch/DMA as profiled); 2×P100-PCIE-16GB, Gen3 x16; S1 on a fresh engine load per arm. Only the candidate's expert layout (and, for the engine arm, one toggle) differs.
- Hypothesis: the decode expert row kernel (`engine/src/p100_moe_rows.cuh`, `k_moe_rows<21>`) spends a measurable part of a window on byte realignment and field extraction: `group_load` normalizes every 16-byte load to a shifted word window (about 4 integer ops a word), then `run_words` extracts each run's `qs`, signs, `qh`, scale and `d` with further shifts. A lossless repack can remove both without changing a single value or product.
- Exact layout change (candidate): the 110-byte `block_iq3_s` (`d, qs[64], qh[8], signs[32], scales[4]`) becomes a 112-byte block with its bytes permuted to `qs[64], signs[32], qh[8], scales[4], d[2], pad[2]`. 112 = 7×16, so every 8-run group starts 16-byte aligned and every field starts on a 4-byte boundary: the kernel loads 7 `uint4` and reads `qs`, signs, `qh`/scale/`d` from fixed word lanes with no generic realign and no cross-word shifts. Rows grow by 2 bytes a 256-value block (110→112, +1.8%); the block's values, signs, scales and `d` are untouched, so the row kernel's arithmetic and order are identical and its outputs must be bitwise equal.
- Packing: host-side permutation of each IQ3_S expert row at load (`tensor_convert`/`model.cpp` hook), measured for wall time and extra RAM/VRAM bytes; no runtime cost in the window. Rejected fallback (only if the 112-byte arm shows no gain): a fully materialized 128-byte block (16 bytes a run, +16.4%) as the upper bound of extraction removal.
- Scope note: this file has IQ3_S gate/up tensors on a minority of layers (the other gate/up tensors are IQ3_XXS/IQ2_S; down experts are IQ4_NL/Q2_0/IQ4_XS). The decision is therefore made on the named kernel workload (gu and down kernel time on an IQ3_S layer), with the full-engine S1 run reported as a bounded confirmatory arm: a per-kernel gain can move the whole model by at most that layer share.
- Suites, primary metric, guardrails and correctness: microbench screen (S6-style, real weights from the GGUF, per-card geometry gu n_out=640/K=2560 and down n_out=2560/K=320, 10 expert jobs, T=2/4/8/16, kernel ms from CUDA events; weight-read-only kernel as the bandwidth floor; occupancy and register use from the compiler and `cudaOccupancyMaxActiveBlocksPerMultiprocessor`; Nsight Compute if it supports sm_60). Primary: gu+down kernel ms at T=2/4/16, threshold ≥5% reduction, no more than 3% regression on the read-only floor, prompt-path kernel and down kernel. Then S1 `fresh,edit,long,medium` (paired, alternating) for the bounded engine effect, with the predeclared acceptance that the engine metric is confirmatory only. Correctness: bitwise-equal kernel outputs against the control kernel on the same weights/activations/jobs; engine greedy and streamed parity; CTest; packing round-trip equality on every IQ3_S expert row.
- Cache protocol: one fresh load per engine arm; microbench weights copied to VRAM before the timed loop (no PCIe traffic timed); no global cache drops.
- Budget: one candidate and up to two focused revisions; microbench screening variants (control, repack, read-only floor) then at most three screening engine pairs and five confirmation pairs; stop at a decision or exhausted budget.
- Archive path: `/home/trav/p100-research/artifacts/E030/` on `p100-inference-server` (raw logs, kernel fixtures, per-arm profiles outside Git); `manifest.md` with SHAs, binary hashes and file list.

Kernel gate, `run-06` / `run-07` (two valid runs, each 11 paired interleaved samples a stratum, card at its boost clock; real blk.17 IQ3_S gate/up rows, 160 experts, per-card geometry, the engine's decode job shape: one job a distinct expert, n = 1, njobs = 10 T, njobs_cap 160):

| Window | Jobs | GGUF layout ms | 112-byte ms | 112 paired change | 128-byte ms | 128 paired change | GGUF achieved GB/s | 112 achieved GB/s |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| T=2 | 20 | 0.0861 | 0.0791 | **−8.2% / −8.1%** | 0.0810 | −6.0% / −6.0% | 163 | 181 |
| T=4 | 40 | 0.2108 | 0.1595 | **−24.3% / −24.3%** | 0.1743 | −17.3% / −17.3% | 134 | 180 |
| T=5 | 50 | 0.2875 | 0.2416 | −16.0% / −15.8% | 0.2571 | −10.6% / −10.6% | 122 | 148 |
| T=8 | 80 | 0.4275 | 0.3405 | −20.3% / −20.3% | 0.3225 | −24.6% / −24.5% | 132 | 168 |
| T=16 | 160 | 1.2916 | 0.7859 | **−39.2% / −39.2%** | 1.2622 | −2.3% / −2.2% | 87 | 146 |

Paired ranges are ±0.1–0.3 pp (11 samples). The 112-byte repack wins at every measured window, 8.2–39.2%; the 128-byte materialization wins less at four of five windows and costs 16.4% more expert bytes, so it is not adopted. A 256-byte expert-stride pad changes nothing (−0.1 to +0.1%), so the 4 KiB-aligned 112-byte stride is not a page-camping effect. Registers from `cuobjdump --dump-resource-usage` (no local memory): TT=2 80 GGUF / 78 112, TT=4 88 / 86, TT=6 96 / 103, TT=8 106 / 103, TT=16 139 / 128.

Correctness: the 112-byte repack round-trips 1,024,000 blocks to the GGUF bytes; the kernel's outputs are bitwise equal to the GGUF layout for all four arms on both the narrow engine shape (20–160 jobs of one row) and a wide 10×16 shape, 1,638,400 floats each, in both valid runs. The row math and its order are unchanged; only field positions differ.

Costs: the host permutation runs at 4.6 GB/s (0.024 s per 112 MB); the model's IQ3_S gate/up is 10 of 48 layers, 3.60 GB a card, so ~0.8 s and +65 MB a card (+15 MB of it in the VRAM slots, well inside the 489 MiB free at load).

Build and S0 on the candidate branch: `strata-split-2` built (sha256 `204169504f1655a9c892fa8cc38a35a8dcac64acf7e23b68c3cb474aa7e9457f`), CTest 10/10; a fresh load on the shared 256K profile took 136 s, `/health` reported loaded, the greedy probe answered `17 × 23 = **391**`, clean shutdown and 0 MiB on both cards (`artifacts/E030/engine/s0/`). The engine calls the GGUF layout (`p100_moe_rows_phase` passes layout 0); the repacked path is not reachable from the engine until I019. The read-only floor arm is latency-bound and its grid does not follow `njobs`, so it is not a bandwidth ceiling; the kernel's own achieved rate is the headroom evidence.

Attempts and exclusions (all retained in the archive):

| Attempt | Result | Disposition |
| --- | --- | --- |
| Wide shape (10 jobs × T rows), sequential layout batches, run-01 | 112 −5.3% at T=2, −16.1% at T=4, **+17.9% at T=8** | superseded by interleaved sampling |
| Wide shape, interleaved pairs, run-02 | 112 −19.0% at T=1, −4.7% at T=2, −16.0% at T=4, **+17.4% at T=5**, **+17.8% at T=8**, −1.4% at T=16 | exploratory: not the engine's job shape (per-token compute dominates) |
| Wide shape, stride pads, run-03 | padding ≤0.4%; same TT swings | rules out expert-stride page camping |
| Wide shape at steady clocks, run-04 | T=1/T=2 reproduced (−19.1%, −5.6%) before the run was stopped | rules out DVFS as the cause |
| Specialized loader skipping `group_load`'s 8/4-byte passes, run-05 | parity failed: 160 of 640 rows differed | rejected: IQ3_S rows are 1100 bytes, so starts cycle 0/12/8/4 mod 16 and three of four rows need those passes |

Decision: **passed on the kernel gate.** The lossless 112-byte repack cuts the IQ3_S gate|up row kernel 8.2–39.2% at the engine's decode job shapes with bitwise-identical outputs, so the kernel is instruction-bound, not DRAM-bound (87–204 GB/s of the card's nominal ~500 GB/s), and field extraction is on the critical path. The full-engine arm was not run: the decode layout needs the prompt path (`gemm4`/`k_gemm4_job`) to read the 112-byte blocks too, which this budget did not implement, and the engine-level effect is bounded to ≤2.5% by the layer share (10 of 48 layers' gate|up are IQ3_S; gu is 24–31% of decode, so 0.41% at T=2, 1.5% at T=4 and 2.5% at T=16 if applied). Adoption needs I018/I019 (the other expert types and the prompt path), not a bigger win on IQ3_S alone. Follow-ups: I018–I022.

### E030-r02 — prompt-path reader for the 112-byte IQ3_S layout

- Task/status/operator/window: E030-r02 / rejected / omp agent, 2026-11-29, `p100-inference-server`, exclusive engine use.
- Parent/control/candidate: parent and control `ed08ef6` (E030-r01's measured commit, GGUF layouts on every path); candidate on the same branch: the prompt expert kernel's group staging and run extraction for the 112-byte layout.
- Why this revision: E030-r01 gained 8.2–39.2% on the decode `gu` row kernel but cannot reach the engine until the prompt path reads the repacked rows (I019). The prompt pass is latency-bound, not bandwidth-bound: P010's long pass runs 0.956–0.983 ms a row, of which `gu` is 23%; the card reads the expert matrices at only ~15 GB/s in that pass (a 96-token chunk's ~430 distinct experts, a job of ~2 rows each, one expert read a job). The candidate reader replaces, per 112-byte group, 8 aligned `uint4` loads plus a cross-lane realign and `run_load_s`'s per-run field extraction with 7 aligned `uint4` loads and fields at fixed word lanes.
- Exact change (candidate): `gemm4_kernel`/`launch4` gain a layout template: staging `sg` holds 7 `uint4` a group at a 16-byte boundary (no `off`, no shift), extraction reads the 28 stored words (`[qs64][signs32][qh8][scales4][d2][pad2]`); arithmetic, order, tables and tile shape unchanged, so outputs must be bitwise equal. Same 110→112 bytes a block (+1.8%) as r01.
- Suites, primary metric, guardrails and correctness: kernel fixture on real blk.17 IQ3_S gate|up rows of one card (K 2560, n_out 640), the prompt path's shapes — 10 experts with 2 rows a job (the engine's typical prompt job), 48 rows (one full 48-token tile) and 96 rows (two tiles, PF_JOB 96) — kernel ms from CUDA events, 11 paired interleaved samples, layouts GGUF / 112 / 128. Primary: prompt `gu` kernel ms at 2 and 48/96 rows, threshold ≥5% reduction; guardrails: bitwise-equal outputs, no more than 3% regression on any shape. Then, only if the kernel gate passes, one length-matched S1 long-read pair (`fresh,edit,long,medium`) as confirmatory evidence with the engine-level effect bounded by the 10-of-48-layer IQ3_S share (≤1% on `long.read_tok_s`); no engine claim if it is under the noise.
- Cache protocol: weights copied to VRAM before the timed loop; one fresh engine load an arm for the S1 pair; no global cache drops.
- Budget: one candidate and up to one focused revision; 3 kernel shapes x 11 paired samples x 2 runs, then at most 2 S1 pairs.
- Archive path: `/home/trav/p100-research/artifacts/E030/r02/` on `p100-inference-server`; raw logs outside Git.

Fixture and result: `engine/tools/e030_prompt.cu` with `engine/tools/e030_prompt_kernel.inc` (candidate `codex/p100-exp/e030-iq3s-repack` at `0ae6361`; tool built as `split_e030_prompt` sha256 `9b145a2e628980a5841810cc995eb5c34d0c9acf9d5efe73df66f11baa8a65e4`). Real blk.17 IQ3_S gate|up rows of one card (K 2560, n_out 640), 10 experts, the prompt path's job shapes; the reader under test is `gemm4`'s group staging (`sg` + aligned loads + `run_load_s`), which is structurally the same reader the production `jobv_tile` (mode 4, the IQ3_S profile's `FNX_PF_JOBV=7` fallback) uses. 11 paired interleaved samples a shape, card at boost; two valid runs (run-03, run-04, identical within 0.1 pp; run-01 hit a misaligned launch in the harness's GGUF arm, run-02 failed parity on a harness indexing bug — both fixed, both retained).

| Rows a job (tiles) | weight bytes read | GGUF ms | 112 ms | 112 paired | 128 ms | 128 paired | GGUF achieved GB/s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 (1) | 7.04 MB | 0.2811 | 0.2882 | **+2.5% / +2.5%** | 0.2908 | **+3.5% / +3.5%** | 25.0 |
| 48 (1) | 7.04 MB | 0.3159 | 0.3255 | **+3.0% / +3.0%** | 0.3278 | **+3.8% / +3.8%** | 22.3 |
| 96 (2) | 14.08 MB | 0.6126 | 0.6389 | **+4.3% / +4.3%** | 0.6422 | **+4.8% / +4.9%** | 23.0 |

Paired ranges ≤0.05 pp. Outputs are bitwise equal to the GGUF arm on every shape (12,800 / 307,200 / 614,400 floats). The repacked readers are 2.5–4.8% **slower** at every shape: the prompt pass runs at 22–25 GB/s of the card's ~500 (latency-bound, as P010 implied), where +1.8% (112) and +16.4% (128) expert bytes cost more than the few realign and extraction instructions they remove.

Decision: **rejected.** The 112-byte layout does not pay for itself on the prompt path, so I019 is closed and the engine-level adoption route for E030-r01's decode gain stays blocked on purpose (a decode-only repack would corrupt long reads). The prompt pass's lever is utilization, not layout: 22–25 GB/s with a job of ~2 rows a 48-row tile means the weight read per job dominates; measure tile/job shape and expert batching (E100/E020) before another layout attempt. No engine S1 pair was run: the kernel gate failed, so the stop rule applies. Follow-ups: I019 closed, I023 added.

### E030-r03 — production-shape gate and 128-byte IQ3_S layout (rejected at engine level)

- Task/status/operator/window: E030-r03 / rejected (gate passed at −7.18%; engine arm read +0.32%, edit −0.80%) / omp agent, 2026-11-30, `p100-inference-server`, exclusive engine use.
- Parent/control: `380f77a` (I034) with the E010-r02 profile (learned `expert-routes-e010.bin`, `FNX_EXPERT_DYN_GIB=15`); candidate adds E030's prompt-path repack to that stack. B001 `1f4d1a0` remains the cumulative control.
- Why a revision: E030-r02 rejected the 112-byte layout on `gemm4`/`launch4` with 10 experts and uniform 48/96-row jobs, not on the production prompt kernel. The profile runs `FNX_PF_JOBV=7` (`k_job_v7`/`jobv7_tile`), and I023-r01 measured the real chunk: 418.6 distinct experts, 712 jobs, mean **57.5 rows/job** (47 jobs ≤2 rows, 86 ≤4, 132 ≤8), 40,960 picks. The r02 fixture's 10-expert block count also under-fills the card (50–100 blocks vs ~4,500 in production), so its 22–25 GB/s and +2.5–4.3% regression may not transfer.
- Gate: capture one 4096-token chunk's exact `BigJob`s from layer 17 with `FNX_PF_JOBDUMP`; `e030_prompt7` runs `p100_moe_mode` mode 7 (GGUF), 8 (112-byte) and 9 (128-byte) on those jobs. Primary: whole gate|up prompt launch ms at the production distribution, threshold ≥5% reduction; guardrails: bitwise-equal outputs on every job, no more than 3% regression on any other arm, bytes/GB/s reported. 11 paired interleaved samples, two runs.
- Engine arm (only if the gate passes): load-time repack of the IQ3_S gate|up experts at `FNX_IQ3S_LAYOUT=2` (128-byte runs), prompt `k_job_v7` mode 9 and decode `p100_moe_rows_phase_l` layout 2, then S1 `fresh,edit,long,medium`: five alternating pairs against the I034 stack (incremental) and B001 (cumulative). Primary: `long.read_tok_s`; secondary: mean edit; guardrails: fresh and medium 36k within 3%, long write reported. Correctness: greedy, streamed and 128-token text identical; residency/RAM/VRAM from engine logs; parity of the prompt and decode expert outputs.
- Cache protocol: the dump run uses `FNX_PF_JOBDUMP` with a fresh load and is not timed; the gate copies weights to VRAM before timing; the S1 arms use one fresh engine load an arm and no cache drops.
- Budget: one candidate and up to two focused revisions; gate 3 arms × 11 samples × 2 runs; engine at most five screening plus five confirmation pairs. Stop on a failed parity, a failed kernel gate, or the budget.
- Archive path: `/home/trav/p100-research/artifacts/E030/r03/` on `p100-inference-server` (dump, CSVs, logs, parity, profiles), raw outside Git.

Gate dump (`FNX_PF_JOBDUMP`, layer 17, card 0, 4096-token chunk): 719 jobs, 40,960 picks, mean 56.97 rows/job, range 1–96; jobs ≤2/≤4/≤8/≤16/≤32 = 54/81/122/181/255. This matches I023-r01's production shape (712 jobs, mean 57.53) rather than r02's 10-expert fixture.

`e030_prompt7`, real blk.17 IQ3_S gate|up rows, GGUF vs 112-byte group vs 128-byte run, 11 paired interleaved samples a run:

| Arm | run-01 ms | run-02 ms | Paired vs GGUF | Achieved GB/s |
| --- | ---: | ---: | ---: | ---: |
| GGUF 110-byte blocks | 18.5042 | 18.5047 | — | 27.4 |
| 112-byte group | 18.4581 | 18.4588 | **−0.24% / −0.26%** | 27.9 |
| 128-byte run | 17.1770 | 17.1802 | **−7.18% / −7.18%** | 34.3 |

Parity: both layouts bitwise equal to GGUF on all 719 jobs (0 of 26,214,400 floats differ) in both runs.

Gate decision: the 112-byte group is neutral at the production shape, so E030-r02's prompt-path rejection stands for that layout. The **128-byte run layout cleared the ≥5% gate at −7.18%** on the whole prompt gate|up launch, despite +16.4% expert bytes.

Engine arm: five alternating S1 pairs, control = I034 `c0edbf9b…`; candidate = r03 `8e11d3b4…` with `FNX_IQ3S_REPACK=1 FNX_IQ3S_LAYOUT=2`; both on the learned placement + DYN 15 profile, one fresh load an arm.

| Metric | Control median | Candidate median | Median paired change | Pair range | Pairs |
| --- | ---: | ---: | ---: | --- | ---: |
| Long read (primary) | 1,045.0 | 1,048.0 | **+0.32%** | +0.19 … +0.34% | 5 |
| Mean edit py+md | 106.60 | 106.35 | **−0.80%** | −1.07 … +0.05% | 5 |
| Long write | 58.5 | 58.1 | **−0.85%** | −1.52 … +0.69% | 5 |
| Fresh writing | 65.68 | 65.67 | +0.05% | −0.18 … +0.38% | 5 |
| Medium 36k read | 1,026 | 1,030 | +0.39% | +0.19 … +0.39% | 5 |

Correctness: greedy `17 × 23 = **391**`, streamed and 128-token text byte-identical in **5/5 pairs**. Residency identical (2,452 permanent / 7,537 dynamic, 44.0 GiB RAM); VRAM free after load 301 → 139 MiB; card 0 weights 12.62 → 12.81 GiB (experts 4.45 → 4.59 GiB); load 132.9 → 135.3 s. Every arm read 48.2 GB from disk with no page-cache reuse.

Decision: **gate passed, engine arm rejected.** The prompt kernel gain is real and bitwise (7.18%), but only 10 of 48 layers are IQ3_S, so the long-read bound is 0.23 × 10/48 × 7.18% ≈ **0.34%**; the measured +0.32% matches it. The +16.4% expert bytes also apply to decode, where edit falls 0.80% and long write 0.85%; that cost exceeds the prompt gain. The 112-byte layout is neutral on the prompt, so it offers no engine route either. Do not adopt either layout for the edit-heavy stack. A future prompt-only or phase-specific layout would need to avoid the decode byte cost; the 128-byte copy alone costs ~2.1 GiB a card and is not viable beside the DYN 15 pool (I041).

### E010-r02 — E010 placement with the E020 15 GiB dynamic budget (I015)

- Task/status/operator/window: E010-r02 / passed / omp agent, 2026-11-29, `p100-inference-server`, exclusive engine use; 12:55–14:32 UTC, 14 loads.
- Constituents and control: control = stock `expert-routes.bin` (`8d691149…`) with `FNX_EXPERT_DYN_GIB=13`; E010-r01 = the S3-trained placement `expert-routes-e010.bin` (`8ebee633…`, sha in the E010 archive) at DYN 13; E020-r01 = stock placement at DYN 15; candidate = learned placement at DYN 15. Control binary `a556323c583a646f04dfb94f6db447e1ef92301ebdbdc71ec03d38fa4425c738` (no code change on any arm; profiles only, as both components were measured).
- Hypothesis and the open question: both components cut the decode window's demand misses (placement −13.8%, DYN 15 −10.2%) and both raised mean edit throughput about 6.2–6.3% over five pairs. They may act on the same misses — then the combination is at most the larger component, not the sum — or on different ones, then up to ~12%. The placement's long-write cost (−4.33% at DYN 13) may also shrink under the larger dynamic pool.
- Suites, primary metric and guardrails: S1 `fresh,edit,long,medium` on a fresh load an arm (the E010/E020 protocol, `bench/bench.py` from the control tree, Strata v0.2.9 `c62d5e3`). Primary: mean of edit py+md tok/s, control vs combined over five alternating pairs. Guardrails: fresh, long read and medium 36k within 3% of the control; long write reported (the E010 cost) with its pair spread; peak RAM/VRAM and residency from the engine logs; greedy and streamed outputs identical across arms; CTest not applicable (no code change).
- Design and stop rule: one four-arm screening cycle (control, placement, DYN 15, combined, in that order), then five alternating confirmation pairs (ABBA order). If the combined mean-edit gain is at or below the larger component's gain plus 1 pp at screening, stop there and report non-additivity rather than spend the confirmation budget.
- Cache protocol: one fresh engine load an arm, no global cache drops; the S1 long read follows the earlier subtests as in B001/E010/E020.
- Budget: 14 loads (4 screening + 10 confirmation), about 90–100 minutes; stop at a decision or the budget.
- Archive path: `/home/trav/p100-research/artifacts/E010/r02/` on `p100-inference-server` (per-arm profiles, logs, bench.json, telemetry), raw outside Git.

Screening cycle (pair-01, one load an arm, in order control → placement → DYN 15 → combined; S1):

| Arm | Mean edit tok/s | edit py | edit md | fresh | long read | long write | medium 36k |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| control (stock, DYN 13) | 95.20 | 92.70 | 97.70 | 65.86 | 1,023.4 | 60.1 | 1,007 |
| placement (DYN 13) | 101.55 (**+6.67%**) | 102.30 | 100.80 | 64.54 | 1,023.3 | 57.3 | 1,006 |
| DYN 15 (stock) | 100.90 (**+5.99%**) | 99.20 | 102.60 | 66.18 | 1,022.1 | 58.7 | 1,005 |
| combined | 105.70 (**+11.03%**) | 106.00 | 105.40 | 65.11 | 1,022.6 | 58.0 | 1,004 |

The screening stop rule did not fire: the combined gain was 4.36 pp above the larger component, so the five confirmation pairs ran (pair-02 control→combined, pair-03 combined→control, alternating).

Confirmation, five alternating pairs, combined vs control (per-run values in the archive):

| Metric | Control median | Combined median | Median paired change | Pair values | Samples |
| --- | ---: | ---: | ---: | --- | --- |
| fresh writing | 65.68 | 65.30 | **−0.56%** | −0.90, −0.52, −0.56, −1.46, −0.33 | 5 |
| edit py | 92.70 | 106.00 | **+14.46%** | +14.46, +14.08, +14.47, +14.58, +14.20 | 5 |
| edit md | 98.00 | 105.40 | **+7.34%** | +7.55, +7.27, +8.67, +7.34, +7.22 | 5 |
| mean of edit py+md | 95.35 | 105.70 | **+10.85%** | +10.91, +10.58, +11.49, +10.85, +10.61 | 5 |
| long read | 1,021.6 | 1,022.8 | +0.07% | −0.32, +0.19, +0.07, +0.02, +0.13 | 5 |
| long write | 59.90 | 58.00 | **−2.85%** | −4.30, −2.85, +1.18, −2.86, −2.67 | 5 |
| medium 36k | 1,005 | 1,005 | +0.00% | −0.10, +0.40, −0.10, 0.00, 0.00 | 5 |

Additivity: the components summed to 12.66 pp at screening against 11.03 pp combined (87% of the sum), and on confirmation 10.85 pp; by subtest the combination is 83% of the py sum and 96% of the md sum. The mechanisms are largely independent, as their shapes imply: the placement changes which experts are permanent (E010), the budget changes how many are dynamic (E020).

Residency (engine logs, identical on all six combined arms): 2,452 experts (4.8 GiB) permanent in VRAM, 7,537 (15.0 GiB) dynamic, RAM holds 44.0 GiB of experts (control: 3,474 permanent 6.8 GiB, 6,503 dynamic 13.0 GiB, 42.0 GiB RAM); VRAM free after the model 5,641 of 16,269 MiB (control 5,043) — the combination leaves more VRAM free, not less. Load 135–141 s an arm; no arm failed, no GPU or port left busy.

Correctness: all 14 arms answered the greedy and the streamed probe identically (`17 × 23 = **391**`); no code change, so arithmetic is the control binary's.

Decision: **passed.** The predeclared primary (mean edit +10.85% over five pairs) clears the 5% threshold, and the designated guardrails hold (fresh −0.56%, long read +0.07%, medium 0.00%, all within 3%). The combination is recommended over either component alone (E010 +6.29%, E020 +6.18%) and over the failed 50/50 blend (I012). The long-write cost of the trained placement persists at −2.85% median [−4.30, +1.18] — reduced from E010's −4.33% but not removed; scope adoption to edit-heavy coding sessions until I012/I014 resolves it.

Limitations: one host, one S1 harness workload and one placement trace (30 requests of one project); the combined arm has no probe counters, so "independent misses" is inferred from the additive throughput rather than counted (I024); the medium set's coarse rounding (integer tok/s) hides sub-1% effects. Follow-ups: I015 closed; I024, I016, I014, I012.

### E010-r03 — combined-profile probe and DYN sweep (I024, I016)

- Task/status/operator/window: E010-r03 / passed / omp agent, 2026-11-29, `p100-inference-server`, exclusive engine use; 14:45–15:44 UTC, 10 loads.
- Parent/control: E010-r02 passed (learned placement + `FNX_EXPERT_DYN_GIB=15`, mean edit +10.85% over five pairs). This record answers two questions it left open: whether the placement and the slot budget cut *different* demand misses (I024), and whether the split wants 14 or 16 GiB instead of 15 (I016).
- Part A, probe (mechanism): four arms with the E010 probe binary `e010/build/split/strata-split-2` sha256 `60e5482ad7e0dc8a34a35a325168783065d8db3b8393441859871745a21d2d26`, `FNX_PREFETCH_PROBE=1`, `FNX_PROBE_FILE` per arm, edit test only: stock+DYN 13, learned+DYN 13, stock+DYN 15, learned+DYN 15. Counters per layer-window: picked, guessed, both, demand misses, misses guessed, wasted copies (the 7-word probe record E010 parsed). Prediction if the mechanisms are independent: the combined misses ≈ 14.33 × (12.35/14.33) × (12.87/14.33) ≈ 11.1; if they overlap, the combined stays near the placement's 12.35.
- Part B, sweep: learned placement (E010-r02's profile) at `FNX_EXPERT_DYN_GIB` 15 (reference), 14 and 16; S1 `fresh,edit,long,medium`, control binary `a556323c…`, fresh load an arm. Two screening pairs of the three arms in opposite orders; a variant that beats the 15 GiB reference by at least 2 pp of mean edit gets three confirmation pairs against it. Any variant is also judged on fresh, long read, long write and medium 36k (3% guardrails, long write reported).
- Suites, primary metrics and correctness: Part A primary = demand misses and wasted copies a layer-window (mechanism; no timing claim from the instrumented binary); Part B primary = mean edit py+md vs the 15 GiB reference. Correctness: greedy and streamed text identical across arms; residency and peak RAM/VRAM from engine logs.
- Cache protocol: fresh load an arm; no global cache drops; the probe arms run the edit test only.
- Stop rule: Part B ends at the screening result if neither variant gains 2 pp; else after its three confirmation pairs. Budget: 4 probe loads + 6 screening loads + up to 6 confirmation loads (about 90 minutes).
- Archive path: `/home/trav/p100-research/artifacts/E010/r03/` on `p100-inference-server`; raw outside Git.

Part A, probe (edit test only, per layer-window over 31,020–31,161 windows an arm; probe binary, so these are counters, not timings):

| Arm | picked | guessed correct | demand misses | misses guessed | wasted copies |
| --- | ---: | ---: | ---: | ---: | ---: |
| stock, DYN 13 | 58.45 | 60.8% | 14.36 | 53.7% | 10.67 |
| placement, DYN 13 | 58.39 | 60.8% | 12.36 (−14.0%) | 53.4% | 9.78 (−8.3%) |
| stock, DYN 15 | 58.41 | 60.8% | 12.91 (−10.1%) | 53.6% | 10.14 (−5.0%) |
| placement, DYN 15 (combined) | 57.97 | 60.8% | **11.34 (−21.0%)** | 53.2% | **9.41 (−11.8%)** |

The probe arms reproduce E010's and E020's recorded counters (stock 14.36 vs 14.33 misses, 10.67 vs 10.65 wasted; placement 12.36 vs 12.35, 9.78 vs 9.77; DYN 15 12.91 vs 12.87, 10.14 vs 10.13), so the harness is comparable across records. Independence: the independent prediction is 14.36 × 0.861 × 0.899 = **11.11** misses and 9.29 wasted; the combination measured **11.34** (2.1% above) and **9.41** (1.3% above), against 12.36/9.78 for the better component alone. The placement and the slot budget therefore cut largely different misses — the mechanism behind E010-r02's 87% of the summed throughput gain. Picked counts and guess correctness are unchanged (57.97–58.45, 60.8% everywhere), so residency changed, not routing.

Part B, DYN sweep on the learned placement (control binary, full S1; two screening cycles with the arms in opposite orders):

| Arm | Mean edit (cycle 1 / 2) | vs DYN 15 | fresh | long read | long write | medium 36k | Residency (permanent / dynamic, RAM) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| DYN 15 (reference) | 105.68 / 106.40 | — | 65.37 / 65.41 | 1,024.5 / 1,023.2 | 58.1 / 58.1 | 1,006 / 1,003 | 2,452 (4.8 GiB) / 7,537 (15.0 GiB), 44.0 GiB |
| DYN 14 | 104.00 / 104.33 | **−1.77% median** | 64.89 / 64.90 | flat | 57.9 / 57.8 | 1,006 / 1,004 | 2,960 (5.8) / 7,029 (14.0), 43.0 GiB |
| DYN 16 | 107.80 / 107.25 | **+1.40% median** (+2.01, +0.80) | 65.53 / 65.44 | flat | 58.3 / 60.2 | 1,005 / 1,006 | 1,943 (3.8) / 8,046 (16.0), 45.0 GiB |

No variant reached the predeclared 2 pp screening bar (DYN 16's +2.01% in one cycle fell to +0.80% in the other), so the sweep stopped at screening and no confirmation pairs ran.

Decision: **passed.** Both questions are answered. (1) The mechanisms are independent: the combined arm cuts demand misses 21.0% and wasted copies 11.8%, matching the multiplicative prediction within 1–2%, with routing and guess accuracy unchanged. (2) DYN 15 remains the best split of those tested: 14 GiB is 1.77% worse on mean edit (and 0.7–0.8% worse on fresh), 16 GiB is 1.4% better but inside the screening bar and costs 1 GiB more RAM (45.0 GiB). The E010-r02 recommendation stands unchanged (learned placement + DYN 15). DYN 16 is a candidate for a five-pair test only if a further 1–2% is worth 1 GiB of RAM (I025).

Correctness: all 10 arms answered the greedy and streamed probe identically (`17 × 23 = **391**`); loads 140–141 s; 0 MiB a card after every arm. Limitations: two screening cycles only for the sweep (predeclared bar not met, so no five-pair claim for DYN 16); counters come from the instrumented binary (no timing claim from Part A); one placement trace. Follow-ups: I024 closed, I016 closed (DYN 15 confirmed on the combined profile), I025 added.

### E010-r04 — I034 engine changes on the E010-r02 profile, re-baselined

- Task/status/operator/window: E010-r04 / passed / omp agent, 2026-11-29 10:52–12:32 UTC, `p100-inference-server`, exclusive engine use, 11 fresh loads.
- Parent/control and candidate: parent = E010-r02's profile (S3-trained `expert-routes-e010.bin` sha `8ebee633…`, `FNX_EXPERT_DYN_GIB=15`) with the B001 binary `a556323c…`; candidate = the same profile with the I034 binary (`codex/p100-exp/i034-integration` at `380f77a`, sha `c0edbf9b…`), which carries I031's `sp_algo` ALGO2 and I033's owner-gate `wq`. Harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Why re-baseline: E010-r02's +10.85% mean edit and I034's +1.69% read belong to different profiles (learned placement + DYN 15 vs stock placement + DYN 13), so their sum is not a measurement. This stratum holds the profile fixed at E010-r02 and varies only the engine code, giving the engine delta on the profile that is recommended for edit-heavy sessions.
- Hypothesis: the engine changes are profile-independent (attention/gate rows and the hc GEMM algorithm are untouched by expert placement), so long read gains ~+1.7%, long write ~+1.2%, edit and fresh stay within noise (possibly a small edit gain from the same `wq`/hc work in prefill and decode), and residency/RAM/VRAM are unchanged.
- Change/hold fixed: only the binary (worktree and `exe`); profile env identical between arms (learned placement, DYN 15, `FNX_PROF=0` as E010-r02), same model, harness and cache protocol.
- Suites, primary metric, guardrails and correctness: S1 `fresh,edit,long,medium` on a fresh load an arm, as E010-r02; primary = mean of edit py+md tok/s; guardrails = fresh, long read and medium 36k within 3% of control, long write reported with its pair spread, residency/RAM/VRAM from the engine logs; correctness = greedy `17 × 23 = **391**` and streamed text identical across arms.
- Design and cache protocol: five alternating pairs control→candidate / candidate→control, one fresh load an arm, no cache drops, record each arm's weights-read line; each arm uses its own worktree's `run.sh` and `engine` directory.
- Budget: 10 loads (5 pairs), about 75 minutes; stop at a decision or the budget.

Five alternating pairs, both arms on the E010-r02 profile (control = B001 binary `a556323c…`, candidate = I034 `c0edbf9b…`):

| Pair | Order | Mean edit c/k | Δ | Long read c/k | Δ | Long write c/k | Fresh c/k | Medium 36k c/k |
| ---: | --- | --- | ---: | --- | ---: | --- | --- | --- |
| 1 | control→cand | 105.93/106.95 | +0.97% | 1008.9/1032.0 | +2.29% | 58.2/58.4 | 64.66/64.19 | 1008/1026 |
| 2 | cand→control | 106.4/106.7 | +0.28% | 1023.9/1036.9 | +1.27% | 58.8/58.6 | 63.45/64.33 | 1007/1025 |
| 3 | control→cand | 105.93/107.45 | +1.44% | 1022.9/1043.4 | +2.00% | 58.2/58.3 | 64.99/65.55 | 1007/1027 |
| 4 | cand→control | 105.88/106.78 | +0.85% | 1024.3/1037.4 | +1.28% | 57.9/58.7 | 65.17/65.26 | 1008/1026 |
| 5 | control→cand | 105.80/107.25 | +1.37% | 1024.0/1044.5 | +2.00% | 57.8/59.4 | 65.28/65.80 | 1007/1025 |

- Primary (mean edit): **+0.97%** [+0.28, +1.44], 5/5 positive (control median 105.93, candidate 107.25 tok/s).
- Long read: **+2.00%** [+1.27, +2.29] (1,023.9 → 1,037.4). Medium 36k: **+1.79%** [+1.79, +1.99]. Fresh: +0.80% [−0.73, +1.39].
- Long write: **+0.34%** [−0.34, +2.77] — flat on this profile; I034's +1.2–1.8% write gain does not reproduce with the learned placement.
- Residency identical in all arms: 2,452 experts (4.8 GiB) permanent, 7,537 (15.0 GiB) dynamic, 44.0 GiB RAM; all arms fully disk-read (48.2 GB, 0 cache); VRAM free 301/301 MiB after the pool; ~8.7 min an arm.
- Correctness: greedy `17 × 23 = **391**`, stream and 128-token text byte-identical in 5/5 pairs plus the smoke arm.
- Decision: **passed.** The engine changes stack onto the E010-r02 profile: +0.97% mean edit, +2.00% long read, +1.79% medium, fresh and long write flat, residency/RAM/VRAM unchanged. The profile's +10.85% edit versus the stock profile is untouched (both arms share the profile). Do not sum the two deltas into a B001 total: the four-arm cumulative run is I040. Limitations: one host/workload/placement trace, five pairs, ~1% primary, 27B untested.

### I040-r01 — four-arm cumulative run: placement profile × engine code

- Task/status/operator/window: I040 / passed / omp agent, 2026-11-29 21:03–23:07 UTC, `p100-inference-server`, exclusive engine use, 14 fresh loads.
- Design: the two axes are (a) the E010-r02 profile (learned `expert-routes-e010.bin` sha `8ebee633…` + `FNX_EXPERT_DYN_GIB=15` vs stock `expert-routes.bin` sha `8d691149…` + DYN 13) and (b) the engine code (B001 binary `a556323c…` vs I034 `c0edbf9b…`, `codex/p100-exp/i034-integration` at `380f77a`). Four arms: **A** stock+stock, **B** learned+stock, **C** stock+I034, **D** learned+I034. Harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Purpose: E010-r02 measured B vs A (+10.85% mean edit) and I034-r01/E010-r04 measured the engine delta at fixed profile, so neither can be quoted as the cumulative edit gain of D vs A. This record measures it directly and tests the interaction once.
- Suites, primary metric, guardrails and correctness: S1 `fresh,edit,long,medium` on a fresh load an arm; primary = mean of edit py+md tok/s, D vs A over five alternating pairs; guardrails = fresh, long read, medium 36k within 3%, long write reported, residency/RAM/VRAM from engine logs; correctness = greedy `17 × 23 = **391**`, streamed and 128-token text identical across arms.
- Screening: one four-arm cycle A→B→C→D (single sample each, descriptive only) to place the components in the same window and check the interaction (D vs A against B vs A and C vs A on edit and read).
- Confirmation: five alternating pairs A↔D (cumulative estimate). Stop rule: if any arm fails parity, or D's mean edit is below B's in screening, report the interaction and do not claim a cumulative promotion.
- Cache protocol: one fresh engine load an arm, no cache drops; record every arm's weights-read line; profile env identical to E010-r02 (`FNX_PROF=0`), differing only in the two axes above.
- Budget: 14 loads (4 screening + 10 confirmation), about 2 hours; stop at a decision or the budget.

Screening, one sample an arm (A→B→C→D):

| Arm | Mean edit (vs A) | Fresh | Long read | Long write | Medium 36k | Residency |
| --- | --- | --- | --- | --- | --- | --- |
| A stock + B001 | 95.35 | 65.57 | 1026.4 | 59.3 | 1011 | 3,474/6,503, 42.0 GiB |
| B learned + B001 | 106.00 (+11.17%) | 65.24 | 1026.3 | 58.0 | 1010 | 2,452/7,537, 44.0 GiB |
| C stock + I034 | 96.25 (+0.94%) | 66.23 | 1045.6 | 61.4 | 1027 | 3,474/6,503, 42.0 GiB |
| D learned + I034 | 107.25 (+12.48%) | 65.04 | 1039.1 | 58.5 | 1028 | 2,452/7,537, 44.0 GiB |

Edit decomposition: profile +11.17%, engine +0.94%, stacked +12.48% (103% of the sum; single samples). D > B, so the stop rule did not fire.

Confirmation, five alternating A↔D pairs:

| Pair | Order | A mean edit | D mean edit | Δ | A read | D read | Δ |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | A→D | 95.58 | 107.25 | +12.22% | 1026.0 | 1040.0 | +1.36% |
| 2 | D→A | 95.53 | 107.12 | +12.14% | 1026.5 | 1046.8 | +1.98% |
| 3 | A→D | 95.35 | 106.85 | +12.06% | 1026.3 | 1046.9 | +2.01% |
| 4 | D→A | 95.33 | 106.70 | +11.93% | 1025.7 | 1046.0 | +1.98% |
| 5 | A→D | 95.30 | 106.78 | +12.04% | 1025.6 | 1037.7 | +1.18% |

- **Cumulative mean edit: +12.06%** [+11.93, +12.22], 5/5 positive (A 95.35 → D 106.85 tok/s).
- Long read **+1.98%** [+1.18, +2.01]; medium 36k **+1.78%** [+1.58, +1.88]; fresh −0.24% [−2.81, +0.27] (within 3%, worst pair at the edge); long write **−2.00%** [−2.66, +2.74] (the placement's inherited cost).
- Additivity: confirmed components 10.85% + 0.97% = 11.82%; cumulative 12.06% = 102% of the sum (screening 103%). Additive within the S1 spread, no interference.
- Correctness: greedy `391`, stream and 128-token text byte-identical across all four screening arms and 5/5 pairs.
- Decision: **passed.** The stack (learned placement + DYN 15 + I034 binary) is the recommended edit-heavy configuration: +12.06% mean edit, +1.98% read, +1.78% medium versus B001, fresh within guardrail, write −2.00%. Limitations: one host/workload/placement trace, five pairs, single-sample screening, long-write cost inherited, 27B untested.

### I023-r01 — prompt expert-pass job shape and chunk-size sensitivity

- Task/status/operator/window: I023 / passed (profile) / omp agent, 2026-11-29 00:17–01:50 UTC, `p100-inference-server`, exclusive engine use, ~19 loads.
- Specs/control/candidate/parent: specs `codex/p100-research-specs`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c…`); candidate `codex/p100-exp/i023-prompt-utilization` at `8b96325` (adds `FNX_PF_JOBSTATS`: per card, chunk and layer job rows, expert bytes, gu/down kernel time and stage copy/wait; no arithmetic or layout change; binary `8a643d1e…`); harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Stratum: B001-r01's IQ3_S 256K profile unchanged (`FNX_PF_ROWS` 4096, `FNX_PF_JOBV=7`, `FNX_PF_STAGE_ROWS=256`, `FNX_PF_STAGE_ALL=1`, `FNX_EXPERT_DYN_GIB=13`, stock placement); 2×P100-PCIE-16GB, Gen3 x16; one fresh load an arm.
- Hypothesis: E030-r02's 22–25 GB/s prompt reader was measured at 2/48/96 rows with 10 experts; the engine's real chunk may be much larger, so rows per expert and expert-matrix amortization, not the reader alone, determine the prompt pass. `FNX_PF_JOBSTATS` would show the actual `cnt`, `njobs` and rows a job; `FNX_PF_ROWS` 96/512/1024/2048/4096 on the control binary would show whether a larger chunk raises long-read tok/s; `FNX_PF_STAGE_ROWS=0` would separate staged copies from in-place host reads.
- Suites, primary metric, guardrails and correctness: S1 `long` only (120,000-character corpus, 38,862 prompt tokens, 200 output tokens) per arm; primary = `long.read_tok_s` and the measured job shape (`distinct`, `jobs`, rows/job, expert bytes/token, gu+down ms/token); guardrail = `write_tok_s`. Correctness: greedy `17 × 23 = **391**` and streamed answer identical on every arm that loaded; no arithmetic change.
- Cache protocol: one fresh engine load an arm; no global cache drops; the long read was the only timed request, followed by the correctness probe.
- Budget: three stats arms (4096/96/512), five control chunk arms (96/512/1024/2048/4096), two DYN controls (16/20), one staging-off arm, and the 6144/8192 boundary attempts. `FNX_PF_JOBSTATS` cost **−27.6% long-read throughput** (744.8 vs 1,028.2 tok/s at 4096; 122.8 vs 169.5 at 96), so only the control-binary timings below are performance evidence.

Job shape from `FNX_PF_JOBSTATS` (valid rows only: `picks = rows × 10`; 410 96-token chunks, 75 512-token chunks and 8 full 4096-token chunks; boundary segments and the first chunk of a pass, whose `p.cnt` copy is stale, are excluded):

| `FNX_PF_ROWS` | Valid records | Distinct experts | Jobs/chunk | Rows/job | Jobs ≤2/4/8/16/32 % | Expert MB/token (all layers) | gu+down ms/token |
| --- | ---: | ---: | ---: | ---: | --- | ---: | ---: |
| 96 | 38,542 | 202.7 | 202.7 | 4.7 | 48/69/86/96/99 | 105.3 | 1.963 |
| 512 | 7,056 | 341.3 | 347.5 | 14.7 | 23/36/53/72/88 | 33.9 | 0.784 |
| 4096 | 752 | 454.6 | 724.7 | 56.5 | 6/10/16/24/36 | 8.8 | 0.337 |

The production chunk is **4096 tokens, 56.5 rows a job**, not 96 tokens and ~2 rows. A 96-token chunk reads 12.0× more expert bytes a token (105.3 vs 8.8 MB) and is 6.07× slower end to end; 512 tokens reads 3.8× more and is 1.97× slower.

Control-binary long read, one fresh load an arm (no `FNX_PF_JOBSTATS`; `FNX_PROF=1` only):

| Arm | `FNX_PF_ROWS` | Long read tok/s | vs 4096 | Long write tok/s |
| --- | ---: | ---: | ---: | ---: |
| timing-96 | 96 | 169.5 | −83.5% (6.07× slower) | 52.6 |
| timing-512 | 512 | 520.9 | −49.3% (1.97× slower) | 58.7 |
| timing-1024 | 1024 | 750.6 | −27.0% | 61.0 |
| timing-2048 | 2048 | 901.5 | −12.3% | 53.8 |
| timing-4096 (control) | 4096 | **1,028.2** | — | 57.2 |
| timing-4096-dyn16 | 4096, DYN 16 | 1,026.5 | −0.17% | 57.3 |
| timing-4096-dyn20 | 4096, DYN 20 | 1,026.8 | −0.14% | 57.5 |
| timing-stage0 | 4096, staging off | 1,028.1 | −0.01% | 56.7 |
| timing-6144-stage512 | 6144, stage 512 MiB, TAIL 6000, DYN 20 | 1,011.2 | −1.65% | 56.2 |
| timing-6144-nostage | 6144, no staging | 252.6 | −75.4% | 57.6 |
| 8192 attempts | 8192 | — | blocked | — |

The 4096 control reproduces B001-r01's 1,021.3 tok/s within 0.7%. The 8192 arms failed at load with `cudaMalloc of 1155 MiB ... out of memory (501 MiB free)` at DYN 13, 16 and 20; TAIL 6000 and no-stage 8192 failed too (`cudaMalloc of 320 MiB ... 181 MiB free`, prompt path already 3,433 MiB). A 6144 chunk fits only with a smaller stage (512 MiB), TAIL 6000 and DYN 20, and is 1.65% slower than 4096; without staging it collapses to 252.6 tok/s.

Staging at 4096 copied 11.84 ms a layer with a **0.001 ms** compute-stream wait; disabling it changed throughput by −0.01%. At 6144 the same copy work is no longer free: stage-off is 252.6 vs 1,011.2 tok/s. Staging is therefore fully hidden at the production chunk and essential near the buffer limit; PCIe/host reads are not the 4096 bottleneck.

Correctness/quality: every arm that loaded answered the greedy `17 × 23 = **391**` and the streamed probe (TTFT 0.08–0.084 s) identically; no code path changed arithmetic. CTest is not applicable to the control arms; the instrumented binary is diagnostic only.

Decision: **passed (profile).** The production 4096 chunk already amortizes expert reads: 56.5 rows/job, 454.6 distinct experts, 8.8 MB expert bytes/token across 47 layers. The I023 premise of a 96-token chunk with ~2 rows/job does not hold in production; smaller chunks are 1.14×–6.07× slower, and 6144 with enough memory is 1.65% slower. 8192 is blocked by the 16 GiB card's prompt-buffer footprint at this profile. The expert kernels are **34.7%** of the 4096 long read (0.337 of 0.973 ms/token); the other ~65% is non-expert prompt work. Even a perfect expert kernel can therefore cut this workload by only ~1.5×, and layout/staging changes cannot move it (I019, this record). The next lever is the non-expert prompt path and per-chunk fixed cost, not expert placement or layout.

Limitations: one run a chunk arm (screening, not a paired promotion); one host, model, prompt and cache state; `FNX_PF_JOBSTATS` adds 27.6% overhead and its `p.cnt` snapshot is stale on the first chunk of a pass, so boundary rows were excluded; 8192 was not measured, only its load failure; the 6144 staged arm changes DYN/TAIL/STAGE together, so it is a combined profile. Follow-ups: I026 (non-expert prompt phases), I027 (8192/lower-footprint prompt buffers), I021 (expert kernel bounded to ~35% of this workload).

### I026-r01 — non-expert prompt phases and chunk/overlap attribution

- Task/status/operator/window: I026 / passed (profile) / omp agent, 2026-11-29 01:56–02:30 UTC, `p100-inference-server`, exclusive engine use, 6 loads.
- Specs/control/candidate/parent: specs `codex/p100-research-specs`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c…`); no code change; harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Starting evidence (I023-r01's `FNX_PROF` pass lines): the 4096 long read is 0.976 ms/row, with expert `gu`+`down` 35.5%. The non-expert phases are hc 12.9%, qkvz 11.2%, att 9.0%, gdn 7.4%, qkv 6.5%, shared 4.5%, out 4.1%, router 3.5%. The 96/512/1024/2048 arms were confounded by `FNX_PF_SP` (`SP_MIN` default 3584 rows, so only 4096/6144 took the split hc/ring path).
- Hypothesis: most of the small-chunk loss is per-chunk non-expert work, and 2048/1024 also lose `FNX_PF_SP`; enabling SP there should recover part of the loss. Disabling SP at 4096 shows its contribution; `FNX_PF_PASS` 2/8 shows pass grouping.
- Arms: control 4096; `FNX_PF_ROWS=2048 FNX_PF_SP_MIN=2048`; `FNX_PF_ROWS=1024 FNX_PF_SP_MIN=1024`; `FNX_PF_SP=0` at 4096; `FNX_PF_PASS=2` at 4096; `FNX_PF_PASS=8` at 4096 (blocked at load). One fresh load an arm, long read first.
- Suites, primary metric, guardrails and correctness: S1 `long` only (38,862 prompt tokens, 200 output tokens); primary = `long.read_tok_s` and `FNX_PROF` prompt phase ms/row, excluding the 1,100-row load warm-up; guardrail = `write_tok_s`; correctness = greedy `17 × 23 = **391**` and streamed answer identical on every arm. No arithmetic change; SP/SP_MIN should preserve bits.
- Cache protocol: one fresh engine load an arm; no cache drops; long read the only timed request.
- Budget: 6 loads, about 25 minutes. PASS=8 stopped at load.

Phase profile of the long read (passes 2+; the 1,100-row warm-up is excluded; 38,857 rows, `FNX_PROF=1`):

| Arm | Long read tok/s | ms/row | Expert % | hc | qkvz | att | gdn | qkv | shared | out | router | sum |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| control 4096 | **1,028.1** | 0.956 | 36.2 | 0.123 | 0.109 | 0.089 | 0.072 | 0.062 | 0.034 | 0.040 | 0.033 | 0.006 |
| `FNX_PF_SP=0` | 991.1 | 0.992 | 35.0 | **0.161** | 0.109 | 0.089 | 0.072 | 0.062 | 0.033 | 0.040 | 0.030 | 0.007 |
| 2048 + `SP_MIN=2048` | 936.3 | 1.053 | 39.2 | 0.127 | 0.108 | 0.088 | 0.072 | 0.065 | 0.036 | 0.051 | 0.039 | 0.007 |
| 1024 + `SP_MIN=1024` | 765.8 | 1.289 | 42.8 | 0.183 | 0.115 | 0.088 | 0.074 | 0.075 | 0.053 | 0.045 | 0.047 | 0.008 |
| `FNX_PF_PASS=2` | 1,018.0 | 0.967 | 35.8 | 0.131 | 0.110 | 0.088 | 0.072 | 0.062 | 0.034 | 0.040 | 0.032 | 0.012 |
| `FNX_PF_PASS=8` | — | — | — | — | — | — | — | — | — | — | — | — |

At 4096, non-expert is **0.610 ms/row (63.8%)**, expert 0.346 ms/row. The largest non-expert blocks are hc (0.123, 12.9%), qkvz (0.109, 11.4%), att (0.089, 9.3%), gdn (0.072, 7.5%) and qkv (0.062, 6.5%). The remaining 0.155 ms is shared/out/router/sel/sum/wo/draft/idx/ab.

SP is a real but bounded 4096 win: off costs **3.6%** and puts 0.038 ms/row into hc (0.161 vs 0.123). Enabling SP at 2048 lifts 901.5 → 936.3 tok/s (**+3.9%**) and at 1024 750.6 → 765.8 (**+2.0%**), but 4096 still leads by 8.9% and 25.5%. With SP on, the 2048 non-expert cost is nearly amortized (0.640 vs 0.610 ms/row); its remaining penalty is expert work (0.413 vs 0.346 ms/row). At 1024 both non-expert (0.737) and expert (0.552) are higher.

`FNX_PF_PASS=2` (two chunks a pass, SP still on) is 1.0% slower and adds 0.006 ms/row to sum and 0.008 to hc; the default four chunks a pass is better. `FNX_PF_PASS=8` stopped at load: `cudaMalloc of 160 MiB ... out of memory (61 MiB free; the prompt path holds 2038 MiB there already)`.

Decision: **passed (profile).** The non-expert prompt path is 63.8% of the 4096 long read and is dominated by per-row dense/attention/hc work, not by chunk or pass grouping. SP is worth 3.6% at 4096 and should stay on; four chunks a pass is marginally best. Smaller chunks remain slower mainly because they read more expert bytes per token, not because non-expert work is per-chunk. The next lever is phase-specific: hc (12.9%) and the qkvz/att/gdn/qkv dense path (34.7% together). A 20% cut in those top five phases would save ~9.5% of the long read; a 10% cut ~4.8%. See I028 (hc) and I029 (dense/attention/GDN).

Limitations: one run an arm; phase times come from `FNX_PROF=1` (prefill overhead ~0.1%, P010) and exclude the load warm-up; PASS=8 is blocked by memory, not measured; one host, model and prompt. Follow-ups: I028, I029; I023 closed the chunk/expert shape; 8192 remains I027.

### I028-r01 — prompt hc sub-phase attribution

- Task/status/operator/window: I028 / passed (profile) / omp agent, 2026-11-29 02:44–03:10 UTC, `p100-inference-server`, exclusive engine use, 5 loads.
- Specs/control/candidate/parent: specs `codex/p100-research-specs`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c…`); candidate `codex/p100-exp/i028-hc-profile` at `083fa1b` adds `FNX_PF_HCSTATS` only (per-call prep, down/up dequant, down/up GEMM, lo, mix; binary `3d84b2d5…`); harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Starting evidence (I026-r01): hc is 0.123 ms/row at 4096, 12.9% of the long read and 20.2% of non-expert; with `FNX_PF_SP=0` it is 0.161, and SP's 3.6% end-to-end gain is almost all hc. The prompt hc is `pf_hc_read` (prep + cuBLAS down/up + lo + mix), not the decode `k_hc` grid-barrier kernel; `FNX_HC1`/`FNX_HC_GRID` do not apply here.
- Hypothesis: the two GEMMs (down `LR×D×C`, up `D×LR×C`) or the prep/mix kernels dominate hc; if so, `FNX_PF_PREP`/`FNX_PF_CONV` cannot deliver a large cut and the next work is GEMM shape/algo or fusion.
- Arms: instrumented stats arm at 4096 (`FNX_PF_HCSTATS`, `FNX_PROF=1`); control 4096; `FNX_PF_PREP=0`; `FNX_PF_CONV=0`; `FNX_PF_CONV=2`. One fresh load an arm, long read first.
- Suites, primary metric, guardrails and correctness: S1 `long` only (38,862 prompt tokens, 200 output tokens); primary = hc sub-phase ms/row and long-read tok/s; guardrail = write tok/s. Correctness: greedy `17 × 23 = **391**` and streamed answer identical; PREP/CONV preserve values.
- Cache protocol: one fresh engine load an arm; no cache drops; long read the only timed request.
- Budget: 5 loads, about 25 minutes.

`FNX_PF_HCSTATS`, stats arm at 4096 (2,134 hc calls; both cards; event sync inflates hc by 7.1%, long read 951.3 vs 1,027.3 tok/s):

| Sub-step | Sum ms | Share of hc | ms/call |
| --- | ---: | ---: | ---: |
| prep | 1,367.7 | 16.7% | 0.64 |
| down dequant | 84.6 | 1.0% | 0.04 |
| **down GEMM** | **3,549.1** | **43.4%** | **1.66** |
| lo | 32.2 | 0.4% | 0.02 |
| up dequant | 84.8 | 1.0% | 0.04 |
| **up GEMM** | **2,171.7** | **26.6%** | **1.02** |
| mix | 882.4 | 10.8% | 0.41 |
| total | 8,172.3 | 100% | 3.83 |

Calls by rows per call: C=2048 1,504 (SP splits the 4096 chunk in half a card), C=4096 242, C=1993 194, C=1100 194. Card 0 4,150 ms, card 1 4,022 ms. The two GEMMs are **70.0% of hc**; dequant+lo are only 2.4%. The down GEMM is 1.63× the up GEMM despite equal FLOPs, so its shape/algorithm is the main hc target.

Control-binary switches (long read; hc from `FNX_PROF`):

| Arm | Long read tok/s | vs control | ms/row | hc ms/row | hc share |
| --- | ---: | ---: | ---: | ---: | ---: |
| control | **1,027.3** | — | 0.957 | 0.123 | 12.9% |
| `FNX_PF_PREP=0` | 1,025.2 | −0.2% | 0.958 | 0.125 | 13.1% |
| `FNX_PF_CONV=0` | 1,014.2 | −1.3% | 0.969 | 0.132 | 13.7% |
| `FNX_PF_CONV=2` | 1,023.9 | −0.3% | 0.960 | 0.123 | 12.8% |

Defaults (`PREP=1`, `CONV=3`) are best; no switch win. `CONV=0` adds 0.009 ms/row to hc (the f16 up product and mix path), `PREP=0` adds 0.002, `CONV=2` leaves hc unchanged and loses 0.3% elsewhere.

Decision: **passed (profile).** The prompt hc phase is dominated by the down GEMM (43.4%) and up GEMM (26.6%); prep (16.7%) and mix (10.8%) are the next tier, and dequant/lo are negligible. `FNX_PF_PREP`/`FNX_PF_CONV` cannot deliver a meaningful cut: the best switch arm is the control. A 20% hc cut is 2.6% of the long read, but reaching it means attacking the GEMMs: the down GEMM is 1.63× the equal-FLOP up GEMM, so its M=320/K=10240 shape, `sp_algo` choice or a fused/dequantized variant is the first target. A 20% cut of both GEMMs is ~1.8% overall; with prep/mix fusion up to ~2.6%. See I030.

Limitations: one stats run and one run a switch arm; hcstats syncs every call and costs 7.1% hc / 7.4% long read, so only shares/scale are used; the stats arm includes boundary segments (C=1100/1993); one host, model and prompt. Follow-ups: I030 (hc GEMM), I029 (dense/attention/GDN).

### I030-r01 — hc down/up GEMM shape and algorithm profile

- Task/status/operator/window: I030 / passed (profile) / omp agent, 2026-11-29 03:42–03:45 UTC, `p100-inference-server`, exclusive engine use, two microbench runs.
- Specs/control/candidate/parent: specs `codex/p100-research-specs`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b`; candidate `codex/p100-exp/i030-hc-gemm` at `2202a45` (standalone `i030_hc_gemm.cu` + `i030_hc_gemm_cross.cu`); Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Starting evidence (I028-r01): hc is 12.9% of the 4096 long read; down GEMM 43.4% of hc (5.6% overall), up GEMM 26.6% (3.4%). From hcstats: down 8.29 TFLOPS at C=2048 and 10.62 at C=4096; up 14.38 and 13.57; down/up 1.73 at C=2048. Down uses `sp_algo`'s `CUBLAS_GEMM_ALGO1`; up uses `CUBLAS_GEMM_DEFAULT_TENSOR_OP`. P100 FP16 peak ~18.7 TFLOPS.
- Hypothesis: the down GEMM's M=320/K=10240 shape and/or ALGO1 is the 1.63× penalty; a better tensor-op algorithm or a packed OP_N layout may close it. The up GEMM is closer to peak.
- Microbench: exact engine shapes and parameters, f16 A/B/C, `CUBLAS_COMPUTE_16F`, `CUBLAS_TENSOR_OP_MATH`, C=2048/4096:
  - down: m=320, n=C, k=10240, A `[LR][D]` OP_T, B `[C][D]`, C `[LR][C]`, lda=D, ldb=D, ldc=LR.
  - up: m=10240, n=C, k=320, A `[D][LR]` OP_T, B `[C][LR]`, C `[D][C]`, lda=LR, ldb=LR, ldc=D.
  - packed variants: A transposed to the OP_N layout (down lda=320, up lda=10240); packing cost excluded.
  - algorithms: `CUBLAS_GEMM_DEFAULT`, ALGO0..23, `DEFAULT_TENSOR_OP`, ALGO0..15_TENSOR_OP; 20 timed iterations after warm-up.
  - cross-C parity: the engine's split hc reads C=2048 half a chunk and must match the C=4096 whole chunk's `DEFAULT_TENSOR_OP` bitwise; the second microbench compares both halves against that whole output for every algorithm.
- Metrics and correctness: primary = GEMM ms and TFLOPs; cross-C bitwise parity; same-C parity for layout comparisons. No engine arithmetic change in this record.

Same-C sweep (fastest successful; `bitwise` is against the same-C `DEFAULT_TENSOR_OP`):

| Shape | C | Current | ms | TFLOPS | Fastest same-C | ms | TFLOPS | Bitwise |
| --- | ---: | --- | ---: | ---: | --- | ---: | ---: | ---: |
| down | 2048 | `algo1` | 1.5528 | 8.64 | `algo10_tensor` | 1.1176 | 12.01 | 0 |
| down | 4096 | `default_tensor` (whole path) | 2.4410 | 11.00 | `algo5` | 2.2128 | 12.13 | 0 |
| up | 2048 | `default_tensor` | 1.0040 | 13.37 | `default(-1)` | 0.9176 | 14.63 | 1 |
| up | 4096 | `default_tensor` | 1.8062 | 14.86 | `default(-1)` | 1.7296 | 15.52 | 1 |

The same-C faster down algorithms do **not** match the engine's whole-chunk target: their cross-C max difference is 16.47 (synthetic random), so they are not bitwise-safe.

Cross-C parity (C=2048 half vs C=4096 whole `DEFAULT_TENSOR_OP`):

| Shape | Algorithm | ms (half) | TFLOPS | Cross-bitwise | Max abs |
| --- | --- | ---: | ---: | ---: | ---: |
| down | **`algo2`** | **1.4362** | **9.35** | **1** | 0 |
| down | `algo1` (current) | 1.7086 | 7.86 | 1 | 0 |
| down | `algo3` | 2.3350 | 5.75 | 1 | 0 |
| up | `algo3` | 0.9016 | 14.89 | 1 | 0 |
| up | `default(-1)` | 0.9187 | 14.61 | 1 | 0 |
| up | `default_tensor` (current) | 0.9192 | 14.60 | 1 | 0 |

Down **ALGO2 is 16.0% faster than ALGO1** (1.4362 vs 1.7086 ms) with cross-C bitwise equality; the per-C sweep agrees (1.3118 vs 1.5528, 15.5%). That is the concrete bitwise-safe candidate: down GEMM is 5.6% of the long read, so ALGO2 is worth ~**0.9%** overall. Up has no meaningful bitwise-safe win: the fastest cross-C algorithm (`algo3`) is 1.9% faster, within the run's variation; current `default_tensor` is effectively optimal.

Packed OP_N layout (same-C, packing excluded): down best 12.46 TFLOPS vs 12.01 OP_T (+3.6%); up 15.46 vs 14.63 (+5.4%). This is a further candidate, but it needs load-time packing and cross-C parity, so it is not yet a drop-in.

Decision: **passed (profile).** The down GEMM's penalty is the algorithm, not the shape alone: ALGO2 is bitwise-safe and 16% faster at the engine's split shape; the faster tensor algorithms are numerically different and cannot be adopted without a declared numerical arm. The up GEMM is near its bitwise-safe optimum. The next engine test is I031: change `sp_algo(true, C≥3073)` from ALGO1 to ALGO2, run greedy/stream parity and a paired long read; expected ~0.9%, below the 5% threshold alone, so combine with I029 or the packed layout for a larger gain.

Limitations: two microbench runs on synthetic random f16 data, not the model's hc weights; cross-C bitwise equality on this fill is strong but engine-level parity is still required; timings are microbench-only, no engine load; OP_N packing cost and parity untested. Follow-up: I031 (down ALGO2 engine test), I029 (dense path), packed layout.

### I031-r01 — split hc down GEMM `ALGO1`→`ALGO2`

- Task/status/operator/window: I031 / passed / omp agent, 2026-11-29 04:06–04:59 UTC, `p100-inference-server`, exclusive engine use, 10 loads.
- Specs/control/candidate/parent: specs `codex/p100-research-specs`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c…`); candidate `codex/p100-exp/i031-hc-down-algo2` at `4496d72` (binary `8c4ad866…`), one line in `sp_algo`: `if (down && C >= 3073) return CUBLAS_GEMM_ALGO2;` instead of `ALGO1`; harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Starting evidence (I030-r01): down hc GEMM is 5.6% of the 4096 long read; `ALGO2` is cross-C bitwise equal to the whole-chunk target and 16.0% faster on the C=2048 half (per-C 15.5%). Up is unchanged and near its bitwise-safe optimum.
- Hypothesis: the split hc down calls use ALGO2; the long read gains a fraction of a percent, with identical greedy/streamed output and no write regression.
- Suites, primary metric, guardrails and correctness: S0 build, load/health, greedy `17 × 23 = **391**`, streamed answer; S1 `long` only (38,862 prompt tokens, 200 output tokens) on five alternating pairs; primary = `long.read_tok_s`; guardrails = `long.write_tok_s` and identical deterministic 128-token text. No arithmetic change; cross-C parity measured in I030.
- Cache protocol: one fresh engine load an arm; no global cache drops; long read the only timed request.
- Budget: 10 loads (5 pairs), 53 minutes.

Five alternating pairs (AB/BA):

| Pair | Order | Control read | Candidate read | Paired change | Control hc ms/row | Candidate hc ms/row |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 1 | control→candidate | 1028.2 | 1030.3 | +0.20% | 0.1225 | 0.1203 |
| 2 | candidate→control | 1027.5 | 1031.0 | +0.34% | 0.1227 | 0.1199 |
| 3 | control→candidate | 1026.9 | 1030.8 | +0.38% | 0.1231 | 0.1198 |
| 4 | candidate→control | 1027.5 | 1030.1 | +0.25% | 0.1228 | 0.1199 |
| 5 | control→candidate | 1026.8 | 1030.4 | +0.35% | 0.1229 | 0.1200 |

Median paired change **+0.34%** [ +0.20, +0.38 ] over 5/5 valid pairs. Control median read 1027.5 tok/s, candidate 1030.4. Write median 56.8 vs 56.8 (control 56.3–57.4, candidate 56.4–57.3). The `FNX_PROF` hc phase drops from 0.1228 to 0.1200 ms/row (median −2.3%), consistent with the down GEMM saving.

Correctness: all five pairs parity ok — greedy `17 × 23 = **391**`, streamed answer and the fixed 128-token coding text identical between arms. No arithmetic change. No CTest: no test asserts the hc GEMM algorithm; the cross-C microbench and engine text parity are the correctness gate.

Decision: **passed the parity gate; not promoted as a standalone performance change.** The engine gain is +0.34% median, below the plan's 5% threshold. It is a safe, bitwise-identical component for an integration experiment with I029 (dense/attention/GDN) or the packed OP_N layout; it should not be adopted alone on this evidence.

Limitations: one host, one prompt/workload, long read only; five pairs with fresh loads, no cache drops; write changes are within the pair spread; microbench predicts 16% down GEMM but the engine sees +0.34% overall (hc is 12.9% of the long read and down GEMM is 43.4% of hc). Follow-up: I029; combine with hand-scheduled dense/attention work or packed layout for a larger gain.

### I029-r01 — dense/attention/GDN path profile and switch screen

- Task/status/operator/window: I029 / passed (profile) / omp agent, 2026-11-29 05:17–05:59 UTC, `p100-inference-server`, exclusive engine use.
- Specs/control/candidate/parent: specs `codex/p100-research-specs`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c…`); no code change; harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Starting evidence (I026-r01): the dense/attention/GDN phases total ~39% of the long read: qkvz 0.109 (11.4%), att 0.089 (9.3%), gdn 0.072 (7.5%), qkv 0.062 (6.5%), out 0.040 (4.2%).
- Hypothesis: existing switches can move these phases; `ATTN_DEC`/`GDN_CHUNK` may be faster but change rounding, while `ATT_PIECES`/`ATTN_DMA` should be bit-identical. Dense qkvz+qkv+out remains the largest block and needs a dequant-vs-GEMM split.
- Arms: control; `FNX_PF_ATTN_DEC=1`; `FNX_PF_GDN_CHUNK=1`; `FNX_PF_ATT_PIECES=1`; `FNX_PF_ATT_PIECES=8`; `FNX_PFX_ATTN_DMA=0`. One fresh load an arm, long read first, then greedy/stream/128-token parity.
- Cache protocol: the first load was cold (48.2 GB from disk, 0 cache, 984.9 tok/s). The model files were then read into the page cache; `control-warm` was still partial (8.6 GB disk/39.7 cache, 981.1), `control-warm2` ran after the PLE pages were warm (1017.6). Phase lines were stable at 0.956 ms/row across controls; **phase ms/row is the primary comparison**, total read is cache-sensitive. Cold control excluded.

Phase profile (control-warm2; long read, warm-up excluded):

| Phase | ms/row | Share |
| --- | ---: | ---: |
| qkvz | 0.108 | 11.3% |
| att | 0.089 | 9.3% |
| gdn | 0.072 | 7.5% |
| qkv | 0.062 | 6.5% |
| out | 0.040 | 4.2% |
| wo | 0.012 | 1.3% |
| ab | 0.002 | 0.2% |
| **total dense/attention/GDN** | **0.385** | **40.3%** |

Switch screen:

| Arm | Switch | Text parity | Phase ms/row | Long read |
| --- | --- | --- | ---: | ---: |
| control-warm2 | none | baseline | 0.956 | 1017.6 |
| `FNX_PF_ATTN_DEC=1` | prompt attention via decode kernels | identical | **1.434** (+50%) | 688.8 |
| `FNX_PF_GDN_CHUNK=1` | GDN in sub-chunks | blocked | — | — |
| `FNX_PF_ATT_PIECES=1` | one attention exchange piece | identical | 0.974 (+1.9%) | 1008.4 |
| `FNX_PF_ATT_PIECES=8` | eight pieces | identical | 0.955 (neutral) | 1027.5 |
| `FNX_PFX_ATTN_DMA=0` | attention exchange without DMA | identical | 0.973 (+1.8%) | 1008.8 |

`ATTN_DEC=1` moves `att` to 0 but adds a larger decode-attention/selection cost; it is slower, so rejected despite identical text. `GDN_CHUNK=1` stops in the warm-up prompt path with `gdn_prompt: shared memory: invalid argument`; blocked on this build/profile. `ATT_PIECES=1` and `ATTN_DMA=0` add ~0.012–0.015 ms/row to `wo`; `ATT_PIECES=8` is neutral. Defaults stay.

Decision: **passed (profile).** No existing switch improves the dense/attention/GDN path: `ATTN_DEC=1` is far slower, `GDN_CHUNK=1` is blocked, and the bit-identical exchange arms are neutral or slower. Dense qkvz+qkv+out = 0.210 ms/row (**22.0%** of the long read) is the largest remaining block. The next work is a dequant-vs-GEMM split for `pf_dense_xh` (qkvz/qkv/out), then persistent f16 weights or algorithm/layout changes (I032); attention/GDN kernel work is second.

Limitations: one run an arm; total read varies with page cache (cold 984.9, partial 981.1, warm-PLE 1017.6) while phase times are stable; `GDN_CHUNK=1` was not measured; `ATTN_DEC=1` text parity is identical in this probe but the switch is marked rounding upstream and was rejected on speed anyway. Follow-up: I032 (dense dequant/GEMM).

### I032-r01 — dense `pf_dense_xh` dequant/GEMM split and candidate

- Task/status/operator/window: I032 / passed (profiled; no candidate promoted) / omp agent, 2026-11-29 06:34–06:58 UTC, `p100-inference-server`, exclusive engine use, cards idle before and after.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `f845b94`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c…`); candidate `codex/p100-exp/i032-dense-gemm` at `265ff5d` (`FNX_PF_DENSESTATS`; binary `9877146d…`) and `59c1e10` (exact-shape cuBLAS microbench); harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Starting evidence (I029-r01): dense qkvz 0.108 + qkv 0.062 + out 0.040 = **0.210 ms/row (22.0%)** of the 4096 long read. `pf_dense_xh` dequantizes the split-Q8 weight slice to f16 and runs a cuBLAS f16 product per slice; `pf_dense` adds the f32→f16 conversion.
- Hypothesis: the Q8 weight dequant is a material share, so a persistent f16 weight copy or a dequant/GEMM pipeline cut could remove ~10–20% of the dense phases (~2.2–4.4% overall) with identical arithmetic. Result: **rejected — the dequant is 1.8% of the dense block.**
- Arms: one fresh load of the instrumented binary plus one long read (`stats-01`, `FNX_PROF=1` + `FNX_PF_DENSESTATS`), then the 42-algorithm exact-shape cuBLAS sweep on card 0. No engine arithmetic change, so no paired engine arm was run.

Layer counts from the C=4096 call counts (qkvz 648 = 36 GDN layers × 9 chunks × 2 cards; wq 216 = 12 attention layers × 9 × 2). A call's median total over 4096 rows times its layer count is the phase ms/row.

| tag | median call ms | conv ms/row | dequant ms/row | GEMM ms/row | total ms/row | dequant+conv |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| qkvz (36 layers) | 12.046 | 0.00000 | 0.00182 | 0.10405 | 0.10587 | 1.7% |
| out (36) | 4.370 | 0.00134 | 0.00069 | 0.03638 | 0.03841 | 5.3% |
| wq (12) | 18.168 | 0.00040 | 0.00091 | 0.05187 | 0.05323 | 2.5% |
| wk, wv (12 each) | 0.806 / 0.803 | 0.00000 | 0.00012 | 0.00459 | 0.00471 | 2.6% |
| wo_att (12) | 4.374 | 0.00044 | 0.00023 | 0.01214 | 0.01282 | 5.3% |
| **dense block** | | **0.00218** | **0.00378** | **0.20903** | **0.21504** | **2.8%** |

The split reconstructs to 0.2150 ms/row against the control `FNX_PROF` 0.222 ms/row — independent mechanisms, within 3%. **GEMM is 97.2%; the dequant is 1.8% and the input conversion 1.0%**, at 14.6–15.8 TFLOPS (78–85% of the P100 PCIe fp16 tensor peak). Removing all dequant and conversion is worth at most 0.00596 ms/row = 0.62% of a 0.956 ms/row long read; a persistent f16 copy would need ~2.9 GiB per card.

Best same-C-bitwise cuBLAS algorithm per shape at C=4096: qkvz_hi `algo3` +1.9%, wq_hi `algo3` +3.5%, out `algo2` +1.5%, wk `algo13_tensor` +1.3%, sh_gu `algo2` +5.9% (outside the block). Weighted over layers: **0.00397 ms/row = 0.41%** of the long read — below the 5% bar and the pair resolution, so not taken to an engine arm.

- Cache protocol: one fresh load, no cache drops. The stats arm was cold (48.2 GB from disk, 0.0 from page cache) and the diagnostic syncs per dense call (1.59 ms/row), so its throughput and `FNX_PROF` phase lines are not comparable to control; only the per-call event spans are, and they reconstruct the control dense total.
- Correctness: greedy `17 × 23 = **391**`, streamed answer and fixed 128-token coding text byte-identical to the I031-r01 control run. No arithmetic change; no CTest asserts this algorithm.
- Decision: keep the default `pf_gemm` algorithm and the current dequant. Dequant/GEMM overlap, persistent f16 weights, and per-shape algorithm choices are all bounded below 1% overall. Limitation: one host and workload, C=4096 with C=2048/1100 sanity, synthetic microbench weights, same-C bitwise measured only at the listed C. Follow-ups, ranked: **1) I033** — audited to the owner-only gate rows (the full q/k/v split is impossible with the position-split KV cache); 9216 of 12288 `wq` rows per card, expected +1.39% long read and ~1% write, below the bar but bitwise-safe; **2) I029 continuation** — `att` 0.089 + `gdn` 0.072 ms/row (16.8%) with no existing switch help; **3) integration arm** — I031's bitwise `ALGO2` (+0.34%) folded into an I033 branch.

### I033-r01 — owner-only gate rows in `wq`

- Task/status/operator/window: I033 / passed (parity; not promoted) / omp agent, 2026-11-29 07:27–08:33 UTC, `p100-inference-server`, exclusive engine use, 11 fresh loads.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `802d99d`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c…`); candidate `codex/p100-exp/i033-owner-gate` at `e2a3390` (binary `b67af4d8…`); harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Audit that re-scoped I033 (source): `model.cpp` says outright "the K/V cache is split by position: every card projects q for every head and k/v for both KV heads". `k_pf_attn`/`k_pa_score` walk the card's own positions (`kv_owned`, 4-position blocks) and compute partials for **all** `NQH` heads, so both cards need every head's q; the prompt merge (`k_pf_attn_merge`) and the decode merge (`k_att_merge`) read the gate (`qg[… + HD + i]`) **only for the card's own heads**. The full q/k/v split is therefore impossible without a different attention decomposition (head split needs the whole KV ring, which does not fit); the avoidable part is exactly the other card's gate rows.
- Hypothesis: load `wq` per card as q of all `NQH` heads plus the gate of the card's own `NQH/NCARD` heads (9216 of 12288 rows, `qg` layout `[q all | gate own]`), which removes 25% of the `wq` GEMM and 25% of its weight traffic on both the prompt and decode paths with bit-identical arithmetic on every row kept.
- Expected gain (I032-r01): `wq` is 0.05323 ms/row → 0.01331 saved = **+1.39%** of the 0.956 ms/row long read; decode additionally drops 25% of `wq`'s 33 MB/layer weight reads (~1% of write). Below the 5% bar alone; a bitwise-safe integration component like I031.
- Change/hold fixed: `model.hpp` `Q_ROW`/`Q_GATE`; `qrows_gate` in both loaders (trunk and draft); the `qg` layout in `attn_prep`, `attn_prep_append`, `k_attn_part`, `k_pf_attn`, `k_pa_score`, both merges, and the `qg` sizes/strides in `engine.cu`/`prefill.cu`. Held fixed: `wk`/`wv`, `wo`, `qkvz`, `out`, the exchange, routing, and all arithmetic.
- Suites, primary metric, guardrails and correctness: S0 build/load/health; S1 `long` only (38,862 prompt tokens, 200 output tokens); primary = `long.read_tok_s`; guardrails = `long.write_tok_s`, `FNX_PROF` phase ms/row and peak VRAM (the `qg` buffer shrinks by 25%); correctness = greedy `17 × 23 = **391**`, streamed answer, fixed 128-token coding text, and byte-identical prompt/decode outputs against control.
- Cache protocol: one fresh engine load an arm; no cache drops; five alternating pairs; both arms read the model from the same page-cache state per pair (record the engine's weights-read line).
- Budget: 2 screening loads first, then up to 10 loads (5 pairs) if the screen is ≥0.3%.

Five alternating pairs (AB/BA), candidate `e2a3390` / binary `b67af4d8…`, control `a556323c…`:

| Pair | Order | Control read | Candidate read | Paired change | Control write | Candidate write | Paired change |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | control→candidate | 1017.0 | 1038.5 | +2.11% | 56.6 | 57.7 | +1.94% |
| 2 | candidate→control | 1024.7 | 1044.1 | +1.89% | 57.1 | 57.8 | +1.23% |
| 3 | control→candidate | 1026.5 | 1043.9 | +1.70% | 56.3 | 56.9 | +1.07% |
| 4 | candidate→control | 1026.4 | 1043.4 | +1.66% | 56.4 | 57.4 | +1.77% |
| 5 | control→candidate | 1026.3 | 1044.0 | +1.72% | 57.4 | 58.5 | +1.92% |

- Read: median **+1.72%** [+1.66, +2.11], 5/5 pairs positive (control median 1026.3, candidate 1043.9 tok/s).
- Write: median **+1.77%** [+1.07, +1.94], 5/5 pairs positive (56.6 vs 57.7 tok/s).
- Phase ms/row (median): `qkv` **0.0620 → 0.0478 (−22.9%)**, the 25% `wq` row cut plus unchanged `wk`/`wv`; `qkvz` −0.1%, `att` −1.0%, `wo` +1.3%, `out` +0.1%, `hc` −0.1%, `gdn` +0.1% (within noise). Mechanism confirmed as the `qkv` phase alone.
- Cache state: every one of the 11 arms logged **48.2 GB from disk, 0.0 GB from the page cache** — the 79 GB model plus the 28.8 GB PLE does not stay cached on the 94 GiB host, so no pair is cache-confounded. Load 132.0 s (candidate) vs 134.6 s (control median).
- VRAM: `VRAM free 207 / 299 MiB` and `K/V pool 262464 positions free` identical in every arm; no regression.
- Correctness: greedy `17 × 23 = **391**`, streamed answer and fixed 128-token text byte-identical in 5/5 pairs; kept rows use the same GEMMs, inputs and order (no arithmetic change).
- Decision: **passed parity; not promoted** (below the 5% bar). It is a clean bitwise-safe component: fold into an integration branch with I031's `ALGO2` (+0.34%) and measure the combination against B001. Limitations: one host/workload, 5 pairs, no S2/S5 fixtures, 27B build not exercised.

### I034-r01 — integration: I031 `ALGO2` + I033 owner-gate `wq`

- Task/status/operator/window: I034 / passed (parity; not promoted) / omp agent, 2026-11-29 08:52–10:39 UTC, `p100-inference-server`, exclusive engine use, 21 fresh loads.
- Specs/control/constituents/candidate: specs `codex/p100-research-specs` at `34ee23c`; control `1f4d1a046656ac19c4f9c9badb09abe42eab589b` (binary `a556323c…`); constituents `4496d72` (I031, `sp_algo(true, C≥3073)` → `ALGO2`) and `e2a3390` (I033, owner-gate `wq`); candidate `codex/p100-exp/i034-integration` at `380f77a` (`0d19104` + `380f77a` cherry-picked onto the control commit; binary `c0edbf9b…`); harness `bench/bench.py` from the control tree; Strata v0.2.9 `c62d5e3a15b40ea51c96aae9e8d36928965f53ab`.
- Starting evidence: I031-r01 +0.34% read [+0.20, +0.38] (`hc` 0.1228→0.1200 ms/row, write flat); I033-r01 +1.72% read [+1.66, +2.11] and +1.77% write [+1.07, +1.94] (`qkv` 0.0620→0.0478 ms/row), all parity byte-identical. Both were measured on this profile today, with the model fully disk-read (48.2 GB, 0 cache) in every arm.
- Hypothesis: the mechanisms are disjoint (hc down GEMM algorithm vs the `wq` row count), so the combination is additive: ~+2.0% read and ~+1.8% write over control, with the same parity gate.
- Change/hold fixed: exactly the two constituent diffs; nothing else. Held fixed: profile, model, harness, cache protocol.
- Strata and comparisons: **A** = combination vs B001 control, five alternating pairs → cumulative result; **B** = combination vs I033 alone, five alternating pairs → incremental result over the parent, which is the claim that I031 still contributes on top. Components alone are the registered I031-r01 and I033-r01 runs; if either historical block looks incomparable, re-measure it in the same window instead of reusing it.
- Suites, primary metric, guardrails and correctness: S0 build/load/health; S1 `long` only (38,862 prompt tokens, 200 output tokens); primary = `long.read_tok_s`; guardrails = `long.write_tok_s`, `FNX_PROF` `hc` and `qkv` phase ms/row, peak VRAM; correctness = greedy `17 × 23 = **391**`, streamed answer and fixed 128-token text byte-identical in every pair, plus byte-identical `greedy`/`stream`/`parity` between combination and each constituent.
- Cache protocol: one fresh engine load an arm; no cache drops; record each arm's weights-read line; alternate AB/BA in each stratum.
- Budget: up to 20 loads (5 pairs in A and 5 in B); stop stratum B early if A is within noise of I033 alone (nothing to attribute).

Stratum A — combination vs control, five alternating pairs:

| Pair | Order | Control read | Combination read | Paired change | Control write | Combination write | Paired change |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | control→comb | 1027.1 | 1037.9 | +1.05% | 56.4 | 58.5 | +3.72% |
| 2 | comb→control | 1020.0 | 1037.2 | +1.69% | 56.4 | 57.1 | +1.24% |
| 3 | control→comb | 1026.4 | 1046.3 | +1.94% | 56.4 | 56.8 | +0.71% |
| 4 | comb→control | 1025.9 | 1038.4 | +1.22% | 56.8 | 57.4 | +1.06% |
| 5 | control→comb | 1026.0 | 1045.1 | +1.86% | 56.8 | 57.6 | +1.41% |

Stratum B — combination vs I033 (parent), five alternating pairs:

| Pair | Order | I033 read | Combination read | Paired change | I033 write | Combination write | Paired change |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | I033→comb | 1044.0 | 1046.8 | +0.27% | 58.7 | 56.8 | −3.24% |
| 2 | comb→I033 | 1043.0 | 1046.1 | +0.30% | 56.1 | 58.6 | +4.46% |
| 3 | I033→comb | 1044.2 | 1047.1 | +0.28% | 57.7 | 57.7 | 0.00% |
| 4 | comb→I033 | 1044.0 | 1046.3 | +0.22% | 56.9 | 57.9 | +1.76% |
| 5 | I033→comb | 1044.1 | 1046.3 | +0.21% | 57.7 | 56.9 | −1.39% |

- Cumulative (A): read median **+1.69%** [+1.05, +1.94], write **+1.24%** [+0.71, +3.72], 5/5 positive.
- Incremental (B): read median **+0.27%** [+0.21, +0.30], 5/5 positive; write median 0.00% (pair spread is the noise floor).
- Phases (both strata): `qkv` 0.0620→0.0479 (−22.9%, I033) and `hc` 0.1229→0.1200 (−2.3%, I031) in A; in B `hc` 0.1230→0.1202 and `qkv` unchanged. No other phase moves beyond ±2%.
- Cache state: all 21 arms read the model fully from disk (48.2 GB, 0.0 GB cached); VRAM free 207 / 299 MiB and K/V pool 262464 positions identical; load 131.9 s (combination) vs 134.7 s (control).
- Correctness: greedy `17 × 23 = **391**`, stream and fixed 128-token text byte-identical in 10/10 pairs plus the smoke arm; no arithmetic change.
- Additivity: components imply ~2.06%; A measured 1.69% because its combination arm spread 1037.2–1046.3 tok/s while B's was tight at 1046.1–1047.1 (page-cache drift of the long-read total at a stable phase profile, as I029 saw). B and the phases are the attribution evidence; A is the conservative cumulative number.
- Decision: **passed parity; not promoted** (below the 5% bar). The best measured engine configuration on the B001 profile (+1.69% read / +1.24% write). Next: stack with E010-r02's placement/DYN 15 and re-baseline (orthogonal axes, not comparable as-is). Limitations: one host/workload, ten pairs in two strata, no S2/S5/S7, 27B untested.

### E040-r01 — S4 fixed-prefix replay: full re-prefill vs parked-conversation reuse

- Task/status/operator/window: E040 / passed (performance; 8K text parity failed, attributed) / omp agent, 2026-11-30 08:31–10:34 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start and after every observation.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this entry); engine worktree `codex/p100-exp/e040-context-cache` at the harness commit based on I034 `380f77ab17fb5387cb0c3afc4f752b6fc7d1c47b` with **no engine or bench change**; both arms use the existing I034 binary `c0edbf9b8f6d8ea7bfc2b180d731795757385678a4cb2ea4e34663290c611d32` from the `i034` worktree (a rebuild of the identical sources in the harness worktree, `564919d5…`, differs only by embedded worktree paths and path-hashed anonymous-namespace symbol names, so it is not used for the timed arms); learned placement `expert-routes-e010.bin` (`8ebee633…`), `FNX_EXPERT_DYN_GIB=15`; model, shards, MTP, tokenizer and Strata v0.2.9 fixture (`c62d5e3a15b40ea51c96aae9e8d36928965f53ab`) as B001-r01.
- Stratum: IQ3_S 256K, 2×P100-PCIE-16GB Gen3 x16; two prompt-depth strata of 8192 and 32768 target prompt tokens, calibrated with the pinned tokenizer (29,206 and 105,690 corpus chars); the tokenizer's chat rendering was 2 tokens below the server's in the smoke (1605 vs 1607), so exact prompt_tokens are reported per pair. One fresh engine load per observation.
- Hypothesis: reusing a parked conversation cuts streaming TTFT and evaluated prompt tokens on the follow-up versus a full re-prefill of the same prompt, and the restored state reproduces the greedy answer exactly.
- Change/hold fixed (fixture only): the measured prompt is byte-identical in both arms (same bytes, same template, greedy, `reasoning_effort=none`). **park**: the preamble reads the measured conversation (`system A` + corpus), one short unrelated request parks it, and the measured follow-up restores it from the conversation cache, then reads the tail. **full**: the preamble reads the same corpus under a different system message (`system B`), so the cached prefix diverges at token 0, then the same short distractor; the measured follow-up is read from zero. Both preambles read exactly one long prompt and one distractor, so the expert cache is warmed to the same depth. The distractor is the same shape in both arms and both include the fixed assistant turn.
- Suites, primary metric, guardrails, parity and budget: S4 fixture (new); primary = streaming TTFT from request send to the first content/reasoning delta and the reused/evaluated prompt tokens (`cache_n`/`prompt_n` from the server's llama.cpp-style timings, cross-checked against the engine's `prompt N tokens = R reused + E read` line). Secondary: `prompt_ms`, restore/park latency from the engine log, cache bytes from `/v1/status`, and one exploratory live-repeat of the measured prompt. Guardrails: the measured answer and finish must be byte-identical across arms; full must report 0 reused; park must report a restore and >0 reused; prompt_tokens within 25% of target; clean shutdown. Budget: fixture smoke first, then 2 arms × 5 alternating pairs per stratum (20 observations), order alternated pair to pair; stop on a parity failure or after the budget.
- Cache protocol: one fresh engine load per observation (model fully disk-read); preamble long read warms experts in both arms; no global page-cache drops; MemAvailable and telemetry recorded. The OS page cache for the 26.8 GiB PLE table is uncontrolled and reported.
- Reproduction commands and archive: `research/reproduction/E040/run_s4.sh <artifact-root>` on the worktree; per-observation `profile.json`, `commands.txt`, `server.log`, `engine.log`, `telemetry.csv`, `result.json`; `summary.json`/`summary.md`; archive `/home/trav/p100-research/artifacts/E040/{r01,diag-readwindows0,smoke}/` on `p100-inference-server`, raw outside Git, with a checksum-verified mirror in the workstation's sibling `Scream-P100-lab-artifacts/E040/` (`sha256sum -c SHA256SUMS` OK for all three).

## Results

Fixture smoke (`artifacts/E040/smoke/`, 2,048 target tokens before the 8K/32K calibration): 1,647-token measured prompt; full 2.296 s vs parked 0.459 s TTFT, restore 36 ms, 1,601 reused / 46 evaluated tokens, parity yes. It exercised the fixture once before the matrix.

Schedule: 21 fresh loads for the primary matrix (10 at 8K, 10 at 32K, plus one clean retry of 8K pair-05 full), two smoke loads and two attribution-diagnostic loads — 25 loads in all. Load order alternated full→park on odd pairs and park→full on even pairs. All 20 primary observations are valid. The first pair-05 full attempt is retained as `8k/pair-05/full-attempt1/` and excluded: its measurement completed (`cache_n` 0, TTFT 7.8644 s, answer `docs/A770_SPEED_SPEC.md`) but the harness's stdout pipe to the stopped schedule broke before it wrote `valid`; the clean rerun (7.8586 s) is in the pair.

8K stratum — measured prompt 8,202 tokens, five alternating pairs (control = full re-prefill, candidate = parked restore):

| Pair | Full TTFT s | Park TTFT s | TTFT saved | Full eval tok | Park eval tok | Park reused tok | Restore ms | Text parity |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | 7.857 | 0.477 | 93.92% | 8,202 | 46 | 8,156 | 46 | no (prefix) |
| 2 | 7.864 | 0.485 | 93.83% | 8,202 | 46 | 8,156 | 52 | no (prefix) |
| 3 | 7.861 | 0.483 | 93.85% | 8,202 | 46 | 8,156 | 52 | no (prefix) |
| 4 | 7.871 | 0.477 | 93.94% | 8,202 | 46 | 8,156 | 45 | no (prefix) |
| 5 | 7.859 | 0.484 | 93.84% | 8,202 | 46 | 8,156 | 47 | no (prefix) |

- Median full TTFT **7.861 s**, parked **0.483 s**, median paired saving **93.85%** [93.83, 93.94].
- Median evaluated tokens 8,202 → **46** (8,156 reused; the tail is the fixed assistant turn, follow-up and generation prompt). `prompt_ms` 7,823.2 → 450.9; engine-log restore 47 ms.
- Preamble base read (untimed) 7.89 s, distractor 0.69 s.

32K stratum — measured prompt 32,716 tokens, five alternating pairs:

| Pair | Full TTFT s | Park TTFT s | TTFT saved | Full eval tok | Park eval tok | Park reused tok | Restore ms | Text parity |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | 30.613 | 0.544 | 98.22% | 32,716 | 46 | 32,670 | 85 | yes |
| 2 | 30.613 | 0.555 | 98.19% | 32,716 | 46 | 32,670 | 90 | yes |
| 3 | 30.630 | 0.543 | 98.23% | 32,716 | 46 | 32,670 | 94 | yes |
| 4 | 30.639 | 0.553 | 98.20% | 32,716 | 46 | 32,670 | 96 | yes |
| 5 | 30.644 | 0.558 | 98.18% | 32,716 | 46 | 32,670 | 92 | yes |

- Median full TTFT **30.630 s**, parked **0.553 s**, median paired saving **98.20%** [98.18, 98.23].
- Median evaluated tokens 32,716 → **46** (32,670 reused). `prompt_ms` 30,548.8 → 497.1; engine-log restore 92 ms.
- Preamble base read 30.76 s, distractor 0.80 s. Both arms answered `A770_SPEED_SPEC.md` byte-identically in 5/5 pairs.
- Exploratory live repeat of the measured prompt on the now-live conversation (not part of the pair claim): 8K median TTFT 0.091 s, 8,195 reused / 7 evaluated; 32K 0.110 s, 32,709 reused / 7 (10 samples each stratum).

Correctness — the 8K text split is the tail read path, not the restore:

- 8K full answers were `docs/A770_SPEED_SPEC.md` in 5/5 and parked answers `A770_SPEED_SPEC.md` in 5/5; only the 5-token directory prefix differs, and each arm is internally consistent. The predeclared byte-identical gate therefore fails at 8K.
- Attribution: one extra 8K pair with `FNX_READ_WINDOWS=0` on **both** arms (`artifacts/E040/diag-readwindows0/`). The parked arm's 46-token tail then takes the prompt path like the full arm's read. Both answered `docs/A770_SPEED_SPEC.md` (parity yes); parked TTFT 1.7448 s vs 8.1509 s full, restore 51 ms, 8,156 reused / 46 evaluated.
- With the production profile the 46-token tail is read through decode windows (`FNX_READ_WINDOWS=144`), a different arithmetic path from the full arm's prompt-path read. That path difference flips the prefix of a near-tie answer; it is not evidence that the saved K/V or recurrent state is wrong, and the matched-path diagnostic reproduces the full answer exactly. The restored `SeqState` includes the per-card recurrent Gated DeltaNet state, conv/PLE histories, QSA rings and draft cells; the restore event and matched-path parity cover it behaviourally. No logit dumps were taken.
- The matched path costs: the same parked read is 1.7448 s instead of 0.483 s, i.e. ~1.27 s for the 46-token tail through the prompt path. The production decode-window shortcut is worth that much per short follow-up.

Cache state, footprint and diagnostics:

- Engine-log conversation-cache holds: 8K `parked … bytes=649,310,208` at park and `restored … bytes=172,933,120` after restore; 32K `1,383,673,856` at park and `345,866,240` after restore. These are the engine's `bytes_held()` figures and include the conversation's checkpoints (`FNX_CKPT_EVERY=16384`, `FNX_CKPTS=12`); the 2,000 MiB budget fits one 32K conversation at this checkpoint policy, not two.
- Every arm read 48.2 GB from disk (0.0 GB page cache) at 0.78 GB/s; load 135.0–140.1 s (median 140.0). Telemetry: SM median 1,189 MHz (max 1,328), 8K temp max 48 °C / power max 211 W, 32K 57 °C / 216 W; card memory max 15,971 MiB.
- The `/v1/status` conversation-cache view returned no fields under `api_key: none`, so cache bytes and events come from the engine log; the fixture treats the log as the evidence and the status snapshot as optional.

Decision: **passed on performance; 8K text parity failed under the production profile and is attributed to the decode-window tail path.** Parking a conversation cuts the measured follow-up's streaming TTFT by 93.85% at 8K and 98.20% at 32K and replaces a full 8,202/32,716-token read with a 46-token tail, at a 47/92 ms restore; 32K answers are byte-identical and the matched-path 8K diagnostic is byte-identical. The predeclared byte-identical gate cannot be claimed for 8K on the production profile: a resume-parity gate needs the same read path for both arms or first-token logit comparison. Limitations: one host, model and profile; a single follow-up turn; no branching/rollback/compaction, eviction, restart persistence, NVMe tier, corrupt/partial-checkpoint fallback or concurrency (S5); greedy text only; one diagnostic pair; the base read and distractor are part of the session cost but untimed. Follow-ups: S4 correctness matrix with logit gates (I042), NVMe/RAM tiering and budget sizing (I004), multi-turn agent-replay cost (I043). I042-r01 has since measured the logit gate: the matched path is text-identical but not logit-identical (max Δ 0.58–1.01, KL 0.0007–0.0078), and the 8K production flip is a top-1 near-tie (margins 0.0936/0.0912) inside a deterministic path shift.

### I042-r01 — first-token logit parity of full re-prefill vs parked restore

- Task/status/operator/window: I042 / passed (characterized; logit parity is path-dependent, not bitwise) / omp agent, 2026-11-30 11:28–13:18 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start and after every observation.
- Parent/control/candidate: E040-r01's stack and fixture; engine `380f77a`/binary `c0edbf9b…`, learned placement `8ebee633…` + DYN 15; no engine or bench change. Harness: `research/reproduction/E040/{s4_fixture.py,i042_compare.py,run_i042.sh}` on `codex/p100-exp/e040-context-cache`. The logits come from the engine's existing passive `FNX_DUMP_FIRST_LOGITS` (`engine/src/session.cpp:544`), which writes the full-vocabulary float32 logits of each request's first generated token to `PATH.<n>`; the measured follow-up is `PATH.2` (base read, distractor, measured, live repeat).
- Stratum: as E040-r01 — measured prompts 8,202 and 32,716 tokens, production profile and 2×P100; one fresh engine load per observation. A matched-path control at each depth sets `FNX_READ_WINDOWS=0` on both arms so the parked arm's 46-token tail takes the prompt path.
- Hypothesis: the E040-r01 8K text split is a first-token near-tie; the restored K/V and recurrent state are exact, and the production difference is the tail read path. The matched path should be bitwise equal or within a small logit tolerance.
- Suites, primary metric and secondary evidence: S4 (no S1/S2/S3/S5). Primary = first-token logit parity: full-vocabulary max |Δlogit|, top-1 token agreement, bidirectional full-vocabulary KL, and the max |Δ| over the union of each arm's top-20. Secondary = decoded top-1/top-5 tokens, generated-text parity, the matched-path comparison, and a run control that compares the same full arm's logits across two separate loads.
- Predeclared classes (thresholds fixed before the matrix; `shifted` was added after the fixture smoke and while the matrix was running, before any matrix result was analyzed, because the smoke showed an unchanged argmax with a larger shift): **exact** all full-vocabulary logits bitwise equal; **within** same top-1 and max |Δ| ≤ 0.05; **shifted** same top-1 but max |Δ| > 0.05; **near_tie** top-1 differs, each top-1 is inside the other arm's top 5, max |Δ| ≤ 0.5 and KL(full‖park)+KL(park‖full) ≤ 1e-3; **divergent** otherwise. Report all raw metrics; the class is a summary, not a substitute.
- Cache protocol: one fresh engine load per observation (model fully disk-read), preamble long read warms experts in both arms, no page-cache drops; the logit dump is passive (a host write of logits already computed). Same measured-prompt hash per pair; full must report 0 reused, parked must report a restore.
- Budget: 3 production pairs + 1 matched-path pair per depth = 16 loads, ~50 minutes; stop on a dump/mapping failure or after the budget.
- Reproduction commands and archive: `bash research/reproduction/E040/run_i042.sh <artifact-root>`; `i042_compare.py` writes `summary.json`/`summary.md`; raw dumps (`logits.*`, ~1 MB each) and per-observation files under `/home/trav/p100-research/artifacts/I042/r01/`, outside Git, with a checksum-verified workstation mirror in the sibling `Scream-P100-lab-artifacts/I042/r01/` (`sha256sum -c SHA256SUMS`).

## Results

Matrix: 16 fresh loads (3 production pairs at each depth, 1 matched pair at each depth) — 12 production + 4 matched observations, all valid. The fixture's engine shutdown makes the window 11:40–13:18 UTC (~98 min, not the predeclared ~50). A 1-pair fixture smoke at 8K preceded it with the same production metrics as matrix pair 1.

Determinism: two separate loads of the same variant give **bitwise-equal** first-token logits in all four controls (8K full and park, 32K full and park; max |Δ| 0). The engine and the passive dump are reproducible when the preamble/read path is identical.

| Variant / depth | Pairs | Top-1 full → park | Top-1 gaps full / park | Max Δ (full vocab) | Top-20 union max Δ | KL(full‖park)+KL(park‖full) | Text parity |
| --- | ---: | --- | --- | ---: | ---: | ---: | ---: |
| production 8K | 3 | `docs` → `A` (flip; rank 2/2) | 0.0936 / 0.0912 | 0.87617 | 0.645349 | 0.009873 | 0/3 |
| production 32K | 3 | `A` → `A` | 0.5944 / 0.9529 | 1.038846 | 0.700146 | 0.028389 | 3/3 |
| matched 8K | 1 | `docs` → `docs` | 0.2271 / 0.0602 | 1.006683 | 0.810037 | 0.007787 | 1/1 |
| matched 32K | 1 | `A` → `A` | 0.8539 / 0.8350 | 0.577850 | 0.464947 | 0.000726 | 1/1 |

The three production pairs at each depth are identical to six decimals, so the per-depth values above are one deterministic sample repeated three times.

Controls:

| Control | 8K | 32K |
| --- | --- | --- |
| Same variant, two loads (bitwise?) | **yes** (full and park), max Δ 0 | **yes** (full and park), max Δ 0 |
| Production full vs matched full (different distractor read path → expert state) | max Δ 0.798529, KL 0.005295 | max Δ 2.127311, KL 0.018260 |

Predeclared classes: production 8K **divergent** 3/3; production 32K **shifted** 3/3; matched 8K **shifted**; matched 32K **shifted**. No pair met `within` (max |Δ| ≤ 0.05) or `exact`. The 8K production flip is structurally a top-2 near-tie (each arm's top-1 is the other's rank 2; the pairwise docs–A shift is ~0.185 against margins of 0.0936/0.0912), but it fails the predeclared near-tie thresholds because max |Δ| 0.876 > 0.5 and KL 0.0099 > 1e-3.

Interpretation:

- The parked restore is deterministic but **not logit-identical** to the full re-prefill on either read path: max |Δ| 0.58–1.04, top-20 union 0.46–0.81, KL 0.0007–0.028. The earlier E040-r01 text match was a top-1 stability result, not a logit-equality result.
- The cross-variant full-arm control (same measured prompt, different preamble/distractor read path and expert state) shifts logits by **more** than the parked-vs-full difference at 32K (2.13 vs 1.04) and by a comparable amount at 8K (0.80 vs 0.88). A different preamble/expert-cache/read path alone therefore moves first-token logits at this scale; the save/load copy itself cannot be blamed for the park-vs-full delta, and this design cannot isolate its own contribution from the preamble effect. The matched comparison bounds the combined restore-plus-preamble difference (8K 1.007 / KL 0.0078; 32K 0.578 / KL 0.0007).
- Text/top-1 parity holds wherever the top-1 margin exceeds the path shift: 32K production (margin 0.59–0.95) and both matched variants. It fails only at the 8K production near-tie (margin 0.09). The matched 8K park keeps `docs` by a 0.060 margin, so that pair is also a near-tie that happened to land the same way.
- Hypothesis rejected: the restored state is not bitwise/logit-exact and the matched path is not within the 0.05 tolerance. What holds: deterministic per variant, 32K production text parity 3/3, matched text parity 2/2, and a quantified path-dependent logit shift.

Decision: **passed as a characterization.** Resume parity must not be gated on byte-identical logits or text across different read/expert paths. A workable S4 gate from these observations: top-1 agreement with a near-tie rule (accept the other arm's top-1 when it is within the measured path shift of the argmax) and a distribution tolerance — the observed KL sums span 0.0007–0.028, so `KL(full‖park)+KL(park‖full) ≤ 0.05` would pass every pair here; a max-|Δ| gate alone cannot separate the 8K flip (0.876) from the stable 32K case (1.039). At 8K the production profile cannot also claim byte-identical text; either accept top-2 membership or force the follow-up tail onto the prompt path (at the ~1.27 s cost measured in E040-r01). Limitations: the arms have different preambles by construction, so the save/load copy is not isolated; first token only, greedy, one host/model/profile; one matched pair per depth (determinism makes repeats low-value); the S4 branch/rollback/eviction/corruption matrix remains unrun; the class thresholds are strict and label the 8K near-tie divergent. Follow-ups: I042 (parity characterized; matrix next), I004, I043. I044-r01 has since isolated the copy: save→reset→load is bitwise exact at the first token on both arms and depths, so the deltas above are preamble/expert-state effects. I046-r01 then applied the gate to the S4 matrix: 4/4 cells pass (8K near-tie KL 0.0316, 32K KL 0.0065, eviction bitwise).

### I044-r01 — in-process save/reload logit isolation

- Task/status/operator/window: I044 / passed / omp agent, 2026-11-30 21:30–21:55 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start and after every observation.
- Parent/control/candidate: engine branch `codex/p100-exp/i044-reload-probe` at `f241221`, from `380f77a`; binary `21091efc…`. The probe is diagnostic only: with `FNX_RELOAD_PROBE=PATH` set, `Session::reload_probe` runs after each read; unset, the path is inert and the default arithmetic is unchanged. Stock profile, learned placement `8ebee633…`, DYN 15. Harness `research/reproduction/E040/{run_i044.sh,i044_compare.py}` on `codex/p100-exp/e040-context-cache` at `86c106b`.
- Method: at the state the last read left (position N-1), save the whole state S, feed the prompt's last token, and dump the full-vocabulary first-token logits (`live1`); then save→reset→load S, feed the same token, dump (`restored`); then live again (`live2`); finally restore S for `generate()`. The dumps are `PATH.<n>.{live1,restored,live2}`; the measured follow-up is index 2 (base, distractor, measured, repeat). Four observations: 8K/32K × full/park, one fresh load each. The probe adds three first windows per request; request text is unchanged.
- Results: in all four arms and both depths, `live1` vs `live2` and `restored` vs `live2` are **bitwise equal** (max Δ 0, KL sum 0, top-1 equal, class exact). The measured texts match E040-r01 (`docs/A770_SPEED_SPEC.md` full 8K, `A770_SPEED_SPEC.md` park 8K, `A770_SPEED_SPEC.md` both 32K).
- Decision: **passed.** The save→reset→load copy is bitwise exact at the first-token logits in-process. The I042 park-vs-full and cross-variant logit differences are therefore not the save/load copy: they come from the different preamble/expert-cache/read path (the production-vs-matched full-arm control shifted logits by 0.80/2.13). The restore's own contribution is zero at the first token.
- Limitations: first token only; the probe binary is diagnostic and not for timing; one observation per arm/depth (the probe is deterministic, so repeats are low-value); later-token and direct recurrent-state dumps are not included (the answer/top-1 checks cover them behaviourally).
- Archive: `/home/trav/p100-research/artifacts/I044/r01/` on `p100-inference-server` (4 observations, three 1 MB dumps each, summary/manifest), outside Git, with a checksum-verified mirror in `Scream-P100-lab-artifacts/I044/r01/` (83 files).

### I045-r01 — S4 correctness matrix: branching, rollback, eviction

- Task/status/operator/window: I045 / passed (behavior); answer parity inconclusive for branch/rollback / omp agent, 2026-11-30 21:56–22:45 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start.
- Parent/control/candidate: E040/I042 stack; engine `380f77a` / binary `c0edbf9b…` (stock, no probe), learned placement `8ebee633…` + DYN 15; harness `research/reproduction/E040/{i045_matrix.py,i045_summary.py,run_i045.sh}` on `codex/p100-exp/e040-context-cache`. Each scenario has a **reuse** arm and a **control** observed in separate fresh loads; the control reads an unrelated same-corpus preamble so its measured prompt is a cold full read.
- Scenarios: **branch** 8K/32K — base X read, distractor parks X, branch B1 restores X, then B2 (same base, different follow-up) must resume from the base checkpoint; control reads B2 cold. **rollback** 8K — X read, distractor, A1, then B2 cuts the live conversation back to the base; the engine must resume from the base checkpoint; control reads B2 cold. **evict** 8K — X read and parked, then ten unrelated 8K conversations (each parked) push the 2 GiB conversation cache past its budget; B2 must fall back to a full read (`cache_n` 0); control reads B2 cold. B2 asks for the first file's line count (not the file-name near-tie of E040).
- Suites, primary metric and secondary evidence: S4 (no S1/S2/S3/S5). Primary = the measured answer's text parity against the cold control, the reused/evaluated tokens (`cache_n`/`prompt_n`), and for eviction the `cache_n=0` fallback with at least one engine-log eviction; secondary = TTFT, restore events, branch1/turn1 reuse and cache bytes. Guardrails: controls must report 0 reused; reuse arms must report >0 (branch/rollback) or 0 (eviction); every observation must be valid.
- Not testable in this build: restart persistence (checkpoints are host memory; a fresh load is the full-re-prefill control), corrupt/partial checkpoint fallback (no serialized checkpoint format), compaction (no engine-side compaction). Recorded, not simulated.
- Cache protocol: one fresh engine load per observation, model fully disk-read, no page-cache drops; preamble long read warms experts in both arms.
- Budget: 8 loads (branch 8K+32K, rollback 8K, evict 8K; reuse + control each), ~50 minutes; stop on a parity failure or after the budget.
- Reproduction commands and archive: `bash research/reproduction/E040/run_i045.sh <artifact-root>`; `i045_summary.py` writes `summary.json`/`summary.md`; per-observation files under `/home/trav/p100-research/artifacts/I045/r01/`, outside Git, with a checksum-verified mirror in `Scream-P100-lab-artifacts/I045/r01/` (63 files).

## Results

| Scenario | Depth | Base tok | Reuse cache_n | Reuse eval tok | Branch1 / turn1 cache_n | TTFT reuse / control s | Evictions (tokens) | Text arm / control | Parity |
| --- | --- | ---: | ---: | ---: | ---: | --- | ---: | --- | --- |
| branch | 8K | 8,156 | 8,149 | 52 | 8,156 | 0.487 / 7.842 | 0 | 347 / 1 | no |
| branch | 32K | 32,670 | 32,663 | 52 | 32,670 | 0.487 / 30.585 | 0 | 437 / 447 | no |
| rollback | 8K | 8,156 | 8,149 | 52 | 8,156 | 0.474 / 7.848 | 0 | 347 / 1 | no |
| evict | 8K | 8,156 | 0 | 8,201 | — | 7.880 / 7.847 | 7 (57,164) | 1 / 1 | yes |

- Checkpoint resume: the branch/rollback measured prompt resumed from 8,149 of the base's 8,156 tokens (32,663 of 32,670 at 32K) — the base message-boundary checkpoint, 7 tokens before the base end — and read a 52-token tail. `branch1`/`turn1` restored the full base (8,156 / 32,670). Reuse TTFT 0.47–0.49 s against 7.84–30.59 s for the cold controls.
- Eviction: ten unrelated 8K conversations plus their distractors produced **7 evictions (57,164 tokens)**; the conversation was gone, so the measured request fell back to a full 8,201-token read (`cache_n` 0) and its answer matched the cold control (`1`), at 7.880 s vs 7.847 s.
- Answer parity: branch and rollback **fail**. The reuse path answers `347` in both 8K cells and `437` at 32K; the cold full path answers `1` in every 8K control (branch, rollback, eviction) and `447` at 32K. The first corpus file (`docs/A770_SPEED_SPEC.md`) has **760 lines**, so neither answer is correct: the counting prompt is not a correctness oracle. The split is systematic by path (reuse/tail vs full/prompt), not random; the eviction cell, where both arms take the full path, matches. I047's later-token gate then passed 4/4; the eviction cell is bitwise at all four steps.
- Decision: **passed on behaviour; answer-level parity is inconclusive for the checkpoint-resume path with this prompt.** The matrix verifies the checkpoint selection/branching (base checkpoint at 8,149/32,663), the rollback cut-back, and the eviction fallback (7 evictions, full read, parity). It does not certify generated-answer parity: the counting prompt is unstable and the reuse path's 52-token tail takes the decode-window path that I042 measured as a logit shift (I044 showed the copy itself is bitwise exact). Do not use generated counts as the S4 oracle; gate with first-token logits or a deterministic-answer task (I046). I046-r01 then passed the logit gate 4/4: the 8K text split is a digit near-tie (`3` vs `1`, ranks 3/4, KL 0.0316) and the 32K count changed while the top-1 (`4`) and KL 0.0065 passed; the eviction cell was bitwise (max Δ 0). Not testable in this build: restart persistence, corrupt/partial checkpoint, compaction. Limitations: one observation per cell; text only (no logit dumps in this matrix); the controls' preamble differs from the reuse arms' by construction.

### I046-r01 — logit-gated S4 matrix: branch, rollback, eviction

- Task/status/operator/window: I046 / passed (4/4 logit gate) / omp agent, 2026-12-01 04:35–05:24 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start.
- Parent/control/candidate: I045's cells and cold full-read controls; stock engine `380f77a` / binary `c0edbf9b…`, learned placement `8ebee633…` + DYN 15. The measured request's first-token logits come from the engine's existing passive `FNX_DUMP_FIRST_LOGITS`; `i045_matrix.py --dump-first-logits` records the dump at the measured request's generate index. Harness `research/reproduction/E040/{i045_matrix.py,i046_compare.py,run_i046.sh}`.
- Why: I045's counting prompt split the answers by path (reuse 347/437 vs full 1/447; the true line count is 760, so neither is an oracle), and I044 showed the save/load copy is bitwise exact. The remaining question is whether the checkpoint-resume/eviction path preserves the first-token distribution, not a generated count.
- Cells: branch 8K and 32K, rollback 8K, eviction 8K; reuse and cold control for each (8 loads, one fresh engine load per observation), same prompts and protocol as I045.
- Predeclared gate: load the measured request's full-vocabulary first-token logits from both arms and pass iff `KL(full‖park)+KL(park‖full) ≤ 0.05` **and** (the top-1 ids agree **or** each arm's top-1 is inside the other arm's top 5). Report top-1, max |Δlogit|, top-20 union max |Δ|, KL both ways and the generated text for context; text is not the gate. A pair with KL > 0.05 fails even if the text matches; a pair within KL but with the top-1 outside the other's top 5 fails as a distribution/argmax divergence.
- Cache protocol: one fresh engine load per observation, model fully disk-read, no page-cache drops; the dump is passive.
- Not testable in this build: restart persistence, corrupt/partial checkpoint fallback, compaction (as I045).
- Budget: 8 loads, ~50 minutes; stop on a dump/mapping failure or after the budget.
- Reproduction commands and archive: `bash research/reproduction/E040/run_i046.sh <artifact-root>`; `i046_compare.py` writes `summary.json`/`summary.md`; per-observation files under `/home/trav/p100-research/artifacts/I046/r01/`, outside Git, with a checksum-verified mirror in `Scream-P100-lab-artifacts/I046/r01/` (110 files).

## Results

| Scenario | Depth | Top-1 reuse / control | Rank (reuse top-1 in control / control top-1 in reuse) | Max Δ | Top-20 union Δ | KL sum | Text reuse / control | Pass |
| --- | --- | --- | --- | ---: | ---: | ---: | --- | --- |
| branch | 8K | 18 `3` / 16 `1` | 3 / 4 | 1.46361 | 0.90284 | 0.031624 | 347 / 1 | **yes** |
| branch | 32K | 19 `4` / 19 `4` | 1 / 1 | 1.03245 | 0.72363 | 0.006479 | 437 / 447 | **yes** |
| rollback | 8K | 18 `3` / 16 `1` | 3 / 4 | 1.46361 | 0.90284 | 0.031624 | 347 / 1 | **yes** |
| evict | 8K | 16 `1` / 16 `1` | 1 / 1 | **0** | **0** | **0** | 1 / 1 | **yes** |

- **4/4 cells pass the predeclared gate.** The 8K branch/rollback top-1 differs (`3` vs `1`), but it is a four-way digit near-tie: the control's top-1 is rank 4 in the reuse arm and the reuse top-1 is rank 3 in the control, with KL 0.0316 ≤ 0.05. The I045 answer split is that near-tie, not a checkpoint/KV failure.
- 32K: top-1 agrees (`4`), KL 0.0065; the 10-line text difference is the model's counting instability, while the first-token distribution passes.
- Eviction: the fallback full read is **bitwise identical** to the cold control at the first token (max Δ 0, KL 0) and the answer matches; the eviction/fallback path introduces no distribution change.
- Combined with I044 (save/load copy bitwise exact), the S4 branching, rollback and eviction paths preserve the first-token distribution within the predeclared tolerance; generated counts are not a correctness signal.

Decision: **passed.** The I042 gate (KL sum ≤ 0.05 with top-1 agreement or a top-5 near-tie) separates the S4 matrix correctly: all four reuse cells pass, the 8K text split is a digit near-tie, the 32K text change is not accompanied by a top-1/KL change, and the eviction fallback is exact. A max-|Δ| gate would fail here (up to 1.46), so the KL/top-1 rule is the right one. I047 extends the gate to steps 1–3: 4/4 cells pass, and the eviction cell is bitwise at all four steps. Limitations: first token only; one observation per cell; later-token behaviour is not gated (the generated counts diverge); not testable in this build: restart persistence, corrupt/partial checkpoint, compaction.

### I047-r01 — later-token logit gate: branch, rollback, eviction

- Task/status/operator/window: I047 / passed (4/4 cells, all four steps) / omp agent, 2026-12-01 06:45–07:35 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start.
- Parent/control/candidate: I046's cells and cold full-read controls; diagnostic engine branch `codex/p100-exp/i047-logit-trajectory` at `050426d`, from `380f77a` (the probe is inert unless `FNX_LOGIT_TRAJECTORY` is set; no arithmetic or default path changes). Learned placement `8ebee633…` + DYN 15. Harness `research/reproduction/E040/{i045_matrix.py,i047_compare.py,run_i047.sh}`.
- Probe: after the read, save the state, feed the prompt's last token, then the fixed teacher-forced continuation tokens 18,19,22 (`3,4,7`), dumping the full-vocabulary next-token logits after each feed (steps 0–3), and restore the state for `generate()`. `FNX_LOGIT_PROMPT=8201` (8K) or `32715` (32K) limits the probe to the measured follow-up; the request text is unchanged.
- Cells: branch 8K/32K, rollback 8K, eviction 8K; reuse + cold control each (8 loads). Same prompts/protocol as I045/I046.
- Predeclared gate: for each step 0–3, `KL(reuse‖control)+KL(control‖reuse) ≤ 0.05` and (top-1 equal or each arm's top-1 inside the other's top 5), the I042 rule; a cell passes only if all four steps pass. Report top-1, ranks, max |Δlogit| and KL per step; the generated text is context, not the gate.
- Cache protocol: one fresh engine load per observation, model fully disk-read, no page-cache drops; the probe is passive.
- Not testable in this build: restart persistence, corrupt/partial checkpoint fallback, compaction.
- Budget: 8 loads, ~50 minutes; stop on a dump/mapping failure or after the budget.
- Reproduction commands and archive: `bash research/reproduction/E040/run_i047.sh <artifact-root>`; `i047_compare.py` writes `summary.json`/`summary.md`; per-observation files under `/home/trav/p100-research/artifacts/I047/r01/`, outside Git, with a checksum-verified mirror in `Scream-P100-lab-artifacts/I047/r01/` (95 files).

## Results

| Scenario | Depth | Text reuse / control | Step 0 top-1 / KL | Step 1 | Step 2 | Step 3 | Cell |
| --- | --- | --- | --- | --- | --- | --- | --- |
| branch | 8K | 347 / 1 | 18 / 16, 0.02733 | 19 / 19, 0.02700 | 22 / 22, 0.02561 | 248046 / 248046, 5.57e-05 | **pass** |
| branch | 32K | 437 / 447 | 19 / 19, 0.009447 | 19 / 19, 0.004379 | 22 / 22, 0.004135 | 248046 / 248046, 1.38e-05 | **pass** |
| rollback | 8K | 347 / 1 | 18 / 16, 0.02733 | 19 / 19, 0.02700 | 22 / 22, 0.02561 | 248046 / 248046, 5.57e-05 | **pass** |
| evict | 8K | 1 / 1 | 16 / 16, 0 | 19 / 19, 0 | 22 / 22, 0 | 248046 / 248046, 0 | **pass** |

- **4/4 cells pass all four steps.** Steps 1–2 feed the fixed `3,4,7` continuation after the measured prompt; step 0 is the next-token distribution itself.
- 8K: step 0 is the digit near-tie (`3` vs `1`; ranks 4/3; KL 0.0273), but steps 1–2 agree on top-1 (`4`, `7`) with KL 0.0270/0.0256, and step 3 (after `347`) is near-exact (5.6e-5). The near-tie does not grow along the teacher-forced continuation.
- 32K: every step agrees on top-1; KL falls 0.0094 → 4.1e-3 → 1.4e-5.
- Eviction: **bitwise identical at all four steps** (max Δ 0, KL 0); the full fallback matches the control exactly, as in I046.
- The generated count differences (`347` vs `1`, `437` vs `447`) are the model's unstable count at step 0, not a state/path divergence: the distributions and the following steps agree.

Decision: **passed.** The checkpoint/branch/rollback/eviction paths preserve the next-token distribution over the first four teacher-forced steps within the predeclared gate (KL ≤ 0.05 and top-1 agreement or a top-5 near-tie per step). With I044's bitwise-exact copy and I046's first-token gate, the S4 state paths are correct within tolerance; a max-|Δ| gate would still fail (up to 1.43), so the KL/top-1 rule remains the usable one. Limitations: one observation per cell; the fixed continuation `3,4,7` biases the trajectory toward one answer; four steps only; other continuations and later tokens untested; the probe binary is diagnostic; not testable in this build: restart persistence, corrupt/partial checkpoint, compaction.

### I048-r01 — broader continuation set and six steps

- Task/status/operator/window: I048 / failed the predeclared broader gate (1/4 cells) / omp agent, 2026-12-01 08:11–09:01 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start.
- Parent/control/candidate: I047's eight cells and cold full-read controls; diagnostic engine branch `codex/p100-exp/i048-continuations` at `740c7bb`, from `050426d` (the probe is inert unless `FNX_LOGIT_TRAJECTORY` is set; no arithmetic or default path change). Learned placement `8ebee633…` + DYN 15. Harness `research/reproduction/E040/{i045_matrix.py,i048_compare.py,run_i048.sh}`.
- Probe: after the read, save the state; for each continuation restore the state, feed the prompt's last token and the continuation tokens, and dump the full-vocabulary next-token logits (`PATH.<n>.<c>.<step>`); restore the state for `generate()`. `FNX_LOGIT_PROMPT=8201` (8K) or `32715` (32K) limits it to the measured follow-up; request text unchanged.
- Continuations (fixed on both arms): c0 `18,19,22,198,198` (`347` + newlines), c1 `16,198,198,16,198` (`1` + newlines), c2 `53,3475,13,198,198` (`V redu.` + newlines); steps 0–5 (step 0 is the prompt's next token).
- Cells: branch 8K/32K, rollback 8K, eviction 8K; reuse + cold control each (8 loads). Same prompts/protocol as I045–I047.
- Predeclared gate: for every continuation and step, `KL(reuse‖control)+KL(control‖reuse) ≤ 0.05` and (top-1 equal or each arm's top-1 inside the other's top 5); a cell passes only if all 3×6 steps pass. Report top-1, ranks, max |Δlogit| and KL per step; text is context.
- Cache protocol: one fresh engine load per observation, model fully disk-read, no page-cache drops; the probe is passive.
- Not testable in this build: restart persistence, corrupt/partial checkpoint fallback, compaction.
- Budget: 8 loads, ~70 minutes; stop on a dump/mapping failure or after the budget.
- Reproduction commands and archive: `bash research/reproduction/E040/run_i048.sh <artifact-root>`; `i048_compare.py` writes `summary.json`/`summary.md`; per-observation files under `/home/trav/p100-research/artifacts/I048/r01/`, outside Git, with a checksum-verified mirror in `Scream-P100-lab-artifacts/I048/r01/` (207 files).

## Results

| Scenario | Depth | Text reuse / control | Failing steps | Max KL (worst step) | Cell |
| --- | --- | --- | ---: | --- | --- |
| branch | 8K | 347 / 1 | 7/18 | 0.2552 (c1 step 2) | **fail** |
| branch | 32K | 437 / 447 | 2/18 | 0.1087 (c1 step 5) | **fail** |
| rollback | 8K | 347 / 1 | 7/18 | 0.2552 (c1 step 2) | **fail** |
| evict | 8K | 1 / 1 | 0/18 | 0 | **pass** |

- The broader set **fails the predeclared gate in 3/4 cells**. Branch and rollback exceed KL 0.05 on 7/18 steps at 8K and 2/18 at 32K; the worst is the `1` continuation at step 2 (KL 0.2552, top-1 `17` in both, ranks 1/1 — a distribution shift, not an argmax flip).
- The natural `347` path is much closer: branch 8K fails only 1/6 of its steps (c0 step 4, KL 0.0675); the off-path `1` continuation fails 4/6, and the neutral `V redu.` path 2/6. The divergence is **continuation-dependent**, not uniform.
- Eviction is **bitwise identical at all 18 steps** (max Δ 0, KL 0), as in I046/I047: the full fallback matches the cold control exactly.
- The state copy is exact (I044); the divergence is the prompt-path difference (checkpoint + 52-token tail through decode windows vs a full prompt read) propagating under teacher forcing. The earlier I047 pass covered only one 4-step path and therefore understated this.

Decision: **failed the broader gate.** A general claim that the parked/checkpoint/rollback path preserves the next-token distribution within KL 0.05 is not supported: three cells fail on off-path and later steps, with the worst at 0.255. The I046/I047 passes remain valid only for their scope (first token; the `347` continuation for four steps). The eviction fallback remains exact. Practical options, to test next: force the same read path (`FNX_READ_WINDOWS=0`) for answer-parity-critical sessions (E040 measured ~1.27 s extra per short 8K follow-up); gate the model's natural continuation rather than arbitrary teacher forcing; or set a continuation/step-dependent tolerance. Limitations: one observation per cell; three fixed continuations, one deliberately off-path; six steps; the 0.05 threshold; one host/model.

### I049-r01 — matched-path broader trajectory

- Task/status/operator/window: I049 / failed (matched path; 1/4 cells) / omp agent, 2026-12-01 09:05–09:55 UTC, `p100-inference-server`, exclusive engine use, both cards idle at start.
- Parent/control/candidate: I048's cells and cold full-read controls; diagnostic binary `88c5da64…` (multi-continuation trajectory). Both arms set `FNX_READ_WINDOWS=0`, so the parked arm's 52-token follow-up tail is read through the prompt path instead of the decode windows; everything else is I048's protocol. Learned placement `8ebee633…` + DYN 15. Harness `research/reproduction/E040/{i045_matrix.py,run_i049.sh}` and `i048_compare.py`.
- Why: I048 failed 3/4 cells on the production profile (branch 8K/rollback 7/18 steps, worst KL 0.255; branch 32K 2/18, 0.109). The only structural difference left is the tail read path (decode windows vs prompt path), which I042 measured as a first-token shift (matched 8K KL 0.0078, 32K 0.0007). This run tests whether matching the path closes the broader divergence; if it does, the answer-critical mode is concrete (E040 measured ~1.27 s extra for a short 8K follow-up).
- Cells: branch 8K/32K, rollback 8K, eviction 8K; reuse + cold control each (8 loads), the same three continuations (`347`, `1`, `V redu.`) and six steps.
- Predeclared gate: identical to I048 — per continuation/step `KL(reuse‖control)+KL(control‖reuse) ≤ 0.05` and (top-1 equal or each arm's top-1 inside the other's top 5); a cell passes only if all 3×6 steps pass.
- Cache protocol: one fresh engine load per observation, model fully disk-read, no page-cache drops; the probe is passive.
- Not testable in this build: restart persistence, corrupt/partial checkpoint fallback, compaction.
- Budget: 8 loads, ~90 minutes; stop on a dump/mapping failure or after the budget.
- Reproduction commands and archive: `bash research/reproduction/E040/run_i049.sh <artifact-root>`; `i048_compare.py --root` writes `summary.json`/`summary.md`; per-observation files under `/home/trav/p100-research/artifacts/I049/r01/`, outside Git, with a checksum-verified mirror in `Scream-P100-lab-artifacts/I049/r01/` (207 files).

## Results

| Scenario | Depth | Text (matched) | Failing steps production → matched | Max KL production → matched | Cell |
| --- | --- | --- | ---: | --- | --- |
| branch | 8K | 1 / 1 | 7 → 6 / 18 | 0.2552 → 0.1254 | **fail** |
| branch | 32K | 447 / 437 | 2 → 4 / 18 | 0.1087 → 0.1438 | **fail** |
| rollback | 8K | 1 / 1 | 7 → 6 / 18 | 0.2552 → 0.1254 | **fail** |
| evict | 8K | 1 / 1 | 0 → 0 / 18 | 0 → 0 | **pass** |

- The matched path is a **major 8K contributor**: the worst step halves (0.2552 → 0.1254), one fewer failing step, and both arms answer `1`. Most early steps fall 5–10× (c0 s1 0.0270 → 0.0024; c1 s2 0.2552 → 0.1254; c1 s3 0.1130 → 0.0281; c2 s2 0.0465 → 0.0035).
- It does **not** close the gate: 6/18 steps at 8K and 4/18 at 32K still exceed 0.05. At 32K the matched path has *more* failing steps than production (2 → 4) and a worse maximum (0.109 → 0.144); some later/off-path steps worsen (c0 s4 0.0675 → 0.0839; c1 s4 0.0081 → 0.1188). The 32K answers swap (`447` vs `437`) and neither matches the true count.
- Eviction is **bitwise identical at all 18 steps** in both profiles.
- Interpretation: the decode-window tail is the dominant first-order contributor at 8K, not the sole source. The residual is the checkpoint+tail two-stage prefill vs one full read — different chunk boundaries produce a slightly different K/V state that grows under teacher forcing. Matching the read path is necessary but not sufficient for a strict all-step distribution guarantee.

Decision: **failed.** `FNX_READ_WINDOWS=0` alone is not an answer-critical mode: it reduces the 8K divergence and aligns the 8K answer, but 3/4 cells still fail and 32K does not improve. Options: gate the model's natural continuation with a tolerance; make the state bit-equal by using the same prefill shape (engine change); or accept the path-dependent distribution. Eviction remains exact. Limitations: one observation per cell; three continuations × six steps; one host/model; the matched-path cost (~1.27 s per short 8K follow-up) is cited from E040, not re-measured here.

### I050-r01 — natural-continuation trajectory and chunk-aligned resume

- Task/status/operator/window: I050 / **passed as a diagnosis; production natural-path gate failed, aligned bitwise gate passed** / omp agent, 2026-12-01 10:28–11:05 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every arm. Specs `codex/p100-research-specs` predeclaration `cf7cc7e` (results in this record); lab worktrees `/home/trav/p100-research/e040` (harness `045e4d4`) and `/home/trav/p100-research/i048` (engine `740c7bb`).
- Specs/control/candidate/parent: I048's cells and cold full-read controls; engine branch `codex/p100-exp/i048-continuations` at `740c7bb` (probe inert unless `FNX_LOGIT_TRAJECTORY` is set; no arithmetic or default-path change), diagnostic binary `88c5da64…`; learned placement `expert-routes-e010.bin` (`8ebee633…`) + `FNX_EXPERT_DYN_GIB=15`; production profile unchanged. Control = the measured follow-up read from zero after an unrelated same-length preamble; candidate = the same follow-up restored from the base conversation's message-boundary checkpoint. One fresh engine load per observation.
- Why: I048 failed 3/4 cells on a hand-picked 3-continuation set and I049 showed `FNX_READ_WINDOWS=0` is necessary but not sufficient (3/4 cells still fail; 32K worsens). The remaining candidate cause is the two-stage checkpoint+tail prefill versus one full read: the base checkpoint is saved at the last message boundary (8,149 / 32,663), which is **not** a `FNX_PF_ROWS` (4096) chunk boundary, so the tokens after the checkpoint were computed in a different chunk shape than the cold read's final chunks. I050 separates the natural-continuation question from the chunk-shape question.
- Matrix N (natural continuation, production fixture): branch 8K/32K and rollback 8K, same prompts and protocol as I048 (`i050_matrix.py --chars` unset; measured 8,201/32,715 tokens). Continuations are each arm's own greedy answer tokens from I048/I049, verified against the run's text: 8K control `1` = `16` and reuse `347` = `18,19,22`; 32K control `447` = `19,19,22` and reuse `437` = `19,18,22` (pinned tokenizer, `enable_thinking=false`; round-trip checked). Each path is padded with `198` tokens to five tokens, so every path has six dumps (step 0 = next token after the prompt). Both arms receive every path. Primary = per-step KL sum and top-1 along each natural path, plus answer text and token parity; gate = I042's `KL(reuse‖control)+KL(control‖reuse) ≤ 0.05` and (top-1 equal or each top-1 inside the other's top 5) at every step of every path.
- Matrix S (chunk-aligned resume, 8K and 32K branch only): the corpus length is nudged so the base conversation's last message boundary is exactly 8,192 or 32,768 tokens, i.e. on an absolute `FNX_PF_ROWS = 4096` boundary: 29,356 chars (8K) and 105,881 chars (32K), calibrated with the pinned tokenizer (`enable_thinking=false`, which reproduces the engine's 8,149/8,156 boundary exactly). Then the base checkpoint is saved after the same `[4096,8192)` / `[28672,32768)` chunk as the cold read, and the resumed segments start on the cold read's own boundaries. Both arms set `FNX_READ_WINDOWS=0`: the resumed 46-row tail is otherwise short enough for the decode-window shortcut (`FNX_READ_WINDOWS=144`), while the cold read's same 46 rows are the last chunk of a prompt-path segment, so the arithmetic paths would differ by construction. Gate: **bitwise** — max |Δlogit| 0 and KL 0 at every step, with the reuse arm reporting `cache_n = 8192/32768` (a different `cache_n` invalidates the alignment attempt and is rerun with corrected chars). If bitwise, the residual is attributed to chunk shape and a bitwise S4 gate is usable for aligned resumes; if not, the residual is not chunk shape alone and the natural-path KL gate stays.
- Profile-value failures recorded in advance: `FNX_PF_ROWS=8192` is OOM at DYN 13/16/20 (I023) and 6144 is 1.65% slower with DYN 20; neither is retried here. No `FNX_PF_ROWS` value can align both the 8,149 message boundary and the cold read's segment boundaries because 8,149 is not a multiple of the row count, so the alignment is done in the fixture (corpus length), not the profile.
- Cache protocol: one fresh engine load per observation (model fully disk-read), preamble long read warms experts in both arms, no page-cache drops; the trajectory probe is passive and the request text is unchanged. Answer text is context, not the gate; the token paths are declared before the matrix.
- Budget and attempts: Matrix N = 6 loads (3 cells × 2 arms), Matrix S = 4 loads (2 cells × 2 arms); ~90 minutes. One optional evict-8K sanity cell and one optional 128K branch cell only if the window remains (128K would need a raised `--conversation-cache-mib`, declared as an arm-specific profile). At most one engine diagnostic iteration (~9 min build) if Matrix S cannot isolate the chunk effect with the fixture. A mis-calibrated aligned attempt (wrong `cache_n`) is excluded, retained, and rerun; every other failure is retained.
- Reproduction commands and archive: `bash research/reproduction/E040/run_i050.sh <artifact-root>`; `i050_compare.py` writes `summary.json`/`summary.md` per matrix; per-observation `profile.json`, `commands.txt`, `server.log`, `engine.log`, `telemetry.csv`, `result.json` and the selected probe dumps under `/home/trav/p100-research/artifacts/I050/{r01,aligned}/`, outside Git, with a checksum-verified workstation mirror in `Scream-P100-lab-artifacts/I050/` (`sha256sum -c SHA256SUMS`: 567/567 OK, 446 MiB). Harness `codex/p100-exp/e040-context-cache`: matrix probe-keying/metrics at `58cbb4b`, the running schedule at `df7d38d`, the validity gate in `i050_compare.py` at `045e4d4` (merged before the final comparison); the pre-matrix smoke ran at `f485d58` and is retained invalid. Both cards were idle at start, before every arm and at the end; loads 135.0–140.1 s.

## Results

Matrix N (production fixture, measured prompts 8,201/32,715 tokens; both arms receive both declared natural paths; gate per step, 6 steps per path = 12 per cell):

| Cell | Text reuse / control | Path fails (control / reuse) | Worst KL (path/step) | Max Δ | cache_n reuse/control | TTFT s reuse/control | Cell |
| --- | --- | --- | --- | ---: | --- | --- | --- |
| branch 8K | `347` / `1` | 4/6 + 1/6 = **5/12** | 0.2552 (control s2) | 2.534 | 8,149 / 0 | 0.909 / 8.286 | fail |
| branch 32K | `437` / `447` | 0/6 + 1/6 = **1/12** | 0.06204 (reuse s4) | 1.404 | 32,663 / 0 | 1.119 / 31.276 | fail |
| rollback 8K | `347` / `1` | 4/6 + 1/6 = **5/12** | 0.2552 (control s2) | 2.534 | 8,149 / 0 | 0.903 / 8.294 | fail |

- **0/3 cells pass and 0/3 are bitwise.** The natural paths reproduce I048's continuation-dependent split rather than removing it: the reuse arm's own `347` path is close (1/6 fails at 8K, KL 0.0675 at step 4; 1/6 at 32K, 0.0620), while the control's own `1` path is the worst 8K path (4/6, up to 0.2552 at step 2). Answer text still differs by arm at both depths (`347`/`1`, `437`/`447`); source parity is exact, so the paths are the arms' own greedy tokens.
- The 32K control path passes all 6 steps; only the reuse's `437` path fails step 4 (0.0620). The 8K branch and rollback are identical (same checkpoint/prompts).

Matrix S (chunk-aligned fixture; base message boundary at 8,192/32,768 tokens, both arms `FNX_READ_WINDOWS=0`):

| Cell | Chars | Text reuse / control | cache_n reuse/control | Prompt tok reuse/control | TTFT s reuse/control | Steps bitwise | Dumps byte-identical | Cell |
| --- | ---: | --- | --- | --- | --- | --- | --- | --- |
| branch 8K | 29,356 | `1` / `1` | 8,192 / 0 | 8,244 / 8,244 | 1.973 / 8.746 | **12/12** | **12/12** | **pass** |
| branch 32K | 105,881 | `347` / `347` | 32,768 / 0 | 32,820 / 32,820 | 2.244 / 32.845 | **12/12** | **12/12** | **pass** |

- **2/2 cells bitwise: max |Δlogit| 0 and KL 0 at every step of both paths; all 24 measured dumps compare byte-for-byte (`cmp`), not merely as parsed floats.** The aligned fixture's base reads are 8,199/32,775 tokens and the resumed request reads exactly 52 tail tokens from 8,192/32,768 (`prompt 8244 tokens = 8192 reused + 52 read`; likewise 32,820/32,768). The 8K aligned answers are `1` in both arms and 32K `347` in both.
- The aligned corpus changes the answers relative to the production paths (8K reuse `250` in the production-read-path smoke, `1` with `FNX_READ_WINDOWS=0`; 32K both `347`), so the declared production paths are fixed teacher-forced trajectories there, not the aligned arms' own tokens. Source parity is reported as NO for the aligned cells; the bitwise equality makes every declared path equal, which is the stronger result.
- Cost of the matched path: the 52-row tail through the prompt path is 1.506/1.526 s `prompt_ms` (TTFT 1.97/2.24 s) versus 0.444/0.440 s through the production decode windows (TTFT 0.91/1.12 s). The aligned checkpoint is 43/105 tokens later than the message boundary (8,192 vs 8,149; 32,768 vs 32,663), and the branch/rollback measured request loads it in-process (no parked-restore log line); the branch1 park restore is 47/94 ms (production) and 48/97 ms (aligned) for the full base. Cache at park 649,310,208 / 1,383,673,856 bytes, 172,933,120 / 345,866,240 after restore, inside the 2,000 MiB budget.
- The aligned bitwise result also rules out the preamble/expert-cache state as an arithmetic source: the two arms read different preamble conversations (`SYSTEM_A` vs `SYSTEM_B`) before the measured request, yet the measured states and logits are identical once the prefill shape matches.

Attempts and excluded work: the pre-matrix aligned smoke (`smoke/`) is retained invalid because the first harness revision keyed the probe dumps by path label rather than continuation index; the fix (`58cbb4b`) was in place for the matrix. The first aligned arm's top-level `tee` log is missing (the matrix root did not exist when `tee` opened it); its `result.json`, `server.log`, `engine.log`, `telemetry.csv` and dumps are intact. No arm was retried for a gate or hardware reason; all 10 matrix observations are valid. Not run: the evict-8K cell (bitwise in I048/I049, not part of the residual question), the 128K branch cell (the 2,000 MiB conversation cache cannot hold a 128K conversation; a raised-budget stratum is needed), restart persistence, corrupt/partial checkpoints and compaction (not testable in this build).

Decision:

- **The residual is the two-stage prefill/chunk shape, not irreducible model or path sensitivity.** With the base checkpoint on an absolute `FNX_PF_ROWS=4096` boundary and the resumed tail on the same read path, the state and all measured logits are bitwise identical to the cold read (2/2 cells, 24/24 dumps). I049's matched-path failure is explained by the unaligned checkpoint (8,149/32,663); matching the read path alone is necessary but not sufficient.
- **The production natural-path gate fails** (0/3 cells; 8K branch/rollback 5/12 steps, worst KL 0.2552; 32K 1/12, 0.0620). Do not claim the I042 0.05 distribution-parity gate for the current message-boundary resume on the production read path.
- **Usable S4 gate:** bitwise logits only when the resume checkpoint shares the cold read's prefill boundary and the tail uses the same read path; otherwise the resume is path-dependent and no distribution-parity claim is made. The aligned mode costs one prompt-path tail read (~1.5 s for 52 rows) but remains 4–15× faster than the cold read (1.97/2.24 s vs 8.75/32.85 s).
- **Servicing fix (follow-up I051):** make the reference full read split at the same message boundaries the conversation cache checkpoints (or save/resume a checkpoint at the last `FNX_PF_ROWS` boundary with absolute chunk alignment). The first should restore bitwise parity on the fast production read path; the second re-reads ≤4,095 tokens. Both need their own arm. **I052:** 128K depth with a raised conversation-cache budget. **I053:** restart persistence, corrupt/partial-checkpoint fallback and compaction.
- Limitations: one host/model/profile, one observation per cell, two depths, branch/rollback only; the aligned mode is a fixture construction, not yet a serving-path policy; the aligned cells' natural answers differ, so their source parity is contextual. The 8K rollback cell is identical to branch by construction.

### I051-r01 — chunk-aligned serving resume

- Task/status/operator/window: I051 / **passed the predeclared bitwise gate; A is not a stock-preserving reference, B is stock-transparent at 32K and answer-transparent at 8K** / omp agent, 2026-12-02 21:01–21:30 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every arm. Specs predeclaration `55c7486`; engine branch `codex/p100-exp/i051-chunk-aligned-resume` at `25041b9` (binary `d9f7d517…`), harness `c35c725`/`48af2086`/`8c37e36` on `codex/p100-exp/e040-context-cache`.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this predeclaration); engine branch `codex/p100-exp/i051-chunk-aligned-resume` at `25041b9` from I048's `740c7bb` (probe inert unless `FNX_LOGIT_TRAJECTORY` is set), one build; learned placement `expert-routes-e010.bin` (`8ebee633…`) + `FNX_EXPERT_DYN_GIB=15`; production profile and fixture (measured prompts 8,201/32,715 tokens). Control = the same cold full read; candidate = the same follow-up resumed from the conversation cache. Both arms of a matrix carry the same new toggles, so the only difference is the prefill shape being tested.
- Why: I050 showed the residual is the two-stage prefill/chunk shape: an aligned checkpoint plus a matched read path is bitwise, but the production message-boundary checkpoint (8,149/32,663) is not on an `FNX_PF_ROWS=4096` boundary. I051 implements the two serving-path fixes and gates both on bitwise logits.
- Candidate A — message-boundary segments (`FNX_SEG_ALL=1`): prefill a read in segments ending at every message boundary, without saving extra checkpoints. The cold read then computes its state at 8,149/32,663 from the same segment as the cached checkpoint, and the resumed tail's message-boundary segments (46/1/4 rows at 8K) are identical on both arms through the production decode-window path. Expected `cache_n` 8,149/32,663 and the production-class TTFT; gate bitwise.
- Candidate B — aligned checkpoints (`FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1`): save a checkpoint on every absolute 4,096-row boundary and prefer the longest aligned checkpoint over a full parked state that does not end on one. Resumes at 4,096 (8K) / 28,672 (32K), re-reading 4,053/3,991 tokens; the resumed segments then start on the cold read's own chunk boundaries. Expected `cache_n` 4,096/28,672; gate bitwise, guardrail TTFT below the cold full read. Extra checkpoint memory is recorded from the engine log/`bytes_held`; 32K is attempted only if the 2,000 MiB cache budget holds it (otherwise record the eviction/fallback and either raise `--conversation-cache-mib` as a declared arm profile or leave it unrun).
- Matrix cells: A at branch 8K/32K (reuse+control, 4 loads); B at branch 8K (reuse+control, 2 loads), then B 32K if the cache fits (2 loads). This is 6–8 loads, ~30–40 min, plus one ~9 min build. Stop on a bitwise failure with no in-budget toggle fix or at the budget.
- Suites, primary metric, guardrails and parity: S4 only. Primary = I050's trajectory parity (2 declared production paths × 6 steps: the control `1`/`347` and reuse `347` paths at 8K, `447`/`437` at 32K) with the bitwise gate `max |Δlogit| = 0` and KL 0 at every step; secondary = measured TTFT and prompt read time against I050's production 0.909/1.119 s reuse and 8.286/31.276 s cold reads, answer text, `cache_n`/prompt tokens, and checkpoint/held bytes. Guardrail: TTFT below the cold full read in the same arm. Text is context; the bitwise logits are the gate.
- Cache protocol and archive: one fresh engine load per observation (model fully disk-read), preamble warms experts in both arms, no page-cache drops; the probe is passive and request text is unchanged. `run_i051.sh` writes per-observation `profile.json`, `commands.txt`, `server.log`, `engine.log`, `telemetry.csv`, `result.json` and the measured probe dumps under `/home/trav/p100-research/artifacts/I051/{a-seg,b-align}/`, outside Git, with a checksum-verified workstation mirror in `Scream-P100-lab-artifacts/I051/` (`sha256sum -c SHA256SUMS`: 414/414 OK, 320 MiB). A failed toggle arm is retained; the default (toggles off) path is the stock I048 behavior and is not re-measured as a timing control.

## Results

Matrix A (`FNX_SEG_ALL=1` on both arms; production read path):

| Cell | Text reuse / control (stock) | cache_n | TTFT s reuse/control | prompt_ms reuse/control | Resume vs control | vs stock cold read |
| --- | --- | --- | --- | --- | --- | --- |
| branch 8K | `41` / `41` (`1`) | 8,149 | 0.907 / 8.668 | 449.6 / 8,179.8 | **bitwise 12/12** | differs: max Δ 3.425, KL 0.4495; answer changes |
| branch 32K | `437` / `437` (`447`) | 32,663 | 1.133 / 31.722 | 452.2 / 30,998.8 | **bitwise 12/12** | differs: max Δ 2.073, KL 0.1019; answer changes |

- A passes the predeclared bitwise gate 2/2 (max Δ 0, KL 0 at every step of both declared paths). It keeps the production message-boundary checkpoint and the fast window tail (0.91/1.13 s), and the cold read now splits at the same message boundaries.
- But A changes the cold reference itself: the 8K full read answers `41` instead of the stock `1`, and 32K `437` instead of `447`; the first-token distributions differ from the stock I050 control by max Δ 3.43/2.07 (KL 0.45/0.10). The added tail splits send the 46-row follow-up tail and other message-bounded rows through the decode-window path instead of the stock prompt path. A is a self-consistent **gate mode**, not a stock-preserving serving mode.

Matrix B (`FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1` on both arms):

| Cell | Text reuse / control (stock) | cache_n | TTFT s reuse/control | prompt_ms reuse/control | Resume vs control | vs stock cold read |
| --- | --- | --- | --- | --- | --- | --- |
| branch 8K | `1` / `1` (`1`) | 4,096 | 5.218 / 9.546 | 4,756.5 / 9,072.8 | **bitwise 12/12** | differs: max Δ 1.999, KL 0.0663; answer same |
| branch 32K | `447` / `447` (`447`) | 28,672 | 5.519 / 37.066 | 4,820.3 / 36,358.8 | **bitwise 12/12** | **bitwise** (max Δ 0, KL 0) |

- B passes the predeclared bitwise gate 2/2 and, at 32K, is **bitwise with the stock I050 cold read** as well as with its own cold read; the 32K answer `447` matches stock.
- At 8K, B's cold read differs from stock by max Δ 2.0 (KL 0.0663) while keeping the stock answer `1`. The cause is localized: the aligned position 8,192 lies inside the final assistant message, so the 4-row `[8192,8196)` segment takes the decode-window path while the stock full read computes those rows in a prompt-path chunk. At 32K the next 4,096 multiple (32,768) is beyond the body, so there is no interior aligned split and the cold read is bitwise with stock.
- Cost and memory: B resumes at 4,096/28,672 and re-reads 4,105/4,043 tokens (TTFT 5.22/5.52 s, still 1.8×/6.7× faster than the same-arm full reads). The aligned checkpoint set raises the held bytes at park from 649,310,208 to 995,176,448 (8K) and from 1,383,673,856 to 3,458,871,296 (32K); the 32K arm therefore ran a declared 6,000 MiB conversation cache (no evictions), and the 8K arm fits the shared 2,000 MiB. Restores are 65 ms (4,096) and 107 ms (28,672).
- The 32K B control is slower than the stock 32K control (37.07 vs 31.28 s; base read 36.56 vs 30.67 s). The 6,000 MiB cache/base-read profile is the likely contributor; the same-arm guardrail (reuse below full) still holds, but the control is not a timing-comparable stock baseline.

Attempts and exclusions: all six matrix observations are valid; one predeclared optional cell (B 32K) was run with the raised cache and is included. No arm was retried. The stock-transparency comparison is a new harness check (`i051_stock.py`), not part of the predeclared gate; it is reported as secondary evidence and a limitation. The B 32K arm uses a 6,000 MiB conversation cache, the only profile diff; the A and B 8K arms use the shared 2,000 MiB. Not run: rollback/eviction cells, 128K depth, restart persistence, corrupt/partial checkpoints, compaction, and any S1/S3 quality check on A's changed cold answer.

Decision:

- **I051-r01 passes the predeclared bitwise gate** (A 2/2, B 2/2; max Δ 0, KL 0 at all 24 steps per matrix). The chunk-aligned resume is implementable on the serving path.
- **B is the usable alignment mode:** bitwise with its cold read at both depths and bitwise with the stock cold read at 32K; at 8K it preserves the stock answer but not the stock logits, because of the 4-row interior aligned split. **A is a gate mode, not a serving fix:** it is fast (0.91/1.13 s) but changes the cold reference's answers and logits.
- **Usable S4 gate:** aligned checkpoints (`FNX_CKPT_ALIGN` + `FNX_RESUME_ALIGN`) plus the resumed read at 4,096/28,672 gives a bitwise gate with the toggled cold read; at 32K it is also stock-transparent. At 8K, either gate on the toggled cold read (bitwise 12/12) or wait for the interior-segment refinement.
- **Follow-up I054:** make the 8K aligned mode stock-transparent by not splitting on an aligned position inside the final assistant message (save only aligned checkpoints up to the last user-message boundary) or by forcing an interior aligned-chunk segment through the prompt path; re-check max Δ vs stock and TTFT. **I052:** 128K depth with the larger cache. **I053:** restart persistence and corrupt/partial fallback.
- Limitations: branch only, one observation per cell, production profile; the B 32K control runs with the 6,000 MiB cache; A's changed cold answer is not quality-evaluated; no rollback/evict evidence for the toggles; the stock-transparency gate was added after the predeclaration and is reported as secondary.

### I054-r01 — stock-transparent 8K aligned resume

- Task/status/operator/window: I054 / **passed: both 8K and 32K are bitwise with the stock I050 cold read** / omp agent, 2026-12-02 05:58–06:11 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every arm. Specs predeclaration `f989775`; engine `codex/p100-exp/i054-stock-transparent-align` at `fc7e6ae7` (binary `6f0d571b…`), harness `e746c4e1` on `codex/p100-exp/e040-context-cache`.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this predeclaration); engine branch `codex/p100-exp/i054-stock-transparent-align` at `fc7e6ae7` from I051's `25041b9`, one build; learned placement `8ebee633…` + `FNX_EXPERT_DYN_GIB=15`; production fixture (measured 8,201/32,715 tokens). Control = the **stock** I050 cold-read dumps (binary `88c5da64…`, no toggles) and, for the same-toggle parity, the candidate's own cold read; candidate = the measured follow-up resumed from the aligned 4,096/28,672 checkpoint with `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1`.
- Why: I051's aligned mode is bitwise with its cold read at both depths and with the stock cold read at 32K, but at 8K it differs by max Δ 2.0 / KL 0.066 (answer unchanged) because the 8,192 aligned split makes the 4-row `[8192,8196)` segment take the decode-window shortcut while the stock full read computes those rows in a prompt-path chunk. I054 keeps the 4,096 resume and forces an interior segment that starts on an aligned chunk boundary onto the prompt path (`Engine::prefill(..., force_prompt)`; tied to `FNX_CKPT_ALIGN`, defaults off).
- Cells and gate: branch 8K and 32K, reuse + control each (4 loads). Primary = **bitwise with the stock I050 cold read** (max |Δlogit| 0 and KL 0 at every step of both declared production paths) and bitwise reuse vs control; secondary = answer parity, TTFT below the cold full read, `cache_n`/prompt tokens and held bytes. The 8K gate is the new requirement; 32K is a regression check (I051 B was already stock-bitwise). Expected `cache_n` 4,096/28,672; the 32K arm uses the declared 6,000 MiB conversation cache (the aligned checkpoint set needs 3.22 GiB), the 8K arm the shared 2,000 MiB.
- Budget: one ~9 min build + 4 loads, ~20–25 min; stop on a failure of the 8K stock-bitwise gate with no in-budget fix. The force-prompt flag is not a separate profile knob; the arms are the I051 B toggles with it active by construction.
- Cache protocol and archive: one fresh engine load per observation, preamble warms experts in both arms, no page-cache drops; the probe is passive. `run_i054.sh` writes per-observation files under `/home/trav/p100-research/artifacts/I054/`, outside Git, with a checksum-verified workstation mirror in `Scream-P100-lab-artifacts/I054/` (`sha256sum -c SHA256SUMS`: 211/211 OK, 160 MiB). The stock comparison uses the I050 production control dumps and reports max Δ/KL per path/step; the same-toggle comparator reports reuse vs control.

## Results

Matrix: branch 8K and 32K, `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1` on both arms, interior aligned segments forced to the prompt path; 32K uses the declared 6,000 MiB conversation cache.

| Cell | Text reuse / control (stock) | cache_n | TTFT s reuse/control | prompt_ms reuse/control | Resume vs control | vs stock cold read |
| --- | --- | --- | --- | --- | --- | --- |
| branch 8K | `1` / `1` (`1`) | 4,096 | 5.371 / 9.715 | 4,899.4 / 9,240.4 | **bitwise 12/12** | **bitwise** (max Δ 0, KL 0) |
| branch 32K | `447` / `447` (`447`) | 28,672 | 5.504 / 37.142 | 4,828.3 / 36,411.7 | **bitwise 12/12** | **bitwise** (max Δ 0, KL 0) |

- **Both depths are stock-transparent: max |Δlogit| 0 and KL 0 at every step of both declared production paths, against the stock I050 cold read and against the candidate's own cold read.** Answers are `1` (8K) and `447` (32K), matching stock. The fixed 4-row `[8192,8196)` segment now runs the prompt path; the force-prompt rule applies only to interior segments starting on an aligned `FNX_PF_ROWS` boundary, so the stock short-read window path and the default (toggles-off) behavior are unchanged.
- Cost: the 8K/32K resumes re-read 4,105/4,043 tokens (TTFT 5.37/5.50 s, `prompt_ms` 4.90/4.83 s) instead of the production 0.48/0.55 s; they remain 1.81×/6.75× faster than the same-arm full reads (9.71/37.14 s). Parked bytes are 995,176,448 (8K) and 3,458,871,296 (32K) versus stock 649,310,208 / 1,383,673,856; restores are 56 ms (4,096) and 106 ms (28,672). The 32K arm needs the 6,000 MiB cache; the 8K arm fits the shared 2,000 MiB. No evictions.
- The 32K control is again slower than the stock 32K control (37.14 vs 31.28 s; base read 36.57 vs 30.67 s) with the 6,000 MiB cache; the same-arm guardrail holds. This is a cache/profile timing effect, not a correctness one.

Attempts and exclusions: all four observations are valid; no retry. The 32K arm uses the declared 6,000 MiB conversation cache (the only profile diff); the 8K arm uses 2,000 MiB. Not run: rollback/eviction cells with the toggles, 128K depth, restart persistence, corrupt/partial checkpoints, compaction, and S1/S3 quality checks (the cold read is bitwise with stock at both tested depths, so no answer change is expected).

Decision:

- **I054 passes the predeclared gate.** The only 8K gap from I051 is closed: interior aligned segments on the prompt path make the aligned-resume mode **bitwise with the stock cold read at 8K and 32K**, with reuse-vs-control bitwise parity and matching answers.
- **Usable S4 gate:** `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1` with the force-prompt rule and the 4,096/28,672 resume; verify bitwise logits against the stock cold read. This is a correctness mode, not the fast production path: 5.37/5.50 s vs 0.48/0.55 s (the production window tail remains non-bitwise vs stock, I050/I051).
- **Deployment caveat:** the aligned checkpoint set costs 0.93 GiB (8K) and 3.22 GiB (32K) held at park; 32K needs a 6,000 MiB conversation cache. Reducing the retained aligned checkpoints to the last one before the body (I055) should bring 32K back toward the 2,000 MiB budget without losing the bitwise resume for follow-ups.
- **Follow-up I055:** minimal aligned-checkpoint retention (last aligned boundary, plus one older for branch divergence) — measure held bytes, resume position, bitwise parity and TTFT. **I052:** 128K depth with the larger cache. **I053:** restart persistence, corrupt/partial fallback, compaction.
- Limitations: branch only, one observation per cell, 8K/32K on one host/model; no rollback/evict or 128K evidence for the mode; the 32K control's cache-induced slowdown is not a stock timing baseline.

### I055-r01 — minimal aligned-checkpoint retention

- Task/status/operator/window: I055 / **passed: stock-bitwise at 8K and 32K, and 32K now fits the shared 2,000 MiB conversation cache** / omp agent, 2026-12-02 06:26–06:40 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every arm. Specs predeclaration `f709f9f1`; engine `codex/p100-exp/i055-min-aligned-checkpoints` at `302c6bce` (binary `99165ae8…`), harness `6f76ab8f` on `codex/p100-exp/e040-context-cache`.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this predeclaration); engine branch `codex/p100-exp/i055-min-aligned-checkpoints` at `302c6bce` from I054's `fc7e6ae7`, one build; learned placement `8ebee633…` + `FNX_EXPERT_DYN_GIB=15`; production fixture (measured 8,201/32,715 tokens). Control = the **stock** I050 cold read (bitwise gate) and I054's full aligned set as the memory baseline (3.46 GiB parked at 32K, 6,000 MiB cache); candidate = `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1` with only the last aligned boundary before the body plus one older (`FNX_CKPT_ALIGN_OLD=1`), run with the **shared 2,000 MiB conversation cache**.
- Why: I054 showed the aligned mode is stock-transparent but its every-4,096 checkpoint set raises the parked 32K conversation from 1.38 GiB to 3.22 GiB and needs 6,000 MiB. A resume only uses the longest aligned checkpoint inside the shared prefix (28,672 at 32K), so the older aligned states are dead weight. I055 keeps the aligned *segment* boundaries (I054's chunk shape and force-prompt rule) but only the last aligned checkpoint plus one older (for a branch that diverges before the last), falling back to the message-boundary/full state when neither is in the prefix.
- Cells and gate: branch 8K and 32K, reuse + control each (4 loads). Primary = **bitwise with the stock I050 cold read** (max |Δlogit| 0, KL 0 at every step of both declared paths) and bitwise reuse vs control; **32K held bytes ≤ 2,000 MiB with no eviction** of the measured checkpoint; secondary = answer parity (`1`/`447`), `cache_n` 4,096/28,672, TTFT below the cold full read, restores and the retained checkpoint count. Expected: 8K ~0.995 GB (checkpoints 4,096 and 8,149; unchanged from I054), 32K ~1.98 GB (16,384, 24,576, 28,672, 32,663) versus 3.46 GB at I054.
- Revision rule: if the last+older 32K arm exceeds the 2,000 MiB budget or evicts, run the last-only arm (`FNX_CKPT_ALIGN_OLD=0`) at 32K (reuse+control, 2 loads) and use that as the in-budget configuration; both arms are retained.
- Budget: one ~9 min build + 4 loads, ~20–25 min; plus 2 loads for the last-only revision. Stop on a bitwise failure with no in-budget fix.
- Cache protocol and archive: one fresh engine load per observation, preamble warms experts in both arms, no page-cache drops; the probe is passive. `run_i055.sh` writes per-observation files under `/home/trav/p100-research/artifacts/I055/fix/`, outside Git, with a checksum-verified workstation mirror in `Scream-P100-lab-artifacts/I055/` (`sha256sum -c SHA256SUMS`: 211/211 OK, 160 MiB). The stock comparison uses the I050 production control dumps; the same-toggle comparator reports reuse vs control.

## Results

Matrix: branch 8K and 32K, `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 FNX_CKPT_ALIGN_OLD=1` on both arms, shared 2,000 MiB conversation cache.

| Cell | Text reuse / control (stock) | cache_n | TTFT s reuse/control | prompt_ms reuse/control | Parked bytes | Resume vs control | vs stock cold read |
| --- | --- | --- | --- | --- | ---: | --- | --- |
| branch 8K | `1` / `1` (`1`) | 4,096 | 5.370 / 9.716 | 4,900.1 / 9,236.8 | 995,176,448 | **bitwise 12/12** | **bitwise** (max Δ 0, KL 0) |
| branch 32K | `447` / `447` (`447`) | 28,672 | 5.522 / 36.896 | 4,830.6 / 36,163.9 | 2,075,406,336 | **bitwise 12/12** | **bitwise** (max Δ 0, KL 0) |

- **Both depths are stock-transparent (max |Δlogit| 0, KL 0 at every step of both declared paths) and reuse-vs-control is bitwise 12/12; answers are `1`/`447`, `cache_n` is exactly 4,096/28,672.** The last-only revision was not needed.
- **32K now fits the shared 2,000 MiB conversation cache:** parked bytes 2,075,406,336 versus the 2,097,152,000-byte budget (98.96%, a 20.7 MiB margin) and no eviction. That is −1,383,464,960 bytes (−40.0%) from I054's 3,458,871,296 with the every-4,096 set. The 8K park is unchanged at 995,176,448 (the 4,096 + 8,149 checkpoints). Restores are 60 ms (4,096) and 113 ms (28,672); the post-restore held bytes are 345,866,240 / 691,732,480.
- Cost: the 8K/32K resumes still re-read 4,105/4,043 tokens (TTFT 5.37/5.52 s) and remain 1.81×/6.68× faster than the same-arm full reads (9.72/36.90 s). The 32K control is 36.90 s versus the stock 31.28 s; with the shared cache this slowdown is the aligned segmentation itself (more prompt segments and forced prompt chunks), not the 6,000 MiB cache that I054 tentatively blamed. The same-arm guardrail holds.
- The 20.7 MiB margin is thin: a longer conversation or an extra retained checkpoint could evict the 32K conversation. The last-only variant (`FNX_CKPT_ALIGN_OLD=0`) would drop one state (~0.30 GB) and leave ~0.32 GB headroom at the cost of the older branch-divergence checkpoint; it was not run because the last+older set met the gate.

Attempts and exclusions: all four observations are valid; no retry, and the optional last-only revision was not triggered. The only profile deviation is the aligned toggles; the conversation cache is the shared 2,000 MiB at both depths (no `--cache-mib`). Not run: rollback/eviction with the toggles, 128K depth, restart persistence, corrupt/partial checkpoints, compaction, and S1/S3 quality checks (the cold read is bitwise with stock at both depths).

Decision:

- **I055 passes the predeclared gate.** Keeping only the last aligned boundary plus one older preserves I054's stock-bitwise resume at 8K/32K and brings the 32K parked set under the shared 2,000 MiB budget with no eviction.
- **Usable S4 gate (unchanged):** `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1` with the I054 force-prompt rule; resume 4,096/28,672; verify bitwise logits against the stock cold read. The aligned mode is a correctness mode (5.37/5.52 s), not the fast production path.
- **Deployment note:** the 32K margin is 1.0% of the budget; if the profile is pushed closer (longer contexts, more checkpoints), either use `FNX_CKPT_ALIGN_OLD=0` at 32K or raise the cache. The 8K set has ample headroom.
- **Follow-up I056:** adaptive aligned retention / last-only headroom at 32K. **I052:** 128K depth with the larger cache. **I053:** restart persistence, corrupt/partial fallback, compaction.
- Limitations: branch only, one observation per cell, 8K/32K on one host/model; no rollback/evict or 128K evidence; the 32K control's aligned-segmentation slowdown is not a stock timing baseline.
- **Correction (I058-r01):** the `conversation cache: parked … bytes=` line was a transient double count of the live checkpoint copies; the exact conversation bytes at 32K with the older are **1,319 MiB**. The eviction budget also charges the live lane's state (~660 MiB), so the **effective** 2,000 MiB occupancy is ~1,979 MiB (98.96%) — the margin in this record was real at the effective level; the last-only effective is ~1,814 MiB (90.7%). The conversation-only 65.9% from I057 is not the budget occupancy.

### I056-r01 — adaptive aligned retention / last-only headroom at 32K

- Task/status/operator/window: I056 / **passed: last-only restores a 17.5% 32K budget margin and stays stock-bitwise; the older checkpoint is worth 9.09 s on a branch between the aligned boundaries** / omp agent, 2026-12-02 06:55–07:35 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every arm. Specs predeclaration `1bcf69aa`; engine `codex/p100-exp/i055-min-aligned-checkpoints` at `302c6bce` / binary `99165ae8…` (runtime toggle, no build), harness `2a198ba4` on `codex/p100-exp/e040-context-cache`.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this predeclaration); no new build — the I055 engine `codex/p100-exp/i055-min-aligned-checkpoints` at `302c6bce` / binary `99165ae8…` with the runtime `FNX_CKPT_ALIGN_OLD` toggle; learned placement `8ebee633…` + `FNX_EXPERT_DYN_GIB=15`; shared 2,000 MiB conversation cache. Control = the same-toggle cold read for each cell; the normal 32K last-only cell also compares against the stock I050 cold read.
- Why: I055's last+older 32K set parks at 98.96% of the 2,000 MiB budget (20.7 MiB margin). The older aligned checkpoint extends the aligned resume coverage from the `FNX_CKPT_EVERY=16,384` point to 24,576, but costs one state (~0.30 GB). I056 measures the last-only configuration's headroom and quantifies the older checkpoint's value on a branch that diverges between the two aligned checkpoints.
- Cells: (1) **last32**: normal 32K branch, `FNX_CKPT_ALIGN_OLD=0`, reuse+control (2 loads; expected `cache_n` 28,672; stock-bitwise; parked bytes expected ~1.78 GB, ≥5% margin). (2) **br-outer**: a branch prompt that shares 26,094 tokens with the 32K base (system + the first 87,500 corpus chars + `BASE_ASK`), `FNX_CKPT_ALIGN_OLD=1`, reuse+control (2 loads; expected `cache_n` 24,576). (3) **br-last**: the same branch prompt with `FNX_CKPT_ALIGN_OLD=0` (2 loads; expected fallback `cache_n` 16,384 from the `FNX_CKPT_EVERY` aligned checkpoint). The base prompt is the full 105,690-char corpus; the branch prompt's common prefix is 26,094 tokens by the pinned tokenizer (`enable_thinking=false`), between the 24,576 and 28,672 aligned boundaries.
- Gate: reuse vs control bitwise in all three cells (I050's 2 paths × 6 steps), normal last-only **stock-bitwise** vs the I050 control; 32K last-only parked bytes ≤ 95% of 2,000 MiB (≥5% margin); branch cells bitwise and no eviction, with the fallback position and the older checkpoint's re-read/TTFT saving recorded; TTFT below the cold read.
- Budget and archive: 6 loads, ~30 min, no build. `run_i056.sh` writes per-observation files under `/home/trav/p100-research/artifacts/I056/{last32,br-outer,br-last}/`, outside Git, with a checksum-verified workstation mirror in `Scream-P100-lab-artifacts/I056/` (`sha256sum -c SHA256SUMS`: 289/289 OK, 217 MiB). The stock comparison applies only to the normal 32K last-only cell; the branch cells use their own cold controls (different prompt). A branch whose shared prefix is below 16,384 has no aligned checkpoint and falls back to the full read; that case is derived from the selection logic and recorded, not separately run.

## Results

| Cell | Text reuse/control | cache_n | TTFT s reuse/control | prompt_ms reuse/control | Parked bytes | Resume vs control | Notes |
| --- | --- | --- | --- | --- | ---: | --- | --- |
| last32 (normal 32K, OLD=0) | `447` / `447` | 28,672 | 5.502 / 36.798 | 4,818.0 / 36,072.5 | 1,729,540,096 | **bitwise 12/12** | **stock-bitwise** (max Δ 0) |
| br-outer (26,094-prefix branch, OLD=1) | `V redu.` / `V redu.` | 24,576 | 3.084 / 29.942 | 2,426.9 / 29,300.3 | 2,075,406,336 | **bitwise 12/12** | 1,538 read |
| br-last (same branch, OLD=0) | `V redu.` / `V redu.` | 16,384 | 12.172 / 29.864 | 11,513.3 / 29,224.7 | 1,729,540,096 | **bitwise 12/12** | fallback to `FNX_CKPT_EVERY`; 9,730 read |

- **Last-only normal 32K is stock-bitwise and restores the margin:** parked bytes 1,729,540,096 versus the 2,097,152,000 budget = **82.47%, a 17.5% margin** (367,611,904 B) and no eviction, down from I055's 98.96%/20.7 MiB. Reuse vs control is bitwise 12/12, answer `447`, `cache_n` 28,672, stock comparison max Δ 0. TTFT 5.502 vs full 36.798 s; restore 109 ms.
- **The branch between the aligned boundaries measures the older checkpoint's value:** with the older state (br-outer), the 26,094-token prefix resumes at 24,576 and reads 1,538 tokens (TTFT 3.084 s); with last-only (br-last), it falls back to the 16,384 `FNX_CKPT_EVERY` checkpoint and reads 9,730 tokens (TTFT 12.172 s). Both are **bitwise with their own cold reads** (12/12; answers `V redu.`; cold read 29.9 s). The older state thus costs **345,866,240 B** and saves **9.089 s** (prompt_ms 11,513.3 → 2,426.9) on this branch, by reusing 8,192 more tokens.
- Both branch cells park the full 32K base at the same bytes as the corresponding normal arm (2,075,406,336 with the older, 1,729,540,096 without); restores 104/119 ms; post-restore held 691,732,480/518,799,360. The branch control prompt is 26,114 tokens; the measured prompt's common prefix is 26,094 tokens.
- A branch whose shared prefix is below 16,384 has no aligned checkpoint: `usable` returns no aligned candidate and the request falls back to a full read (`cache_n` 0, bitwise but no reuse). That case is derived from the selection logic and not separately run.

Attempts and exclusions: all six matrix observations are valid; no retry. The `tee` for the first arm of each new matrix root failed because the root directory did not exist when `tee` opened it (same harness behavior as I051); the per-observation `result.json`, `server.log`, `engine.log`, `telemetry.csv` and probe dumps are intact. No profile deviations beyond the aligned toggles and the shared 2,000 MiB cache. Not run: the below-16,384 fallback cell, rollback/eviction with the branch prompt, 128K depth, restart persistence, corrupt/partial checkpoints, compaction, and S1/S3 quality.

Decision:

- **I056 passes the predeclared gate.** Last-only at 32K preserves the stock-bitwise resume and gives a 17.5% budget margin; the last+older set remains the choice when the cache budget allows it, and the measured branch quantifies its benefit.
- **Retention policy:** under the shared 2,000 MiB cache, use `FNX_CKPT_ALIGN_OLD=0` at 32K (last-only; 17.5% margin). If the profile raises the conversation cache (or the held-byte projection leaves ≥5% margin), keep the older state: it buys the aligned resume for prefixes between 16,384 and 24,576 at a cost of 0.322 GiB, saving 9.09 s on the measured 26K branch. At 8K the older is moot (the last aligned boundary is 4,096) and the 8K set has ample headroom.
- **Usable S4 gate (unchanged):** aligned resume with `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1` (and the I054 force-prompt rule); the retention toggle changes only the memory/coverage tradeoff. Verify bitwise against the cold read; the last-only fallback to `FNX_CKPT_EVERY` is bitwise too.
- **Follow-up I057:** implement budget-aware retention (choose the older state from the projected held bytes/margin) and test both budgets; **I052:** 128K depth with the larger cache; **I053:** restart persistence, corrupt/partial fallback, compaction.
- Limitations: branch only, one observation per cell, 32K on one host/model; the branch prompt is a fixture construction; no rollback/evict or 128K evidence; the <16,384 full-read fallback is derived, not measured.
- **Correction (I058-r01):** the `parked … bytes=` figures are transient double counts. The exact conversation bytes are 1,319 MiB with the older and 1,154 MiB last-only; the eviction budget adds the live lane's state (~660 MiB), so the **effective** 2,000 MiB occupancy is ~1,979 MiB with the older (98.96%) and ~1,814 MiB last-only (90.7%, a 9.3% margin). The 9.09 s branch value stands; the 82.47% line is only the transient log, and the effective last-only margin is 9.3%, not 17.5%.

### I057-r01 — budget-aware aligned retention

- Task/status/operator/window: I057 / **partial pass: the keep path at 2,000/3,000 MiB is exact, eviction-free and bitwise; the 1,300 MiB drop revision evicted the base, so the below-budget path is inconclusive** / omp agent, 2026-12-02 09:04–09:44 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every arm. Specs predeclaration `0d85d610`; engine `codex/p100-exp/i057-adaptive-retention` at `8198c0d4` (exact `c.kv->total()` projection; binary `d32a1079…`), first build `7a0138f9`/`f90beafb…` retained as `attempt1-adapt2g`; harness `080ea035` on `codex/p100-exp/e040-context-cache`.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this predeclaration); engine branch `codex/p100-exp/i057-adaptive-retention` at `7a0138f9` from I055's `302c6bce`, one build; learned placement `8ebee633…` + `FNX_EXPERT_DYN_GIB=15`; I055/I056 harness (`i050_matrix.py --branch-chars/--scenario branch_trunc`, `i050_compare.py`, `i051_stock.py`). Candidate = `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 FNX_CKPT_ALIGN_ADAPT=1 FNX_CKPT_ALIGN_MARGIN=5`: the read still creates the older aligned checkpoint, and `park_live_` keeps it only when the projected parked bytes (full state + all checkpoints) are within the budget less the 5% margin; otherwise it prunes the older checkpoint and keeps the last aligned, message and `FNX_CKPT_EVERY` ones.
- Why: I056 showed the fixed toggle has no middle ground: last+older fits 2,000 MiB at 98.96% (fragile) while the older saves 9.09 s on a 26,094-token branch; last-only is 82.47% but loses that coverage. The adaptive policy selects by the projection so the same profile makes the right choice for the budget it is given.
- Cells: (1) **adapt2g**: normal 32K branch at the shared 2,000 MiB, expected retention *drop* → parked 1,729,540,096 B (82.47%), cache_n 28,672, stock-bitwise. (2) **adapt3g**: normal 32K at a declared 3,000 MiB cache, expected *keep* → 2,075,406,336 B (65.9%), cache_n 28,672, stock-bitwise. (3) **adapt3g-br**: the 26,094-token branch at 3,000 MiB, expected *keep* and resume at 24,576 (1,538 read, ~3.08 s), bitwise with its cold read. Each cell is reuse+control (2 loads); 6 loads.
- Gate: reuse vs control bitwise in all cells; normal cells stock-bitwise vs the I050 control; no eviction; the 2,000 MiB cell's parked bytes ≤95% of the budget (≥5% margin); the 3,000 MiB branch resumes at 24,576 and is bitwise; the retention log records kept/dropped and the projected MiB/budget. The last-only fallback to the 16,384 `FNX_CKPT_EVERY` checkpoint remains available when the older is dropped; I056 measured it bitwise.
- Budget and archive: one ~9 min build + 6 loads, ~35 min. `run_i057.sh` writes per-observation files under `/home/trav/p100-research/artifacts/I057/{adapt2g,adapt3g,adapt3g-br}/`, outside Git, with a checksum-verified workstation mirror in `Scream-P100-lab-artifacts/I057/` (`sha256sum -c SHA256SUMS`: 516/516 OK, 389 MiB). The stock comparison covers the normal cells; the branch cell uses its own cold control. The 2,000 MiB branch cell is not rerun (I056's br-last already measured the 16,384 fallback).

## Results

| Cell | Budget MiB | Retention log (exact projection) | Text reuse/control | cache_n | TTFT s reuse/control | Resume vs control | vs stock |
| --- | ---: | --- | --- | --- | --- | --- | --- |
| adapt2g | 2,000 | kept older, **1,319 MiB** | `447` / `447` | 28,672 | 5.526 / 36.892 | **bitwise 12/12** | **bitwise** |
| adapt3g | 3,000 | kept older, **1,319 MiB** | `447` / `447` | 28,672 | 5.523 / 36.896 | **bitwise 12/12** | **bitwise** |
| adapt3g-br | 3,000 | kept older, 1,319 MiB | `V redu.` / `V redu.` | 24,576 | 3.081 / 29.957 | **bitwise 12/12** | — (own control) |
| adapt13g (revision) | 1,300 | kept older, 1,154 MiB, then **evicted 32,670** | `447` / `447` | 28,672 (live) | 5.575 / 36.899 | bitwise 12/12 | bitwise |

- **The keep path passes at the production budgets.** At 2,000/3,000 MiB the exact projection (saved state + every checkpoint) is **1,319 MiB**, so the policy keeps the older checkpoint; the cache does not evict, the normal cells are bitwise against their cold reads and the stock I050 control (max Δ 0), and the 3,000 MiB branch resumes at 24,576 (1,538 read, 3.081 s) bitwise. `cache_n` 28,672; answers `447`/`V redu.`.
- **The 1,300 MiB drop revision fails the no-eviction gate.** The retention log says kept at 1,154 MiB of 1,300, but the base conversation is evicted (`evicted 32670`): the branch1 request falls back to a full 32,716-token read (36.859 s, `cache_n` 0) and the measured request reuses the live branch1 checkpoint at 28,672 (5.575 s). The measured is still bitwise, but the base restore is lost. The eviction uses the transient held-bytes accounting (the `parked … bytes=` value, 1,729 MiB here), which double-counts the live checkpoint copies; the exact conversation is 1,154 MiB and fits. This is an eviction-accounting defect, not a retention-decision error; the below-budget drop path is unresolved and needs its own fix (I058).
- **Correction (I058-r01):** the `conversation cache: parked … bytes=` line is a transient double count of the live checkpoint copies. The exact conversation bytes are **1,319 MiB with the older** and 1,154 MiB last-only. The eviction budget adds the live lane's state (~660 MiB), so the **effective** 2,000 MiB occupancy is ~1,979 MiB with the older (98.96%) and ~1,814 MiB last-only (90.7%, a 9.3% margin). The "65.9%/34.1%" figures in the I057 result were conversation-only; the original I055 98.96% was the effective occupancy. The adaptive drop path is unreachable at 32K (its conversation threshold <1,388 MiB is below the effective last-only minimum ~1,814 MiB); the static last-only is the margin mode. The 9.09 s branch value is unchanged.
- The first build (`7a0138f9`/`f90beafb`) used `Engine::state_bytes(true)` and projected 1,320 MiB (within 1 MiB of the exact 1,319) — the projection was already essentially correct; the transient `parked` log was the misleading figure. The exact-`c.kv` build is retained as the measured engine; the first build's 2,000 MiB cell is `attempt1-adapt2g` (valid, same keep decision).

Attempts and exclusions: the fixed matrix has 4 cells / 8 observations, all valid and bitwise; the first build's 2,000 MiB cell and the aborted 3,000 MiB attempt are retained under `attempt1-*` and `schedule-attempt1.log`. The 1,300 MiB revision was added after the exact projection showed the predeclared 2,000 MiB "drop" expectation was based on the transient overcount. No arm was retried for parity. Not run: a budget below the exact working set (e.g. 1,100 MiB) where the retention decision itself must drop the older, rollback/eviction cells, 128K depth, restart persistence, corrupt/partial checkpoints, compaction, S1/S3 quality.

Decision:

- **I057-r01 is a partial pass.** The adaptive policy makes the correct keep decision at the production 2,000/3,000 MiB budgets with an exact 1,319 MiB projection, no eviction, bitwise parity and stock transparency; the branch coverage (24,576) is retained. The below-budget drop path is **inconclusive**: the 1,300 MiB revision evicts the base because the eviction accounting still uses the transient double-counted held bytes, even though the exact retained set (1,154 MiB) fits.
- **Policy:** keep the older aligned checkpoint at the production budgets; the exact 2,000 MiB margin is 34%. Do not size the cache from the transient `parked … bytes=` line.
- **Follow-ups:** **I058** fix the held-bytes/eviction accounting (exclude the live checkpoint copies or evict after clearing `live_`) and test the drop path at a budget below the exact working set (e.g. 1,100 MiB) plus the branch fallback; **I052** 128K depth; **I053** restart persistence and corrupt/partial fallback.
- Limitations: branch only, one observation per cell, 32K/26,094 on one host/model; the below-budget drop path and the older's exact cost are unresolved; no rollback/evict or 128K evidence.

### I058-r01 — fix the park/eviction held-bytes double count

- Task/status/operator/window: I058 / **accounting fix passed; the 1,300/1,250 MiB drop gate failed on capacity — the live lane's state is also charged, so the adaptive retention cannot create margin at 32K** / omp agent, 2026-12-02 10:10–10:32 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every arm. Specs predeclaration `70613684`; engine `codex/p100-exp/i058-held-bytes` at `06845f0b` (binary `1fbbe03d…`), harness `1f407dc3` on `codex/p100-exp/e040-context-cache`.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this predeclaration); engine branch `codex/p100-exp/i058-held-bytes` at `06845f0b` from I057's `8198c0d4`, one build; learned placement `8ebee633…` + `FNX_EXPERT_DYN_GIB=15`; I055–I057 harness. The only change is `Session::bytes_held()`: a parked `Conv` shares its checkpoint `State` pointers with `live_` until the caller replaces/clears it (`c.ckpts = live_.ckpts`), so the old sum counted those states in both owners; the new sum deduplicates by `State` pointer. The parked-bytes log and every `evict` budget check then use the exact held bytes. No arithmetic or default-path change.
- Why: I057's 1,300 MiB revision logged a 1,154 MiB retained set but evicted the base; the eviction used the transient double-counted held bytes (1,729 MiB), and branch1 fell back to a full read. The fix should retain the base at 1,300 MiB and let the retention policy drop the older checkpoint.
- Cells: (1) **b13g**: normal 32K branch at 1,300 MiB, adaptive toggles; the exact 1,319 MiB with the older exceeds the 95% limit (1,235 MiB), so the policy drops the older; expected no eviction, exact last-only parked bytes, cache_n 28,672, bitwise/stock-bitwise. (2) **b12g**: the same at 1,250 MiB; same drop, expected no eviction if the last-only exact fits (95% limit 1,187.5; the I057 exact retained set is 1,154); record the exact and margin. (3) **b12g-br**: the 26,094-token branch at 1,250 MiB; the older is dropped, so the branch falls back to the 16,384 `FNX_CKPT_EVERY` checkpoint (cache_n 16,384, 9,730 read), bitwise with its cold read. Reuse+control each; 6 loads. The idea's 1,100 MiB is below the exact last-only ~1,154, so it would not retain the base and is not a meaningful drop test; 1,250 is the below-with-older budget that still holds the last-only.
- Gate: the `parked … bytes=` line equals the exact retained bytes; no eviction in all cells; reuse vs control bitwise; normal cells stock-bitwise; the drop log records the older drop and the exact post-drop bytes; the branch resumes at 16,384 and is bitwise; the exact post-drop bytes ≤ the budget (and the 5% margin where the policy can satisfy it).
- Budget and archive: one ~9 min build + 6 loads, ~35 min. `run_i058.sh` writes per-observation files under `/home/trav/p100-research/artifacts/I058/{b13g,b12g,b12g-br}/`, outside Git, with a checksum-verified workstation mirror in `Scream-P100-lab-artifacts/I058/` (`sha256sum -c SHA256SUMS`: 304/304 OK, 229 MiB). The 2,000/3,000 keep cells from I057 are not rerun; the fix only changes the accounting, and their exact 1,319 MiB conversation / ~1,979 MiB effective is already recorded there.

## Results

| Cell | Budget MiB | Exact parked log | Text reuse/control | cache_n | TTFT s reuse/control | Resume vs control | vs stock |
| --- | ---: | ---: | --- | --- | --- | --- | --- |
| b13g | 1,300 | 1,210,740,736 B (1,154.6 MiB) | `447` / `447` | 28,672 (live) | 5.590 / 36.862 | **bitwise 12/12** | **bitwise** |
| b12g | 1,250 | 1,210,740,736 B | `447` / `447` | 28,672 (live) | 5.608 / 36.881 | **bitwise 12/12** | **bitwise** |
| b12g-br | 1,250 | 1,210,740,736 B | `V redu.` / `V redu.` | 0 / 0 | 29.949 / 29.978 | bitwise (both full reads) | — |

- **The accounting fix is verified:** the deduplicated `parked … bytes=` is now the exact conversation state (1,210,740,736 B at these budgets; the old line was the 1,729 MiB double count). The normal cells remain bitwise and stock-bitwise; the branch full read matches its control.
- **The drop gate still fails, for capacity rather than accounting.** In all three cells the base is evicted (`evicted 32670`); branch1 reads cold (36.9 s, `cache_n` 0) and the measured request reuses only the live branch1 checkout at 28,672. In the branch cell the base is gone before the measured request, so the 16,384 fallback is never exercised: the reuse `cache_n` is 0 (invalid) and both arms are full 26,114-token reads (29.95/29.98 s).
- **The eviction budget charges the live lane too:** `evict` uses `bytes_held() + need`, and `need` is the live lane's state (~660 MiB for this profile), not just the parked conversation. The effective 32K occupancy is therefore the parked conversation **plus ~660 MiB**: 1,154 + 660 ≈ 1,814 MiB last-only and 1,319 + 660 ≈ 1,979 MiB with the older. 1,300/1,250 MiB are below even the last-only effective minimum, so dropping the older cannot make the base fit.
- **The adaptive retention cannot create margin at 32K.** Its drop threshold compares the conversation bytes (1,154/1,319) with 95% of the budget, so it would only drop below ~1,388 MiB — already below the ~1,814 MiB effective last-only minimum. At 2,000 MiB it keeps the older and the effective occupancy is ~1,979 MiB (98.96%); the static `FNX_CKPT_ALIGN_OLD=0` gives ~1,814 MiB (90.7%, a 9.3% margin). The 3,000 MiB keep cell is 1,979/3,000 ≈ 66%.

Corrections:

- **I055's 98.96% was the effective budget occupancy, not a transient overcount:** 1,319 MiB conversation + ~660 MiB live lane = ~1,979 MiB. The exact conversation is 1,319 MiB, but the cache budget is charged for both. The I057 "65.9%/34.1%" was conversation-only.
- **I056's 1,729,540,096/82.47% was the transient parked log;** the effective last-only occupancy is ~1,814 MiB (90.7% of 2,000, 9.3% margin), and the exact conversation is 1,154 MiB. The older's conversation cost is ~165 MiB; its effective cost is the same.
- **I057's adaptive drop path is unreachable for 32K:** the conversation threshold (<1,388 MiB) is below the effective last-only minimum (~1,814 MiB). The keep path at 2,000/3,000 remains the only adaptive mode that fits; the static last-only is the margin mode.

Attempts and exclusions: all six observations are valid except the branch reuse (`cache_n` 0, expected 16,384); it is retained as the capacity failure. The normal cells' measured requests reuse the live 28,672 checkpoint, not the evicted base; their bitwise/stock comparisons pass but do not demonstrate base retention. No arm was retried for parity. The 2,000/3,000 keep cells from I057 are not rerun. Not run: a budget where the drop is both triggered and effective (none exists at 32K under this profile — the lane charge dominates), the branch fallback at a budget that retains the base, rollback/eviction with the toggles, 128K, restart, corrupt/partial checkpoints, compaction, S1/S3 quality.

Decision:

- **I058 passes the accounting fix** (the parked log and `bytes_held` are exact; the dedup is correct) **but the adaptive drop path is not usable at 32K.** The 1,300/1,250 MiB cells fail no-eviction because the live lane's state is charged as well; the branch fallback is not reached. The useful configurations are the 2,000/3,000 MiB keep cells (effective 1,979 MiB, ~1%/34% margin) or the static `FNX_CKPT_ALIGN_OLD=0` last-only at 2,000 (effective ~1,814 MiB, 9.3% margin).
- **Path paused.** The adaptive aligned-retention line (I055–I058) has reached a stable negative result for the margin goal: the live-lane charge, not the older checkpoint, sets the scale; no further adaptive work is proposed now. The usable aligned-resume modes are the I054 stock-transparent resume (with the retention choice static) and the I055/I057 policy data. I052 (128K) and I053 (restart) remain separate open items.
- Limitations: branch only, one observation per cell, 32K/26,094, one host/model; the ~660 MiB lane charge is inferred from the 1,979/1,814 effective figures and not independently logged; no rollback/evict or 128K evidence.

### B002-r01 — pinned best-measured control (I040 stack + I054/I058 resume)

- Task/status/operator/window: B002 / **passed** / omp agent, 2026-12-02 11:31–13:17 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every repeat.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `033182b` (predeclaration); control B001-r01 `1f4d1a0…` and I040-r01; S1 binary I034 `c0edbf9b8f6d8ea7bfc2b180d731795757385678a4cb2ea4e34663290c611d32` (worktree `/home/trav/p100-research/i034` at `380f77a`); S4 binary I058 `06845f0b` rebuilt as `ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f` (worktree `b002`); placement `expert-routes-e010.bin` `8ebee633…`, `FNX_EXPERT_DYN_GIB=15`, 2,000/3,000 MiB conversation cache; Strata v0.2.9 `c62d5e3…`; S1 harness `i034/bench/bench.py`; S4 harness `i050_matrix.py`/`i050_compare.py`/`i051_stock.py` at `1f407dc`.
- Preflight: `380f77a` (I034) is an ancestor of `06845f0b`, and `FNX_CKPT_ALIGN`, `FNX_RESUME_ALIGN` and `FNX_CKPT_ALIGN_OLD` exist. The S1 path is **not** unchanged: the unconditional I058 `Session::bytes_held()` dedup changes the conversation-cache eviction/retention that S1 exercises (I040 S1 parks 8 and evicts 4 conversations). Per the predeclaration fallback, S1 ran on `c0edbf9b` and S4 on the freshly built `06845f0b`; S1 on `06845f0b` is the unrun check.
- Stratum: IQ3_S 256K, two P100-PCIE-16GB, learned placement + DYN 15, exact routing, 2,000 MiB S1/normal cache and 3,000 MiB for the branch cell; S4 toggles `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1` with `FNX_CKPT_ALIGN_OLD=0` (normal) or `=1` (branch); `FNX_CKPT_ALIGN_ADAPT` unset (paused).
- Cells: S1 five fresh loads in default order (`fresh,edit,long,medium`) and the fixed greedy/stream/128-token probes; S4 normal 32K branch at 2,000 MiB last-only and the 26,094-token branch at 3,000 MiB with the older, each reuse + cold control.
- S1 results (median [min, max] over 5 loads; paired vs I040 D):

| Metric | B002 | vs I040 | B001 | vs B001 |
| --- | ---: | ---: | ---: | ---: |
| Fresh writing (tok/s) | 65.68 [65.53, 65.82] | +0.09% | 65.70 | −0.03% |
| Edit Python (tok/s) | 106.95 [106.70, 107.10] | +0.09% | 92.60 | +15.50% |
| Edit Markdown (tok/s) | 106.60 [106.60, 107.75] | −0.09% | 98.35 | +8.39% |
| Mean edit (tok/s) | 106.85 [106.70, 107.38] | 0.00% | 95.48 | +11.91% |
| Long read 38,862 tok (tok/s) | 1,042.80 [1,042.70, 1,043.30] | −0.31% | 1,021.30 | +2.11% |
| Write after read (tok/s) | 58.50 [58.30, 58.60] | −0.34% | 60.30 | −2.99% |
| Medium 36k read (tok/s) | 1,023.00 [1,022.00, 1,023.00] | −0.49% | 1,003.00 | +1.99% |

- S1 gates: greedy `17 × 23 = **391**`, streamed answer and 128-token text byte-identical across all five loads and to the I040 D candidate; loads 140–141 s; no parity exclusions.
- S4 results (`branch` 32K reuse vs cold control; the branch cell's control is a 26,114-token full read):

| Cell | Budget MiB | Exact parked | cache_n reuse/control | TTFT reuse/control s | Resume vs control | vs stock |
| --- | ---: | ---: | --- | --- | --- | --- |
| normal32k last-only | 2,000 | 1,210,740,736 B (1,154.6 MiB; 1,814.9 MiB effective, **9.25% margin**) | 28,672 / 0 | 5.5356 / 36.8165 | **bitwise 12/12** | **bitwise** |
| branch26k older | 3,000 | 1,383,673,856 B (1,319.6 MiB; 1,979.8 MiB effective) | 24,576 / 0 | 3.0689 / 29.9522 | **bitwise 12/12** | — |

- S4 gates: no eviction in either cell; the reuse/control logits are bitwise at all 12 steps (max Δ 0, KL 0); the normal cell's cold read is bitwise with the stock I050 control; the parked log is the exact deduplicated state. The branch exact is 0.57 MiB above I058's rounded 1,319 MiB projection; the log is authoritative.
- Decision: **passed.** The pinned control is the I040 stack (learned placement + DYN 15) with the B002 S1 throughput numbers on `c0edbf9b` and the I058 static aligned resume on `06845f0b`: 5.54 s vs 36.82 s at 32K (6.65×) and 3.07 s vs 29.95 s on the 26,094 branch (9.76×), stock-transparent and bitwise. S1 is within 0.5% of I040; B001 remains the historical reference. I060-r01 ran the unrun S1-on-`06845f0b` check and the rebuilt binary's S0/CTest (10/10): all five metrics stayed within 0.5% of the B002 medians, but three left the 5-load min–max, so the S1/S4 split is retained (I060-r01) and the I058 dedup is recorded as a cache-accounting change with the same evictions. I043-r01 then exercised the S4 binary in a 10-turn, 32,769-token agent session: parked resume cut the session 340.2 → 70.5 s (4.83×) with no eviction; a second 32K project evicted the first and returning cost 39.2 s, and the marker control failed the final-text/logit gate (I063). I064-r01 then raised the cache to 3,200/3,500 MiB: the second 32K project resumed at 32,768 in 3.14 s with bitwise logits, but both budgets still evicted (2/rep, 1/rep), so no default was claimed. I066-r01 extended to 4,500/5,000 MiB: 4,500 still evicted 1/rep; 5,000 was clean (0/3, return 3.100 s, bitwise), so the agent-session default is 5,000 MiB while the B002 control stays at 2,000. I067-r01 validated that profile on S1: all five metrics within 0.5% of the matched 2,000 arm, parity 6/6, switch cited clean; the 5,000 MiB agent profile is pinned (MemAvailable min 33,377 MiB) and the B002 control remains at 2,000. I065-r01 then tested base-read/turn-end checkpoint placement on a branch from `06845f0b`: A fixes turn 1 (6.74→1.93 s) but is not bitwise; A2 is bitwise for the resumed session (max 0, KL 0) but changes the base read's first-turn text; B passes the logit gate but misses the ≤1 s tail on 2/8 turns; the stock checkpoint path is kept and the B002 control is unchanged.
- Attempts/exclusions: S1 5/5 valid; S4 4/4 valid. The first S4 launch (`s4-attempt1-harnessfail`) stopped before a measurement because the arm log directory was not created; retained as a harness attempt, no data used.
- Limitations/unrun: S2/S3/S5/S6/S7, 128K and restart/corrupt checkpoints, rollback/eviction with the toggles, the paused I055–I058 adaptive drop cells and the B001 512K stratum.
- Evidence/archive: `/home/trav/p100-research/artifacts/B002/` on `p100-inference-server`: `preflight.txt`, `build.log`, `s1/repeat-01…05/{bench.json,commands.txt,profile.json,engine.log}`, `s1/summary-s1.{json,md}`, `s4/{normal32k,branch26k}/…/result.json` and trajectory dumps, `s4/summary-gate.{json,md}`, `s4/compare-*.log`; `s4-attempt1-harnessfail/` retained. Compact summary in this register.

### E030-r04 — byte-neutral hand schedule of the decode IQ3_S row kernel

- Task/status/operator/window: E030-r04 / **primary microbench gate passed; T=4/T=8 parity, the down guardrail and a clean engine A/B stay open; not promoted; E030 line closed 2026-12-03** / omp agent, 2026-12-02 12:29–14:54 UTC, `p100-inference-server`, exclusive engine use.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `033182b` (predeclaration); kernel control E030-r01 `ed08ef6` (GGUF arm) and B002-r01; candidate `codex/p100-exp/e030-row-schedule` at `37c9fee0` from `06845f0b`, engine build `build-sched` (`f34c1602…`); microbench control `1d753f9f…`, candidate `81c46280…` (the first all-TT candidate `be3bc713…` was revised to `TT <= 8`).
- Change: `engine/src/p100_moe_rows.cuh` adds `FNX_ROWS_SCHED` (default 0). For TY=21 and TT<=8, `k_moe_rows` splits each run's 12 shared-table loads and its 16 half2 FMAs into `iq3s_tables`/`iq3s_fma`, and pipelines the next run's table loads ahead of the current FMA chain. Same bytes, quantization, arithmetic and FMA order (`h` is not reset between the two 16-value halves); TY!=21 and TT>8 use the stock path. No layout, packing or quant change.
- Microbench: `engine/tools/e030_r04_micro.cu` on layer 17's real GGUF; gu IQ3_S N=640/K=2560 and down IQ4_NL N=2560/K=320; 160 experts; one job a distinct expert, 10T jobs; T=2/4/8/16; 11 samples of B launches; CUDA events; control and candidate built from the same source with `FNX_ROWS_SCHED=0/1`.
- Microbench gate|up (median ms; control / scheduled / delta):

| T | Control | Scheduled | Delta |
| ---: | ---: | ---: | ---: |
| 2 | 0.086335 | 0.083701 | **−3.05%** |
| 4 | 0.210894 | 0.173230 | **−17.86%** |
| 8 | 0.430541 | 0.377186 | **−12.39%** |
| 16 | 1.295991 | 1.296201 | +0.02% (stock path) |

- Parity: the gu T=16 dump is 6,553,600 bytes, sha256 `fc4bfac88ae17ebadb9f96d7e5d115c490f8d35034d55402d2df286448376402`, identical for control and candidate (FNV `431111d543fd5cdc`); no bit differs. The 112-byte/128-byte repack arms are not used.
- Registers/occupancy: control TT=4 88, TT=8 106, TT=16 139; scheduled TT=4 123 (microbench) / 104 (engine), TT=8 126, TT=16 139. With 256-thread blocks the scheduled TT=4/8 still fits 2 blocks/SM; the control TT=16 is 1 block/SM.
- Gate: gu T=4 −17.86% passes the ≥10% gate; T=8 −12.39%; T=2 −3.05%; T=16 is protected by the `TT <= 8` condition. The down stage of the microbench faulted with an illegal memory access in both binaries before timing, so the kernel-level down guardrail is unrun; the TY=20 path is byte-identical by construction (`if constexpr (TY == 21 && TT <= 8)`), and the engine S1 long read/write/medium cover the down path end-to-end.
- Engine arm: five alternating S1 pairs, control B002 `c0edbf9b` vs candidate `f34c1602` on the I040 profile. Mean edit **+0.38%** [−0.63, +0.59], 3/5 positive (control 106.675, candidate 107.175 tok/s); fresh −0.11% [−0.44, +0.17]; long read −0.02%; long write +0.00%; medium 36k −0.10%; greedy/stream/128-token parity 5/5. All guardrails within 3%; the primary is below the 5% promotion bar and inside the S1 spread.

| Metric | Control median [min, max] | Candidate median [min, max] | Paired median |
| --- | ---: | ---: | ---: |
| fresh | 65.70 [65.65, 65.87] | 65.58 [65.51, 65.88] | −0.11% |
| edit py | 106.85 [106.70, 107.20] | 106.95 [106.70, 107.20] | −0.05% |
| edit md | 106.65 [106.30, 107.80] | 107.60 [106.70, 107.65] | +0.38% |
| mean edit | 106.675 [106.55, 107.50] | 107.175 [106.825, 107.325] | +0.38% |
| long read | 1,043.6 [1,043.5, 1,044.6] | 1,043.6 [1,042.7, 1,044.0] | −0.02% |
| long write | 58.60 [58.30, 59.60] | 58.50 [58.40, 59.10] | +0.00% |
| medium 36k | 1,023 [1,021, 1,025] | 1,024 [1,022, 1,024] | −0.10% |

- Decision: **primary kernel gate passed (gu T=4 −17.86%); not promoted.** The byte-neutral schedule cuts the gu kernel 17.86% at T=4 and 12.39% at T=8; the T=4/T=8 parity and down guardrail remain unrun (review correction above), and the S1 mix does not exercise those windows, so there is no end-to-end gain: the fresh path is dominated by T=2 (−3.05% kernel) and the edit path's T=16 windows are deliberately left on the stock schedule (the all-TT revision regressed T=16 by 7.7% at 139 registers). The five-pair mean edit is +0.38%, inside the S1 spread and below 5%; retain the kernel result for a T=4/T=8-heavy workload or a TT=16 occupancy-preserving variant. I018 should not proceed as a standalone promotion; extend only together with the T=16 schedule or a workload that actually uses the scheduled windows. The down IQ4_NL kernel path is unmodified; the engine S1 read/write/medium guardrails are flat.
- **Correction (review, 2026-12-03).** Three evidence gaps change how far the result can be read. (1) **Parity is on the stock path.** `engine/tools/e030_r04_micro.cu` writes the output dump only at `T == 16` (`if (T == 16)`), and the schedule is guarded by `if constexpr (TY == 21 && TT <= 8)`; the compared T=16 outputs are therefore the unchanged path. The T=4/T=8 outputs (the changed path) were not dumped, so "bitwise output" is unverified for the schedule and the predeclared "bitwise-equal outputs on every sampled expert" gate is unrun at the gate's T=4. (2) **Down is unrun.** The microbench down stage faulted with an illegal memory access in both binaries before timing, so the declared down ≤3% guardrail has no measurement; `rb_dn`/packing in the harness is the likely cause. (3) **The engine A/B is confounded and does not exercise the schedule.** The control is `c0edbf9b` (I034) and the candidate is `f34c1602` (`06845f0b` + schedule); the I058 `bytes_held()` dedup is in that diff and B002's preflight records that it changes S1's conversation-cache eviction (8 parks / 4 evictions), so +0.38% includes that binary change. Separately, the measured S1 mix runs T=2 (fresh) and T=16 (edit, stock path), so the T=4/T=8 kernel wins are never timed end-to-end: "engine arm flat" is a null on the active path, not evidence that the kernel gain fails to translate. A clean A/B needs the schedule on `c0edbf9b` (or a `06845f0b` control without the schedule) plus a window that actually uses T=4/T=8.
- **Line decision (2026-12-03): E030 closed.** Neither continuation condition in the plan holds. (1) **No verified T=4/T=8 window.** The S1 mix is fresh T=2 and edit T=16, and the five-pair engine arm with the `TT <= 8` schedule is flat (+0.38% mean edit, inside the spread); I060-r01 bounds that arm's I058 confound at ≤0.34%, so the schedule's own contribution is at or below that scale — far from the 5% bar. S3 has no fixtures to search for a T=4/T=8-heavy workload. (2) **No TT=16 occupancy-preserving variant.** T=16 is the edit path's lookup-accelerated window on the stock 139-register, 1-block/SM schedule; the all-TT revision hit 139 registers and regressed T=16 by 7.7%, and ≤128 registers (2 blocks/SM at 256 threads) has no measured basis. The T=4/T=8 output parity and the down guardrail also remain unrun (the microbench down stage faults), so the existing schedule cannot be promoted as-is. I018 and I041 close with the line. Reopen only with (a) an S3 replay showing T=4/T=8 windows carry the workload, plus a passing down guardrail and T=4/T=8 parity, or (b) a TT=16 schedule measured at ≤128 registers with bitwise T=16 parity. The kernel result is retained for a future workload with those window shapes.
- Limitations: the microbench down stage faulted before timing (harness, both binaries); one host/model/placement; five pairs; the engine build's TT=4 register count is 104 versus 88 control (2 blocks/SM), the microbench's is 123.
- Evidence/archive: `/home/trav/p100-research/artifacts/E030/r04/`: `preflight.txt`, `bin/{e030_r04_ctl,e030_r04_sched}`, `micro/{ctl-run1,sched-tt8-run1}.{csv,log}`, `micro/*.gu.bin`, `engine-build.log`, `engine-build.sha256`, `engine/pair-01…05/{control,candidate}/{bench.json,commands.txt,profile.json,engine.log}`, `engine/summary.{json,md}`, `engine-run.log`; compact summary in this register.

### E100-r01 — S5 concurrency baseline at 1/2/4 clients

- Task/status/operator/window: E100-r01 / **baseline passed; 1.2× aggregate gate FAIL** / omp agent, 2026-12-02 14:54–15:40 UTC, `p100-inference-server`, exclusive engine use.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `033182b` (predeclaration); control B002-r01 binary `ebb8ad20…` (engine `06845f0b`) on the I040 profile; candidate none (server configuration and harness only; no engine change); Strata v0.2.9 `c62d5e3…`; harness `research/reproduction/E100/s5.py`.
- Harness: 1/2/4 independent sessions; client 0 uses the same fixed prompt in every cell (the parity control), clients 1–3 use different corpus offsets and system markers (no shared prefix). Prompt 8,191 tokens, 128 greedy tokens max, `temperature=0`, `reasoning_effort=none`, streaming; all clients released by a barrier. TTFT is send-to-first-content token; completion is send-to-last token; decode is the server's `predicted_n/predicted_ms`. One fresh engine load per cell; five repetitions per cell with the client-count order alternating (1→2→4 / 4→2→1); S6 telemetry at 0.5 s.
- Results (median [min, max] over 5 reps; p95 is nearest-rank over pooled per-request samples):

| Clients | Aggregate tok/s | TTFT median / p95 s | Completion median / p95 s | Decode tok/s | Per-client completion spread | cache_n | Errors |
| ---: | --- | --- | --- | ---: | ---: | --- | ---: |
| 1 | 12.745 [12.700, 12.753] | 7.902 / 7.911 (n=5) | 10.038 / 10.073 (n=5) | 59.36 | 1.00× | 0 | 0 |
| 2 | 12.497 [12.491, 12.522] | 13.398 / 18.431 (n=10) | 15.530 / 20.483 (n=10) | 60.34 | 1.93× | 0 | 0 |
| 4 | 12.162 [12.123, 12.187] | 24.234 / 39.997 (n=20) | 26.426 / 42.157 (n=20) | 56.89 | 2.99× | 0 | 0 |

- Per-client completion medians (s): 1 client 10.04; 2 clients 20.47 / 10.63; 4 clients 31.31 / 10.79 / 21.55 / 32.26. Jain fairness on decode 1.000 / 0.999 / 0.998; the latencies are unfair because the server serializes the sessions. Power max 207.2 / 213.8 / 210.6 W, temperature max 47 / 50 / 55 °C, RAM free min 33,361 / 33,292 / 33,326 MiB; VRAM after load about 15.8 GiB a card (≈0.6 GiB free).
- Gates: no errors (0 of 15 cells); client-0 greedy text equals the 1-client control in both 2- and 4-client cells (2/2); every client's text is identical across its five repetitions (1 distinct each); `cache_n=0` for every request (no cross-client prefix reuse); one fresh engine load per cell; no page-cache drops.
- Decision: **1.2× gate FAIL — close E100 and deprioritize batching.** The 4-client aggregate is **0.954×** the 1-client value (12.162 vs 12.745 tok/s), not ≥1.2×: the batch-1 server serializes the sessions, so the total token rate is unchanged (slightly lower) while the per-client completion median rises to 2.6× and p95 to 42.2 s. There is no measured throughput headroom for admission/batching work on this path; do not start E100-r02 without a server/engine change that can actually overlap work.
- Limitations: one host/model/profile; five reps; p95 nearest-rank (the 1-client p95 is the maximum of 5 samples); client 0's TTFT in the 2/4 cells includes queue wait; no same-prompt/warm-cache cell, no 8-client cell, no S6 profiler beyond `nvidia-smi`; the per-client latency is a product tradeoff, not an aggregate win.
- Evidence/archive: `/home/trav/p100-research/artifacts/E100/r01/`: `preflight.txt`, `scripts/{s5.py,run_e100.sh,summarize_e100.py}`, `cell-{1,2,4}/rep-01…05/{result.json,profile.json,engine.log,server.log,telemetry.csv}`, `summary.{json,md}`, `e100-run.log`; compact summary in this register.

### I060-r01 — S1 on the I058 binary to close the B002 control split

- Task/status/operator/window: I060 / **gate FAIL on the B002 min–max clause; the ±0.5% clause and parity passed; split kept** / omp agent, 2026-12-03 05:18–05:54 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every repeat.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `0a3b061` (predeclaration); control B002-r01 S1 on the I034 binary `c0edbf9b8f6d8ea7bfc2b180d731795757385678a4cb2ea4e34663290c611d32` (`artifacts/B002/s1/repeat-01…05`); candidate the I058 engine `06845f0b` rebuilt as `ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f` (worktree `/home/trav/p100-research/b002`, B002's S4 binary); placement `expert-routes-e010.bin` `8ebee633…`, `FNX_EXPERT_DYN_GIB=15`, 2,000 MiB conversation cache; Strata v0.2.9 `c62d5e3…`; harness `bench.py` `88b6156f…` (identical file in both worktrees).
- Preflight: candidate sha256 `ebb8ad20…` matches; the worktree is at `06845f0b` with no source change; B002's S4 `commands.txt` records the same exe and sha for this binary; the arm's effective profile is normalized-equal to B002's S1/I040 profile (same `args`, `env`, vision; only exe/cwd/log/port differ); `nm` has no peer symbols and `ldd` no missing libraries; both GPUs 0 MiB and no engine process before the window.
- Cell: 3 fresh S1 loads in default order (`fresh,edit,long,medium` plus the fixed greedy/stream/128-token probes), one fresh engine load per repeat, ports 19840–19842, B002's arm script reused verbatim; no page-cache drops. S0 evidence from repeat-01 (start, health, load, probes, clean shutdown) plus a separate `STRATA_BUILD_TESTS=ON` tree for CTest.
- Results (median [min, max] over 3 loads; B002 = 5 loads):

| Metric | I060 | B002 | Delta | Inside B002 range | Within 0.5% |
| --- | ---: | ---: | ---: | --- | --- |
| Fresh writing (tok/s) | 65.82 [65.74, 65.84] | 65.68 [65.53, 65.82] | +0.21% | yes | yes |
| Mean edit (tok/s) | 106.95 [106.80, 107.35] | 106.85 [106.70, 107.38] | +0.09% | yes | yes |
| Long read 38,862 tok (tok/s) | 1,043.90 [1,043.10, 1,044.50] | 1,042.80 [1,042.70, 1,043.30] | +0.11% | **no** | yes |
| Write after read (tok/s) | 58.70 [58.10, 60.20] | 58.50 [58.30, 58.60] | +0.34% | **no** | yes |
| Medium 36k read (tok/s) | 1,024.0 [1,024, 1,025] | 1,023.0 [1,022, 1,023] | +0.10% | **no** | yes |

- Parity: greedy `17 × 23 = **391**`, the streamed answer and the 128-token text are 1 distinct text each and identical to B002 in 3/3 repeats.
- Conversation cache: parks and evictions are identical to B002 in every repeat (4 parks, 4 evictions, tokens 2450/2500/39061/65549, 0 restores); the dedup changes the logged held bytes. Park bytes: 385,323,008 / 773,681,152 / 2,084,581,376 / 2,075,615,232 (peak **1,988.0 MiB**) versus 558,256,128 / 946,614,272 / 2,603,380,736 / 2,940,280,832 on the control (peak 2,804.1 MiB). The last conversation holds **1,979.5 MiB of the 2,000 MiB budget (98.7%)**, the I058 1,979 figure; the control's logged 2,804 MiB was the double count, and the effective occupancy is unchanged in behavior (same evictions).
- S0/CTest: load 140 s in each repeat, `/health` `loaded:true`, greedy probe 391, clean SIGINT shutdown, both cards 0 MiB and no leftover processes after every repeat; CTest **10/10 passed** in 20.67 s (`split_cpu_exact_test` 18.59 s) on a test tree built with the pinned toolchain (nvcc 12.8, g++-13, cmake 3.28.3, ggml `3cf03257…`) and `STRATA_BUILD_TESTS=ON`. The measured binary was not rebuilt; B002's build log plus the sha check stand for the build.
- Decision: **gate FAIL as declared → keep the split.** All five metrics are within 0.5% of their B002 medians (+0.09…+0.34%) and parity is 3/3, but long read (median 1,043.90 vs control max 1,043.30), write (58.70 vs 58.60) and medium (1,024 vs 1,023) leave the 5-load min–max by 0.06–0.10%, so the predeclared conjunctive gate is not met. Per the predeclaration the S1 throughput control stays on `c0edbf9b`, and the recorded dedup effect is the cache accounting: same evictions, exact (lower) held bytes, 1,979.5 MiB effective occupancy at the 2,000 MiB budget. The split is now a conservative pin rather than an unexplained confound; a new throughput arm can compare against `c0edbf9b` with the dedup's ≤0.34% difference noted.
- Attempts/exclusions: S1 3/3 valid. One launch aborted before any measurement because the preflight's process check matched its own wrapper command line; fixed to `pgrep -ax strata-split-2` plus `[s]erve/server.py`, no arm data.
- Limitations/unrun: no page-cache control (as B002); 3 candidate loads against B002's 5-load range, so the range clause compares unequal sample counts; S2/S3/S5/S6/S7 not run; the I034 control was not re-measured in this window.
- Evidence/archive: `/home/trav/p100-research/artifacts/I060/`: `scripts/{run_s1.sh,b002_s1_arm.sh,analyze_i060.py,run_ctest.sh}`, `s1/{preflight.txt,profile-check.txt,repeat-01…03/{bench.json,bench.log,commands.txt,profile.json,engine.log,server.log,greedy.json,stream.json,parity.json,health.json,telemetry.csv}}`, `s1/summary-s1.{json,md}`, `ctest/{preflight.txt,configure.log,build-tests.log,ctest-list.log,ctest.log}`, `s1-run.log`; compact summary in this register.

### E090-r01 — S1 speculation and lookup screen on the B002 stack

- Task/status/operator/window: E090 / **screened; no serving-time lever reached +2 pp; runtime-lever screen closed** / omp agent, 2026-12-03 06:28–07:06 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every load.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `54b0b18` (predeclaration); control B002-r01 S1 on the I034 binary `c0edbf9b8f6d8ea7bfc2b180d731795757385678a4cb2ea4e34663290c611d32` with the I040 profile (`--spec 4 --lookup 15`, `FNX_DRAFT_MIN_P=0.7`, `FNX_ROUND_MS=27`, `FNX_DRAFT_ROW_MS=10`, `FNX_DRAFT_CALL_MS=1.5`, adaptive planner on); candidates the same binary and profile with one runtime switch changed per arm; Strata v0.2.9 `c62d5e3…`; harness `bench.py` `88b6156f…`.
- Why this cell first: the serving path already adapts the MTP chain (`FNX_DRAFT_ADAPT=1` picks 1..`--spec` every round from decayed acceptance and measured costs; `--spec` is bounded 1..15 and `--lookup` 0..15). A **no-speculation serving arm is not supported**: `Session::speculate=false` is reachable only from `engine/tools/batch_check.hpp`, so it needs an engine change and is out of scope here. GUIDE already reports edits drafted mostly by prompt lookup at ~95% acceptance (fresh 53–79%) and shorter lookup drafts (5/7/10) not helping, so lookup length is screened only at its ends.
- Arms (one change each, in order): A control; B `--spec 8`; C `--spec 15`; D `--lookup 0` (attribution: MTP only); E `FNX_MTP_EXPERTS=q4_0` (same VRAM, the Q4_0 draft experts); F `FNX_DRAFT_ADAPT=0` with `--spec 4` (fixed chain). C runs only if B gains ≥+1% mean edit or raises accepted tokens a round without an edit loss; F runs only if B/C point at chain length rather than draft quality.
- Arms run: A, B, D, E — one fresh load each, ports 19860/19861/19863/19864, all in one window. **C and F were skipped by their declared conditions:** B is flat (+0.07% mean edit) with identical acceptance (A 8,738 of 10,241 offered, 4.617 tokens/round; B 8,740 of 10,221, 4.621), so neither extra chain headroom nor a fixed chain is implicated. No retries; no page-cache drops.
- Cells: screening 1 fresh S1 load an arm (default order `fresh,edit,long,medium`, greedy/stream/128-token probes); confirmation 5 alternating pairs (AB/BA) for the best arm. Primary = mean of the S1 edit subtests (the copied-text proxy); secondary = accepted drafts / offered, rounds, tokens a round and lookup rounds from the engine's `drafts A of O, R rounds (L with lookup drafts)` line, plus fresh and write-after-read. Guardrails: fresh, long read, medium 36k and long write ≤3% regression; ≥5% primary improvement; byte-identical greedy/stream/128-token text (temperature 0; the full model verifies every draft, so no sampled-mode claim).
- Cache protocol: one fresh engine load per arm; no page-cache drops; same harness, ports and profile except the declared switch; per-request timing from the server and the engine log.
- Workload scope: S1 covers fresh writing and Python/Markdown edits; reasoning, JSON and patch workloads need S3 fixtures and are deferred to r02 if r01 reaches +5%. Sampled-mode equivalence (`FNX_DRAFT_SAMPLE`/`FNX_DRAFT_PEN`) is not claimed.
- Budget: 1 screening load an arm (~8–9 min each: 140 s load, ~4 min S1, shutdown) for six arms (~55 min) plus up to ten confirmation loads for one winner (~80 min); no retries beyond this.
- Expected: edits are lookup-dominated, so `--spec` changes mainly fresh/write; `--lookup 0` should cost edits heavily (attribution only); `q4_0` is expected near +1% fresh at IQ3_S (below the bar alone). If no arm reaches +2 pp, close the runtime-lever screen and reopen E090 only with an engine/policy change (serving no-spec control, draft-model quality or a copied-vs-new-code policy).
- Results (tok/s, one load an arm):

| Arm | fresh | edit py | edit md | mean edit | long read | long write | medium 36k |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A control | 65.73 | 106.60 | 107.65 | 107.12 | 1,044.7 | 58.50 | 1,024 |
| B `--spec 8` | 65.89 | 107.00 | 107.40 | 107.20 | 1,043.5 | 58.70 | 1,024 |
| D `--lookup 0` | 65.80 | 69.65 | 67.35 | 68.50 | 1,044.3 | 60.40 | 1,023 |
| E `q4_0` | 65.47 | 107.40 | 107.90 | 107.65 | 1,043.2 | 58.70 | 1,023 |

| Arm | Δ fresh | Δ mean edit | Δ long read | Δ long write | Δ medium | drafts accepted/offered | tokens/round | lookup rounds |
| --- | ---: | ---: | ---: | ---: | ---: | --- | ---: | ---: |
| A | — | — | — | — | — | 8,738/10,241 | 4.617 | 576 |
| B | +0.24% | +0.07% | −0.11% | +0.34% | 0.00% | 8,740/10,221 | 4.621 | 577 |
| D | +0.11% | **−36.06%** | −0.04% | +3.25% | −0.10% | 7,003/9,029 | 2.687 | 0 |
| E | −0.40% | +0.49% | −0.14% | +0.34% | −0.10% | 8,844/10,360 | 4.829 | 595 |

- Parity and protocol: greedy `17 × 23 = **391**`, streamed answer and 128-token text 1 distinct text each across all four arms; loads 141/140/141/135 s; `/health` loaded; clean shutdown; both cards 0 MiB and no engine leftover after every arm. The control binary is unchanged (sha verified), so there was no rebuild or CTest for this runtime-only screen; no page-cache drops.
- Decision: **no serving-time lever promoted; runtime-lever screen closed.** B (`--spec 8`) does not lengthen the effective chain: rounds and acceptance are identical (A 2,416/8,738-of-10,241 vs B 2,414/8,740-of-10,221), so the adaptive planner already runs at ≤4 and the `--spec 15` headroom and fixed-chain (F) arms cannot help. E (`q4_0`) raises acceptance to 4.829 tokens/round in 2,310 rounds but is throughput-flat (+0.49% mean edit, fresh −0.40%, guardrails inside 3%): draft quality is not the lever while the verify rows per round are unchanged. D is attribution only — removing lookup drafts costs edits **36.06%** (107.12 → 68.50 tok/s) and raises rounds 72% — with an unexplained one-load long-write gain (+3.25%, 60.4 vs 58.5). No arm reached the +2 pp screen, so **no confirmation pairs were run**; reopen E090 only with a phase-aware lookup policy (I062) or a serving no-spec control (engine change).
- Limitations/unrun: one load an arm, so ±2 pp is a screening filter and the D long-write gain is unconfirmed; no S2/S3/S6, JSON/patch/reasoning fixtures or sampled-mode check (the predeclaration deferred them); C and F not run by their declared conditions; one host/model.
- Evidence/archive: `/home/trav/p100-research/artifacts/E090/r01/`: `preflight.txt`, `scripts/{e090_arm.sh,arms.sh,run_arm.sh,run_pair.sh,analyze_e090.py}`, `screen/{A,B,D,E}/{bench.json,bench.log,commands.txt,profile.json,engine.log,server.log,greedy.json,stream.json,parity.json,health.json,telemetry.csv}`, `summary-screen.{json,md}`, `screen-ab.log`, `screen-de.log`; compact summary in this register.

### I043-r01 — multi-turn agent session replay with parking

- Task/status/operator/window: I043 / **performance measured (whole session 4.83× incl. base read; turns-only 9.10×; first-turn +17.1%); parity gate fails under the system marker; ≤1 s target missed** / omp agent, 2026-12-03 08:20–09:20 UTC, `p100-inference-server`, exclusive engine use.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `5e66788` (predeclaration); control B002-r01 S4 binary `ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f` (engine `06845f0b`, worktree `b002` at `380f77a`) on the I040 profile with full re-prefill; candidate the same binary/profile with `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 FNX_CKPT_ALIGN_OLD=0`, 2,000 MiB last-only; harness `research/reproduction/I043/` (`i043_session.py`, `analyze_i043.py`, `run_i043.sh`), built on the E040 fixed-corpus/park method and the Koda tool-loop form.
- Why: E040-r01 measured one follow-up after one 8K/32K base read (7.86/30.63 s → 0.48/0.55 s, restores 47/92 ms). A coding agent has many turns, tool results, edits, rollbacks and project switches; the 2,000 MiB cache holds one 32K conversation (~1,814 MiB effective, 9.25% margin), so a second project or a 128K context evicts and pays a full re-read.
- Workload: record one session once on the control binary, then replay it teacher-forced with the assistant turns and tool replies fixed (no tool execution timing). Use the S3 edit-in-agent form (read → edit → tool result → re-read → edit → final), 8–12 turns, base read ~32K tokens, fixed tool results. The full arm prepends an equal-length unique system marker per request so no prefix is reused (E040's method); the parked arm sends the real conversation and restores/reuses it.
- Recorded fixture: 10 turns; base prompt **32,769 tokens** (a 105,596-char Strata-docs corpus, so the aligned 32,768 boundary exists); fixed tool results; assistant turns recorded once on the control binary (transcript sha256 `2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b`). The full arm adds a 19-token unique system marker per request (32,788 on turn 0); the parked arm sends the recorded conversation.
- Cells: (1) single-project growing session, parked vs full, 3 reps each; (2) one divergent/rollback turn after the base read, measuring restore TTFT and parity; (3) project switch: park conversation 1, run a second 32K conversation, return to 1; record eviction, restore and the re-read cost. Optional 3,000 MiB older arm for cell 2. Same per-turn message bytes within an arm.
- Metrics: streaming TTFT per turn; evaluated/reused tokens per turn (server timings plus the engine `prompt N tokens = R reused + E read` line); total session wall time from turn 1 send to final token; restore/evict bytes and latency; `cache_n` per turn; final answer text and logits. Primary = per-turn TTFT and total task wall time; guardrails = first-turn/long-write speed, errors, and no eviction in the single-project cell.
- Gates: pinned fixture and fixed tool replies; per-turn request bytes identical within an arm; final greedy text parity between arms or a predeclared logit gate if the system marker shifts the distribution (E040's 8K caveat: max Δ 2.0/KL 0.066); no eviction in cell 1 at 2,000 MiB; every eviction in cell 3 recorded. Decision: if parked per-turn TTFT stays near the tail (≤1 s) and avoids re-reads, the resume path is validated for agent sessions; if evictions/re-reads dominate, prioritize I052 (128K), I053 (persistence) or a larger cache; if the engine is a minor share of session wall time, stop single-request optimization.
- Budget: 1–2 days harness (record the session, driver, analyzer) plus 2 arms × 3 reps × ~10 turns (~1–2 h timing) and the switch cell; no engine change.
- Cache protocol: one fresh engine load per observation; the base read warms experts in both arms; no global page-cache drops; PLE state reported as in B002.
- Expected: parked TTFT ~0.5–0.6 s per turn vs 8–30 s full depending on depth; no eviction in the single-project cell; the switch cell pays one full re-read (~30 s at 32K) unless the budget policy changes.
- Results, cell 1 (median of 3 fresh loads an arm; TTFT send→first delta):

| Turn | Full TTFT s | Park TTFT s | Park reuse `cache_n` | Park read tokens |
| ---: | ---: | ---: | ---: | ---: |
| 0 base | 31.23 | 36.56 | 0 | 32,769 |
| 1 | 31.77 | 6.74 | 28,672 | 4,168 |
| 2 | 33.93 | 2.73 | 32,768 | 145 |
| 3 | 33.08 | 1.97 | 32,768 | 576 |
| 4 | 33.15 | 2.00 | 32,768 | 692 |
| 5 | 33.36 | 2.16 | 32,768 | 1,173 |
| 6 | 33.45 | 2.24 | 32,768 | 1,298 |
| 7 | 33.47 | 2.25 | 32,768 | 1,351 |
| 8 | 33.55 | 2.33 | 32,768 | 1,418 |
| 9 | 33.68 | 2.51 | 32,768 | 1,529 |

- Session wall (turn 1 send to final token), median: **full 340.2 s [340.06, 340.62] vs park 70.5 s [70.53, 70.58] → 4.83×**. The three reps are identical in every turn (per-arm request SHA sets match; the recorded fixture is deterministic).
- Cache events: parked 1 park a rep (1,210,740,736 B, the exact I058 32K last-only state) and **no evictions**; no `restored` lines, because the server keeps the conversation on its lane and loads the aligned checkpoint there (that path is unlogged). Per-turn reuse is the server's `cache_n`, identical to the engine's `reused` count. The full arm's markers create a new conversation each turn: 27 parks and 24 evictions across the three reps, part of its full-re-prefill cost.
- Cell 2 (rollback/branch after turn 2): parked branch **3.10 s** (32,768 reuse, 165 read) vs full **34.39 s** (0 reuse, 32,952 read); final text parity **passes** (1/1).
- Cell 3 (project switch): parked conv1 base 36.58 s, turn 1 6.73 s; conv2 base 39.21 s, conv2 turn 3.22 s (32,768 reuse, 2,085 read); **conv1 return 39.19 s, `cache_n` 0, 32,913 read** — conv2 evicted conv1. Three evictions recorded (32,799 / 32,882 / 34,828 tokens); four parks (1,210,740,736 / 1,386,708,992 / 1,244,127,232 / 1,244,127,232 B). The full arm's corresponding requests are 31.2–34.1 s, all `cache_n` 0.
- Parity: cell 1 final greedy text differs in 3/3 reps; the final-turn logits differ (top-1 disagrees, max |Δ| 3.337, KL 0.174), above the predeclared E040 caveat (0.066) and the 0.05 gate → **parity FAIL under the unique-system-marker design**. Cell 2 passes on text; cell 3 fails. Intermediate turns are teacher-forced, so no output equivalence is claimed for them.
- Decision: **performance measured; single-project agent sessions are validated on wall time, not at the ≤1 s per-turn target.** Parked cuts the session 340.2 → 70.5 s (4.83×) and turns 2–9 from 33.1–33.9 s to 1.97–2.51 s (13–17×); turn 1 pays 6.74 s because the 32,768 checkpoint exists only after the first follow-up's read, and the base read itself is 36.6 s vs 31.2 s full (+17%, the known aligned-segmentation cost). The aligned last-only path leaves a 145–1,529-token tail per turn (2.0–2.5 s), which is why the predeclared ≤1 s target is missed; E040's 0.55 s figure came from the unaligned parked path. The 2,000 MiB cache holds exactly one 32K conversation: a second project evicts the first and returning costs a 39.2 s full re-read (`cache_n` 0), so multi-project agent work needs I052 (larger/128K cache), I053 (persistence) or a budget policy. The final-turn parity failure is a limitation of the marker control, not of the timing: an exact-prompt control needs the cache actually disabled (I063).
- **Correction (review, 2026-12-03).** The session-wall timer starts before turn 0 (`i043_session.py` sets `t_session` before `tr["turns"]`), so the 340.2 → 70.5 s (4.83×) includes the 31.23/36.56 s base read; **turns 1–9 only are 308.97 → 33.94 s (9.10×)**. The +17.1% base read (36.56 vs 31.23 s) is a first-turn guardrail regression for one-shot reads; scope the aligned toggles to multi-turn sessions. The parked wall is 51.9% base read (36.56 s), 35.4% follow-up tails (24.93 s) and ~12.8% residual generation/overhead (~9.0 s), so the next headroom is checkpoint placement, not prefill speed. Turn 1's 6.74 s is the missing 32,768 checkpoint at the base read's end (it reuses 28,672 and reads 4,168; the checkpoint is created during that read); turns 2–9 pay a 145–1,529-token tail because the last aligned checkpoint is 32,768 and the next is 36,864. The full arm's 19-token marker creates 27 parks/24 evictions across three reps, so the control is a no-reuse arm, not a stock arm; I063's prompt-identical control is needed for the parity claim. Follow-ups: I064 (3.2–3.5 GiB two-conversation switch cell) and I065 (base-read/turn-boundary checkpoints).
- Limitations/unrun: one session and corpus; cell 1 3 reps, cells 2/3 one observation; the optional 3,000 MiB older arm was not run (no later aligned checkpoint exists between 32,768 and 36,864, so it cannot help this session); no S2/S3 task scoring, no JSON/patch/reasoning variants; the marker adds 19 tokens a request; only the final turn is generated live (all earlier turns teacher-forced); one host/model.
- Evidence/archive: `/home/trav/p100-research/artifacts/I043/r01/`: `preflight.txt`, `scripts/{i043_session.py,analyze_i043.py,run_i043.sh}`, `record/{transcript.json,full/rep-00/{result.json,engine.log,profile.json,commands.txt}}`, `growing/{full,park}/rep-0{1,2,3}/`, `rollback/{full,park}/rep-01/`, `switch/{full,park}/rep-01/`, `summary.{json,md}`, `SHA256SUMS` (184 files, 94 MB); the transcript is not in Git.

### I064-r01 — two-conversation 32K cache budget

- Task/status/operator/window: I064 / **return objective passes at 3,200/3,500; zero-eviction gate fails at both; no default claimed** / omp agent, 2026-12-03 09:35–10:15 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every load.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this predeclaration); control B002-r01 S4 binary `ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f` (engine `06845f0b`) on the I040 profile at `--conversation-cache-mib 2000` with `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 FNX_CKPT_ALIGN_OLD=0` (last-only); candidates the same binary/profile at `--conversation-cache-mib 3200` and `3500`, all else equal. Harness `research/reproduction/I043/i043_session.py --cell switch --arm park --ckpt-old 0` with the I043 transcript (`artifacts/I043/r01/record/transcript.json`, sha256 `2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b`); no engine change.
- Why: I043-r01's switch cell evicted conv1 and paid a 39.19 s full re-read (`cache_n` 0). Each parked 32K state is 1,210,740,736 B (I058 exact) plus the ~660 MiB live lane; two need ~2,969 MiB, so 2,000 MiB cannot hold them while 3,200/3,500 should.
- Cells: (1) 2,000 MiB control switch cell, 3 reps; (2) 3,200 MiB, 3 reps; (3) 3,500 MiB, 3 reps. Each rep: conv1 base + turn 1, conv2 base + turn 2, conv1 return; one fresh engine load per rep.
- Metrics: evictions and parks per arm; exact held bytes; `cache_n` and read tokens on the return; return TTFT; conv2 turn TTFT; total switch wall; host `MemAvailable`/RSS; restore latency where logged. Primary = zero evictions and return TTFT; secondary = held bytes and host RAM.
- Gates: 3,200/3,500 keep both conversations parked with **no eviction** and the return resumes at 32,768 (`cache_n` 32,768, small read tail); the 2,000 control evicts as in I043 (sanity); return answer parity via the I042 logit gate (top-1 with near-tie, KL ≤0.05) or byte-identical text; no errors; record exact bytes and host RAM. If 3,200 evicts but 3,500 does not, the agent-profile default is 3,500; if both evict, the next step is I052/I053.
- Cache protocol: one fresh engine load per observation; the recorded I043 transcript (teacher-forced); no global page-cache drops; PLE state and `MemAvailable` reported.
- Expected: 2,000 evicts (39.2 s return); 3,200/3,500 hold both (~2,969 MiB of 3,200/3,500, 7%/15% margin) and the return resumes at 32,768 with a ~2 s tail; host RAM is 94 GiB so 3.5 GiB of cache is affordable.
- Budget: 3 arms × 3 reps, ~5 min a rep (140 s load + 5 requests), ~45–60 min; no engine change.
- Results (3 reps a budget; TTFT send→first delta):

| Budget MiB | Evictions (3 reps) | Return TTFT s | Return `cache_n` | Return read tok | Conv2 turn TTFT s | Switch wall s |
| ---: | ---: | ---: | --- | ---: | ---: | ---: |
| 2,000 | 9 (3/rep) | 39.16 [39.15, 39.19] | 0, 0, 0 | 32,913 | 3.21 | 127.5 |
| 3,200 | 6 (2/rep) | 3.15 [3.13, 3.16] | 32,768, 32,768, 32,768 | 145 | 3.19 | 91.4 |
| 3,500 | 3 (1/rep) | 3.14 [3.12, 3.15] | 32,768, 32,768, 32,768 | 145 | 3.14 | 91.4 |

- Exact bytes: parks a rep are 2,000 `1,210,740,736 / 1,386,708,992 / 1,244,127,232 / 1,244,127,232`; 3,200 `1,210,740,736 / 2,251,583,488 / 2,630,836,224 / 1,244,127,232`; 3,500 `1,210,740,736 / 2,251,583,488 / **3,495,710,720** / 2,142,388,224`. The 3,500 peak is **3,333.8 MiB = 95.2% of 3,500 (4.8% margin)**, not the 2,969 MiB/15% estimate: three states coexist at the peak (conv1, conv2 base, conv2 updated).
- Restores: 0 / 1 / 1 a rep; restore 102–126 ms at 3,200 and 101–113 ms at 3,500; the return resumes at **32,768 with a 145-token tail** in both. Evicted tokens: 2,000 `[32,799, 32,882, 34,828]` a rep; 3,200 `[32,799, 34,828]`; 3,500 `[32,799]`. The 3,500 residual evicts conv1's 32,799-token parked entry, yet the return still restores 32,768; the log has no per-entry identity, so the surviving state is not attributable from these lines.
- Host RAM: `MemAvailable` min 42,115 / 41,234 / 40,421 MiB; engine RSS max 55,315 / 56,174 / 56,998 MiB (3,500 costs +1.7 GiB RSS vs 2,000; host 94 GiB). No errors.
- Parity: the return text matches the 2,000 control in all reps; first-token logits are **bitwise** (top-1 agrees, max |Δ| 0, KL 0) for 3,200 and 3,500 vs 2,000, 3/3 each.
- Gates: 2,000 sanity PASS (evicts, 39.16 s); 3,200/3,500 **return-resume PASS** (32,768, 145-token tail, bitwise); **zero-eviction gate FAIL at both** (2/rep, 1/rep).
- Decision: **zero-eviction gate FAIL at both → no default claimed; I052/I053 take priority** per the predeclaration. The return objective is nevertheless met: 3.14–3.15 s vs 39.16 s and a 127.5 → 91.4 s switch wall, bitwise. 3,500 is the smallest tested budget that preserves the return with a single residual eviction; because that eviction still coexists with a successful 32,768 restore, it is likely a duplicate/obsolete entry, but identity is unlogged, so the agent-profile default remains 2,000 until I052/I053 or an entry-identity check. 3,200 is not eligible (two evictions/rep).
- **Review note (2026-12-03).** The peak is **3,333.8 MiB parked** at 3,500; the I058 live-lane charge (~660 MiB) is additive, so the effective peak is ~3,994 MiB and a 3,500 budget necessarily evicts. At 3,200 the logged peak park is 2,509 MiB (+660 = 3,169), yet two evictions, so the eviction `need` is larger than the parked peak or the log omits a state; identity is unlogged. A 4,000 MiB arm sits at ~99.9% of the effective peak and may still evict; **4,500 MiB is the first budget with ~11% headroom under the 660 MiB lane model, and 5,000 MiB is the safer first clean arm if the eviction `need` is closer to the full ~1.15 GiB state**. Test 4,500/5,000 before I052/I053; if a residual eviction persists, add an eviction-identity log. The return is bitwise against the 2,000 control in both arms (max |Δ| 0, KL 0), so the product objective is met; only the zero-eviction policy is open.
- Limitations/unrun: 3 reps, one 32K transcript; the eviction target is not logged; host RAM is `ps` RSS plus `/proc/meminfo` samples; no 128K, third-conversation or restart cells; the I064 harness copy adds `--host-ram` (the I043 archive keeps its original version); no S2/S3 scoring.
- Evidence/archive: `/home/trav/p100-research/artifacts/I064/r01/`: `preflight.txt`, `scripts/{i043_session.py,analyze_i064.py,run_i064.sh}`, `cache-{2000,3200,3500}/switch/park/rep-0{1,2,3}/{result.json,engine.log,profile.json,commands.txt,driver.log}`, `summary.{json,md}`, `matrix-run.log`, `SHA256SUMS` (117 files, 44 MB); compact summary in this register.

### I066-r01 — two-conversation 32K cache at 4,500/5,000 MiB

- Task/status/operator/window: I066 / **5,000 MiB clean (0 evictions); 4,500 still evicts; agent-session default 5,000** / omp agent, 2026-12-03 10:40–11:23 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every load.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `d588972` (predeclaration); control I064-r01's 3,500 MiB arm, re-measured in this window; candidates 4,500 and 5,000 MiB. Same binary `ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f` (engine `06845f0b`), I040 profile, `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 FNX_CKPT_ALIGN_OLD=0`; no engine change. Harness: the I064 artifact scripts (`artifacts/I064/r01/scripts/{i043_session.py,analyze_i064.py,run_i064.sh}`) with the I043 transcript (`artifacts/I043/r01/record/transcript.json`, sha256 `2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b`). The Git copy `research/reproduction/I064/` lacks `i043_session.py`; copy it from the artifact into th…
- Why: I064-r01's 3,500 MiB peak is 3,333.8 MiB parked; with the ~660 MiB live-lane charge the effective peak is ~3,994 MiB, so 3,500 necessarily evicts. 4,500 is the first budget with ~11% headroom (5,000 has ~20%, or ~10% if the eviction `need` is the full ~1.15 GiB state). The return already resumes at 32,768 bitwise; only the zero-eviction policy is open.
- Cells: 3,500 (matched control), 4,500 and 5,000 MiB, 3 reps each, interleaved across reps; each rep: conv1 base + turn 1, conv2 base + turn 2, conv1 return; one fresh engine load per rep.
- Metrics: evictions and parks per arm; exact held bytes and margin; return TTFT, `cache_n` and read tokens; conv2 turn TTFT; switch wall; host `MemAvailable`/RSS; restore latency where logged. Primary = zero evictions at 4,500/5,000; secondary = return TTFT and host RAM.
- Gates: 4,500 and 5,000 keep both conversations parked with **no eviction**, return resumes at 32,768 with a 145-token tail, and the return logits are bitwise against the 3,500 control (or the I042 logit gate: top-1 near-tie, KL ≤0.05); the 3,500 control evicts 1/rep (sanity); no errors; `MemAvailable` stays above 32 GiB; record exact bytes, margin and RSS. If 4,500 is clean, it is the default; if only 5,000 is clean, 5,000 is the default with its RSS recorded; if both evict, keep 2,000 and add an eviction-identity diagnostic (I067) before I052/I053.
- Cache protocol: one fresh engine load per observation; the recorded I043 transcript (teacher-forced); no global page-cache drops; PLE state and `MemAvailable` reported.
- Expected: 4,500/5,000 zero evictions; return ~3.1 s at 32,768 reuse and bitwise; engine RSS +0.5–1.5 GiB vs 3,500; host 94 GiB, so 5 GiB of cache is affordable.
- Budget: 3 arms × 3 reps, ~5 min a rep (140 s load + 5 requests), ~45–60 min; no engine change.
- Results (3 reps a budget; TTFT send→first delta):

| Budget MiB | Evictions (3 reps) | Return TTFT s | Return `cache_n` | Return read tok | Conv2 turn TTFT s | Switch wall s |
| ---: | ---: | ---: | --- | ---: | ---: | ---: |
| 3,500 | 3 (1/rep) | 3.124 [3.114, 3.152] | 32,768 | 145 | 3.148 | 91.3 |
| 4,500 | 3 (1/rep) | 3.138 [3.129, 3.141] | 32,768 | 145 | 3.135 | 91.3 |
| 5,000 | **0** | 3.100 [3.086, 3.117] | 32,768 | 145 | 3.151 | 91.3 |

- Bytes: 3,500 and 4,500 park `1,210,740,736 / 2,251,583,488 / 3,495,710,720 / 2,142,388,224` a rep; 5,000 `1,210,740,736 / 2,251,583,488 / 3,495,710,720 / **3,353,128,960**`. Peak parked 3,495,710,720 B = 3,333.8 MiB (66.7% of 5,000); after the return park, held 3,698,995,200 B = 3,527.5 MiB (70.6%); with the ~660 MiB live lane the effective peak is ~3,994 MiB (79.9%, **20.1% margin**). 4,500's ~11.2% effective margin still evicts, so the zero-eviction boundary lies above 4,500.
- Restores: 1/rep all budgets, 93–120 ms / 100–114 ms / 109–128 ms; the return resumes at 32,768 with a 145-token tail in every rep. Evicted tokens: 32,799 in every evicting rep (3,500 and 4,500); the entry identity is still unlogged, but the return restores bitwise.
- Host RAM: `MemAvailable` min 40,447 / 40,390 / 40,337 MiB; engine RSS max 56,998 / 56,998 / 56,999 MiB; all above the 32 GiB gate. No errors.
- Parity: return text matches the 3,500 control in all reps; first-token logits are **bitwise** (top-1 agrees, max |Δ| 0, KL 0) for 4,500 and 5,000 vs 3,500, 3/3 each.
- Gates: 3,500 sanity PASS (1 eviction/rep); 4,500 zero-eviction **FAIL**; 5,000 zero-eviction **PASS**; return, parity and RAM PASS everywhere.
- Decision: **agent-session default = 5,000 MiB.** It is the first tested clean budget: 0 evictions in 3/3, return 3.100 s with 32,768 reuse and a 145-token tail, bitwise logits, `MemAvailable` min 40,337 MiB, engine RSS max 56,999 MiB. 4,500 is not eligible (1 eviction/rep); its transient eviction need exceeds the 11.2% effective margin. The B002 control and the shared lab profile stay at 2,000 MiB; 5,000 is the agent-session recommendation, not a change to the control. An eviction-identity diagnostic is only needed if a lower default is desired.
- **Review note (2026-12-03).** Two clarifications. (1) The 20.1% margin is the pre-return effective peak (3,333.8 + 660 = 3,994 MiB); after the return park the held set is 3,527.5 MiB, and with the lane ~4,187.5 MiB = 83.7% of 5,000 (16.3% margin). 4,500's 6.9% margin from that state is still below the transient eviction need, so it evicts; the 5,000 decision stands. (2) 5,000 is an agent-session profile recommendation, not a validated served default: the B002 control and the shared lab profile stay at 2,000, and changing the serving profile should pin a 5,000 profile and re-run S1/S4 (the cache budget changes S1's park/evict count and expert warmth). Next: I065 (base-read/turn-boundary checkpoints) before I052/I053 unless 128K is the product target; the eviction-identity diagnostic is only needed if a lower default is desired.
- Limitations/unrun: one 32K transcript; 3 reps; eviction identity unlogged; host RAM from `ps` RSS + `/proc/meminfo`; no 128K, third-conversation or restart cells; no S2/S3 scoring.
- Evidence/archive: `/home/trav/p100-research/artifacts/I066/r01/`: `preflight.txt`, `scripts/{i043_session.py,run_i066.sh,analyze_i066.py}`, `cache-{3500,4500,5000}/switch/park/rep-0{1,2,3}/{result.json,engine.log,profile.json,commands.txt,driver.log}`, `summary.{json,md}`, `matrix-run.log`, `SHA256SUMS` (118 files, 44 MB); compact summary in this register. The Git copy is `research/reproduction/I066/`; the I043 archive keeps its recorded harness.

### I067-r01 — agent-session 5,000 MiB profile validation

- Task/status/operator/window: I067 / **S1 flat vs the matched 2,000 arm; switch clean; 5,000 MiB agent profile pinned** / omp agent, 2026-12-03 11:47–12:47 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every repeat.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` (this predeclaration); control a matched 2,000 MiB arm on binary `ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f` (engine `06845f0b`) with the I040 profile and agent toggles `FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 FNX_CKPT_ALIGN_OLD=0`; candidate the same binary/profile/toggles at `--conversation-cache-mib 5000`. B002-r01 S1 on `c0edbf9b` at 2,000 is the historical reference, not the control. No engine change.
- Why: I066-r01 showed 5,000 MiB is clean on the two-conversation switch cell (0 evictions, return 3.100 s, bitwise), but it is a profile recommendation, not a served default. The cache budget changes S1's park/evict count and expert warmth, so the 5,000 profile needs its own S1 comparison before it is adopted.
- Cells: (1) S1 on the 2,000 matched arm, 3 fresh loads; (2) S1 on 5,000, 3 fresh loads; (3) the I043 switch cell at 5,000, 3 reps (or cite I066-r01's 3 clean reps if the profile diff is identical). One fresh engine load per repeat; default S1 order (`fresh,edit,long,medium` plus the fixed greedy/stream/128-token probes).
- Metrics: the five S1 metrics (fresh, mean edit, long read, write, medium), park/evict counts and cached bytes, first-turn/base-read time; switch evictions, return TTFT/`cache_n`, bitwise parity; host `MemAvailable`/RSS; engine log parity. Primary = S1 mean edit and long read; secondary = the other S1 metrics, eviction counts and host RAM.
- Gates: each S1 metric within 0.5% of the matched 2,000 arm and within the I040/B002 spread; no more than 3% regression on any guardrail; greedy/stream/128-token parity; switch 0 evictions, return 32,768 + 145-token tail, bitwise; `MemAvailable` stays above 32 GiB. If a guardrail regresses >3%, do not adopt 5,000 as the agent default; keep 2,000 or scope 5,000 to switch-heavy sessions.
- Cache protocol: one fresh engine load per repeat; default S1 order; switch transcript (`artifacts/I043/r01/record/transcript.json`, sha256 `2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b`); no global page-cache drops; PLE state and `MemAvailable` reported.
- Expected: S1 within ±0.5% of the matched 2,000 arm (the budget changes eviction counts, not the per-token path); switch 0 evictions with a 3.1 s bitwise return; `MemAvailable` ~40 GiB and RSS ~57 GiB as in I066.
- Budget: 2 arms × 3 S1 loads (~6.5 min a load) + 3 switch reps (~5 min each) ≈ 60–75 min; no engine change.
- Results, S1 (3 fresh loads an arm; medians [min, max]):

| Metric | 2,000 MiB | 5,000 MiB | Delta | ≤0.5% |
| --- | ---: | ---: | ---: | --- |
| Fresh | 65.71 [65.70, 65.76] | 65.70 [65.63, 65.70] | −0.02% | yes |
| Mean edit | 106.83 [106.65, 107.45] | 106.95 [106.78, 107.20] | +0.12% | yes |
| Long read | 891.40 [889.30, 892.40] | 890.70 [890.40, 891.80] | −0.08% | yes |
| Write after read | 58.60 [58.60, 58.70] | 58.60 [58.40, 58.60] | 0.00% | yes |
| Medium 36k | 867 [866, 869] | 867 [867, 868] | 0.00% | yes |

- Cache: both arms park 7 times a load; the 2,000 arm evicts 7 a load (tokens 2450, 2500, 39061, 7597, 20004, 31088, 65549), the 5,000 arm 4 (2450, 2500, 39061, 7597). Peak parked bytes 2,075,615,232 B (1,979.4 MiB) vs **5,082,599,424 B (4,847.1 MiB = 97.0% of 5,000; 152.9 MiB margin)**; the 5,000 arm keeps the 20,004/31,088/65,549-token conversations.
- Base read: loads 140/140/141 vs 140/140/140 s; long-read wall 47.1–47.2 s in both (B002 S1 40.8 s → +15.5%, the aligned toggles, not the budget).
- Host RAM: `MemAvailable` min **33,334 / 33,377 MiB** (both just above the 32 GiB gate, ~0.6 GiB margin); engine RSS max 63,642 MiB both.
- Parity: greedy `17 × 23 = **391**`, streamed answer and 128-token text 1 distinct each across all 6 runs, identical between arms.
- Switch: **cited I066-r01 at 5,000** (the switch profile differs from the S1 agent profile only by `FNX_DUMP_FIRST_LOGITS`, the parity diagnostic): 0 evictions, return 3.1003 s, `cache_n` 32,768, 145-token read, logits bitwise vs the 3,500 control (KL 0, 6/6).
- Gates: matched-arm ≤0.5% **PASS 5/5**; guardrail ≤3% PASS; greedy/stream/128-token parity PASS; switch PASS; `MemAvailable` >32 GiB PASS (32.59 GiB minimum). The "within the I040/B002 spread" clause fails for long read and medium in **both** arms (~15% below B002) because the agent toggles change the aligned prompt path; the matched-arm delta, which isolates the cache budget, passes.
- Decision: **adopt the 5,000 MiB agent-session profile; the B002 control stays at 2,000 MiB.** Profile `artifacts/I067/r01/agent-profile-5000.json` (sha256 `19e1a9f93a090777c5f53ebe3386f9653d1663991e310dc35ef6a7b443f3d2df`), normalized-equal to the 5,000 S1 run profile; diff vs the shared profile is `--conversation-cache-mib 5000`, `FNX_PROF=0`, learned placement, `FNX_EXPERT_DYN_GIB=15`, the three toggles and exe/cwd/log/port. Held peak 5,082,599,424 B (4,847.1 MiB); `MemAvailable` min 33,377 MiB; RSS max 63,642 MiB. The 2,000 arm differs only in the cache argument. Shared profile untouched.
- **Review note (2026-12-04).** The cache conclusion is matched-arm clean; the profile is for agent sessions, not one-shot reads: the toggles put long read/medium ~15% below historical B002 in both arms, so keep B002/2,000 for single-read use. The profile is archived, not installed: to serve it, copy `agent-profile-5000.json` to the lab profile path, set exe/cwd/log/port, and run an S0/short greedy smoke; the shared profile stays 2,000. The 4,847.1 MiB peak is 97.0% of 5,000 and `MemAvailable` min 33,377 MiB is ~0.6 GiB above the declared 32 GiB floor — safe on this host, tight with co-tenants. Next: I065 (base-read/turn-boundary checkpoints); I052/I053 only for 128K/restart; I063 for parity.
- Limitations/unrun: 3 loads an arm, one host/model; the toggles' ~15% long-read/medium cost is present in both arms and is why the historical B002 spread is not met; `MemAvailable` is only ~0.6 GiB above the declared floor during S1; S2/S3/S5/S6 not run; the switch is cited rather than re-run; no engine change or CTest.
- Evidence/archive: `/home/trav/p100-research/artifacts/I067/r01/`: `preflight.txt`, `scripts/{i067_s1_arm.sh,run_s1.sh,analyze_i067.py}`, `s1/cache-{2000,5000}/repeat-0{1,2,3}/{bench.json,engine.log,profile.json,commands.txt,host-ram.csv,telemetry.csv}`, `summary.{json,md}`, `agent-profile-5000.json`, `matrix-run.log`, `SHA256SUMS` (94 files, 940K); compact summary in this register.

### I065-r01 — base-read and turn-boundary checkpoint placement

- Task/status/operator/window: I065 / **A not bitwise; A2 bitwise-resume but changes the base first-turn text; B passes the logit gate but misses the ≤1 s tail on 2/8 turns; stock path kept, line closed** / omp agent, 2026-12-03 21:35–23:36 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every load.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `7407840` (predeclaration); control binary `ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f` (engine `06845f0b`) on the I067 agent profile (`agent-profile-5000.json`, 5,000 MiB, toggles), I043 growing cell re-measured in this window; candidate branch `codex/p100-exp/i065-checkpoint-placement` from `06845f0b` with two variants behind a runtime switch: **A** the aligned base-read-end checkpoint (the boundary at 32,768 created and usable at the end of the base read, not during the first follow-up), **B** a turn-end checkpoint (aligned, or at the current end with the parity tolerance below). No model, routing, quantization or profile change.
- Why: I043-r01's turn 1 reuses 28,672 and reads 4,168 because the aligned 32,768 checkpoint is created during the first follow-up; turns 2–9 pay a 145–1,529-token tail because the last aligned checkpoint is 32,768 and the next is 36,864. The parked wall is 51.9% base read (36.56 s), 35.4% tails (24.93 s) and 12.8% generation; the tail placement is the remaining measured engine lever.
- Code pointers: `engine/src/session.cpp` (`Session::prefill`'s `cps` construction, `checkpoint`, `usable`, `park_live_`), `engine/src/prefill.cu`/`engine.hpp` (`force_prompt`, `FNX_CKPT_ALIGN`), `docs/SWITCHES.md` (`FNX_CKPT_EVERY`, `FNX_CKPTS`), and the I054/I057 records for the stock-transparent aligned path. Start from the base-read checkpoint cause, not a rewrite of the checkpoint format.
- Cells: the I043 growing cell (10 turns, 32,769-token base, teacher-forced) at the 5,000 agent profile: control, A and B, 3 reps each; S1 on the candidate 3 loads; optionally one switch cell. One fresh engine load per rep; transcript `artifacts/I043/r01/record/transcript.json` (sha256 `2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b`).
- Metrics: base-read TTFT; turn 1 TTFT/reuse/read; turns 2–9 TTFT/read; whole and turns-only session wall; park/evict counts; S1 five metrics; host `MemAvailable`/RSS; final text/logits. Primary = turn 1 TTFT and the turns 2–9 tail; secondary = session wall and S1.
- Gates: A is **bitwise/stock-transparent** vs the control (max |Δ| 0, KL 0) and cuts turn 1 to ≤3 s with 32,768 reuse (read ≈ the new turn only); B cuts turns 2–9 to ≤1 s and passes the I042 logit gate (top-1 near-tie, KL ≤0.05) or a predeclared tolerance; neither may change the base-read time by >3%; S1 within 0.5% of the control and no >3% guardrail regression; parity; `MemAvailable` >32 GiB; no errors. If A is not bitwise, it is a numerical variant, not an exact one; classify it accordingly.
- Decision: adopt A if bitwise and faster; adopt B only for agent sessions if A is insufficient and B passes the declared gate; if neither passes, keep the current checkpoint path and close.
- Cache protocol: one fresh engine load per rep; the I043 transcript; the 5,000 agent profile; no global page-cache drops; PLE state and `MemAvailable` reported.
- Expected: A turn 1 ~6.7 → ~2.5 s (reuse 32,768, read ~72); B tails ~2.0–2.5 → 0.5–1.0 s; parked whole session ~70.5 → ~50–55 s (turns-only ~34 → ~20–25 s); S1 flat.
- Budget: 1 build + growing 3 arms × 3 reps (~5 min a rep) + 3 S1 loads + optional switch; ~2–3 h; up to two revisions; no model change.
- Cause reproduction (`FNX_CKPT_LOG=1`, control): the base read is `n=32,769 body=32,768`, cps `16,384 28,672 32,762 32,768` and segs `… 32,762 32,768`; checkpoints are saved at 16,384/28,672/32,762, **not 32,768** — the segment loop breaks at `end == body` before `checkpoint(live_)`. Turn 1's `usable()` therefore picks 28,672 (32,762 is not 4,096-aligned): reuse 28,672, read 4,168. Turn 1's own read has `last=32,768` and saves that checkpoint; turns 2–9 reuse it. The base read's 32,768 state is computed with the `[32,762,32,768]` 6-row window segment; the resumed/cold turn-2 read uses one 4,096-row chunk — the two shapes disagree.
- Results (I043 growing cell, 3 fresh loads an arm, 5,000 MiB; TTFT send→first delta, medians):

| Arm | Turn 0 base s | Turn 1 s | Turn 1 reuse/read | Turns 2–9 s | Whole wall s | Turns-only s | Final logits vs control |
| --- | ---: | ---: | --- | --- | ---: | ---: | --- |
| control | 36.514 | 6.735 | 28,672 / 4,168 | 1.978–2.734 | 70.7 | 24.9 | — |
| A `BASEEND=1` | 36.542 | 1.931 | 32,768 / 72 | 1.978–2.727 | 65.9 | 20.1 | max 1.544, KL 0.076069 (not bitwise) |
| A2 `BASEEND=2` | 36.442 | 2.295 | 32,768 / 72 | 1.976–2.809 | 67.3 | 20.6 | **max 0.000, KL 0** (bitwise 3/3) |
| B `TURN=1` | 36.557 | 0.565 | 32,799 / 41 | 0.417–2.030 | 53.1 | 7.5 | max 1.894, KL 0.036960 |

- **A** fixes turn 1 (6.74 → 1.93 s) but is not bitwise: its base-end checkpoint keeps the `[32,762,32,768]` window split, while the control's resumed state is the cold 4,096-row chunk. Classified a **numerical variant**, not exact.
- **A2** (revision, `FNX_CKPT_BASEEND=2`) also drops the trailing in-chunk message-boundary split at an aligned end, so the saved 32,768 state has the cold/resumed shape: the final-turn logits are **bitwise vs the control (max 0, KL 0, 3/3)**, turn 1 2.295 s, base read 36.442 s (−0.2%). **But the base read's own first-turn text changes** (control "I'll replace that heading.\n\noldString…" vs A2 "I'll replace that heading. Here are the exact strings:…"), because its last 6 tokens move from the window path to the 4,096-row prompt chunk. A2 is bitwise for the resumed session, not stock-transparent for the base turn.
- **B** fixes turn 1 (0.565 s, 32,799/41) and most tails (0.417–0.613 s), but the two ~400-token tool-result turns stay **1.983/2.030 s** (reads 406/411; control 1.978/2.157) → 6/8 tails ≤1 s, so the declared tail gate fails. Its final logits pass the I042 gate (top-1 agrees, KL 0.036960 ≤0.05); final text identical.
- Cache and RAM: control 3 parks/3 reps (1,210,740,736 B each), 0 evictions; A/A2/B 0 parks, 0 evictions (the end checkpoints keep the conversation live). Growing A2 `MemAvailable` min 42,815 MiB, engine RSS max 53,367 MiB; S1 A2 33,394/64,892 MiB (>32 GiB).
- S1 (3 loads; control is I067-r01's 5,000 MiB arm): **A** fresh +0.09%, edit +0.35%, long read +0.11%, write +0.34%, medium +0.23%; **A2** +0.03%, −0.19%, +0.07%, +0.17%, +0.23%; all within 0.5%, no guardrail >3%. Base-read slowdown: A +0.08%, A2 −0.2%, B +0.12% (all within 3%).
- Gates: A bitwise **FAIL**; B tail **FAIL** (2/8); A2 bitwise **PASS** but base-turn stock-transparency **FAIL**; S1 PASS 5/5 for both A and A2; parity (final text) PASS; MemAvailable PASS.
- Decision: **keep the current checkpoint path and close I065.** The declared A is not bitwise; B misses the tail gate on the two ~400-token turns; the A2 revision is bitwise for the resumed session but changes the base read's own first-turn text, so it is not the stock-transparent A the gate requires. The switches remain default-off on branch `codex/p100-exp/i065-checkpoint-placement` (commits `85ac16c` A/B/log and `a2957a1` A2; binaries `5a74ded8…` and `210cbc45…`); the I067 agent profile and B002 control are unchanged. Root cause: the base prompt's trailing message boundary splits its last chunk (4,090+6 window) while the resumed/cold read uses 4,096; no single checkpoint is both shapes. Follow-up: save both shapes (or unify the segmentation) and profile the ~400-token tail.
- **Review note (2026-12-04).** The gate application is literal, but B is not a failed optimization: it is equal or better on every turn (turn 1 0.565 vs 6.735 s; turns 2–9 0.417–2.030 vs 1.978–2.734), passes the I042 output gate (KL 0.037, final text identical), and cuts the whole session 70.7 → 53.1 s (−24.9%) and turns-only 24.9 → 7.5 s. The two 2.0 s turns are the 400-token new tool results the control also pays (1.978/2.157 s); the ≤1 s tail gate was not achievable for 400 new tokens at the current tail path and should be relative to the control or scaled by new tokens. Reopen B as I068 (S1 and switch unrun; revised gate: B ≤ control per turn, 6/8 ≤1 s, output KL ≤0.05, S1/switch clean). If bitwise is required, the A2 dual-shape fix (save both the 4,090+6 and 4,096 states) is the exact path for the 4.4 s turn-1 gain; B is the larger performance path.
- Limitations/unrun: 3 reps, one transcript, one host; the optional switch cell was not run; S2/S3 not run; the A2 base-turn text change is a text observation, not a first-turn logit dump; the B tail numbers are one arm's three reps.
- Evidence/archive: `/home/trav/p100-research/artifacts/I065/r01/`: branch commits `85ac16c`/`a2957a1`, `build.log` (binaries `5a74ded8…`/`210cbc45…`), `diagnostic/control/rep-01/` (`FNX_CKPT_LOG`), `growing/{control,A,A2,B}/rep-0{1,2,3}/{result.json,engine.log,profile.json,logits.*,host-ram.csv}`, `s1/{A,A2}/repeat-0{1,2,3}/`, `agent-profile-5000-i065.json` (evaluation copy, not installed), `summary.{json,md}`, `SHA256SUMS` (321 files, 127 MB); compact summary in this register.

### I068-r01 — adopt turn-end checkpoints (I065 B) for the agent session, closed (not pinned)

- Task/status/operator/window: I068 / **closed — not pinned; B kept for growing sessions only** / omp agent, 2026-12-04 05:06–07:14 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every load.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `81b3954` (predeclaration); control B002 S4 binary `ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f` (engine `06845f0b`, worktree head 06845f0b) on the I067 agent profile (`agent-profile-5000.json`, sha256 `19e1a9f9…`, 5,000 MiB, toggles); candidate the I065 B source rebuilt from branch `codex/p100-exp/i065-checkpoint-placement` at `85ac16c` — the archived `5a74ded8…` binary was overwritten by the A2 build, and the rebuild is `90bda05f…` (43,657,280 B; `strings` shows the embedded source path is `i068-b` instead of `i065`, so the sha cannot match) — with `FNX_CKPT_TURN=1`, same profile. No model, routing, quantization or profile change beyond the B switch. Diagnostic `FNX_CKPT_LOG=1` logged 10 end checkpoints and per-turn reuse, so the path is active.
- Why: I065-r01's B is equal or better on every turn (turn 1 0.565 vs 6.735 s; turns 2–9 0.417–2.030 vs 1.978–2.734), passes the I042 output gate (KL 0.037, final text identical), and cuts the whole session 70.7 → 53.1 s (−24.9%) and turns-only 24.9 → 7.5 s. The two 2.0 s turns are the 400-token new tool results the control also pays; the ≤1 s tail gate was not achievable for 400 new tokens. B's S1 and switch cells were unrun.
- Cells: (1) growing cell, control vs B, 3 fresh loads an arm; (2) S1 on both arms, 3 fresh loads an arm; (3) the I066 switch cell at 5,000, control vs B, 3 reps an arm; (4) S0/short greedy on the B binary. One fresh engine load per rep; I043 transcript for the growing/switch cells.
- Metrics: growing turn 0/1/tails, whole and turns-only wall; final text and first-token logits; S1 five metrics; switch evictions/return TTFT/cache_n; held bytes, `MemAvailable`/RSS; S0 load/health/shutdown.
- Gates: B ≤ control on every growing turn (turn 0 within 3%; the two 400-token tails ≤ the control's 1.978/2.157 s); 6/8 small tails ≤1 s; final logits KL ≤0.05 and text identical; S1 within 0.5% of the control and no >3% guardrail; switch 0 evictions, return 32,768 + 145 tail, bitwise vs the 5,000 control; `MemAvailable` >32 GiB; S0 clean. B is a path variant, not bitwise; classify it accordingly.
- Decision: if all gates pass, pin the B-enabled agent profile (`agent-profile-5000-turn.json`, 5,000 + `FNX_CKPT_TURN=1`) and keep B002/stock as the exact default; if S1 or the switch regresses, keep B for the growing session only or close. The A2 dual-shape exact path remains separate.
- Cache protocol: one fresh engine load per rep; the 5,000 agent profile; I043 transcript (`artifacts/I043/r01/record/transcript.json`, sha256 `2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b`); no global page-cache drops; PLE state/`MemAvailable`.
- Expected: B growing 70.7 → 53.1 s, turn 1 0.565 s, 6/8 tails 0.42–0.61 s, two 400-token tails ≤control; S1 flat; switch 0 evictions, 3.1 s bitwise; `MemAvailable` ~32 GiB.
- Budget: 2 arms × 3 growing + 2 arms × 3 S1 + 2 arms × 3 switch + S0 ≈ 2 h; no source change unless the archived B binary is missing.
- Growing results (3 reps/arm, one fresh load each, interleaved): control wall 70.645/70.732/70.619 s, turns-only 24.900/24.915/24.899 s; B wall 53.216/53.149/53.133 s, turns-only 7.526/7.544/7.523 s (3.31× vs the stock parked control; 41.2× vs the full re-prefill). Per-turn TTFT medians control → B: t0 36.513 → 36.590 (+0.21%), t1 6.727 → 0.565, t2 2.733 → 0.422, t3 1.977 → 1.985 (**+0.40%**), t4 1.998 → 0.520, t5 2.146 → 2.030, t6 2.233 → 0.475, t7 2.253 → 0.429, t8 2.318 → 0.489, t9 2.506 → 0.613. 6/8 tails ≤1 s; the 406-token turn 3 is the only regression (control 1.9724/1.9769/1.9806 vs B 1.9823/1.9850/1.9916 s — disjoint repeat ranges, so a real +0.4% from reading 406 unaligned rows vs 576 aligned ones). B reuses 32,799…34,265/reads 28–411 per turn; 0 evictions, 0 parks (control parks 32,799 tokens/1,210,740,736 B). Final logits control vs B: KL 0.036960, max |Δ| 1.894, top-1 agree, final text identical 3/3. `MemAvailable` min 41,513 MiB (B) / 42,310 (control), RSS max 54,684 / 54,190 MiB.
- S1 results (3 fresh loads/arm, interleaved): five medians control → B: fresh 65.74 → 65.74 (0.00%), mean edit 106.80 → 107.12 (+0.30%), long read 890.10 → 889.30 (−0.09%), long write 58.40 → 58.80 (+0.68%), medium 36k tok/s 868 → 787 (**−9.33%**). The first three pass 0.5%; long write is +0.68% (control reps 58.4/58.4/59.4 vs B 58.6/58.8/58.8) and medium fails the declared metric. Cause is the metric, not a slower path: the medium ladder is a running conversation, and B reuses the previous depth's unaligned end — evaluated tokens fall (36k 14,701 → 11,081) so read tok/s drops, while read wall falls 16.95 → 14.08 s (−16.9%); 18k 11.08 → 8.31 s, 24k 8.85 → 8.36, 48k 23.86 → 21.53, 72k 23.64 → 23.48, 6k 2.69 → 2.75, 12k 4.88 → 4.92. Probe texts identical 6/6 (`greedy`/`stream`/`parity`). B parks 12 / evicts 9 tokens, control parks 21 / evicts 12 (B avoids the 3 × 7,597-token eviction); `MemAvailable` min 32.59 GiB (B) / 32.54 GiB (control) — 0.59 GiB above the floor, RSS max 63.08 / 62.15 GiB.
- Switch results (3 reps/arm, I066 cell): control return 3.121/3.098/3.096 s, `cache_n` 32,768 + 145-token read, **0 evictions**, return logits bitwise vs I066-r01 3/3 (max |Δ| 0, KL 0). B return 0.742/0.699/0.704 s, restores 32,884 (its own turn-1 end) + 29-token read, **0 evictions**; B vs control return logits top-1 agree, max |Δ| 2.097, **KL 0.039330**, final text identical 3/3. Parked max 1,762,926,592 B (B) vs 3,495,710,720 B (control); `MemAvailable` min 40,897 MiB (B) / 40,296 (control). The earlier conv1 turn also improves (turn 1 6.73 → 0.58 s; conv2 follow 3.13 → 0.47 s).
- S0/CTest: load 140 s (both arms' S1 loads 140/140/141 s), health `loaded`, greedy `ready` in 0.475 s, clean shutdown with both cards at 0 MiB; CTest 10/10 passed in 20.68 s in a separate `build-tests` tree.
- Evaluation copy: `agent-profile-5000-turn.json` sha256 `0a27757e5c5ff55f872e923454168e5c80f21b27d8e1a0423be26d5385c76b51`; normalized diff vs I067's 5,000 profile is exactly `+ env.FNX_CKPT_TURN = '1'` (exe/cwd/log/port ignored; declared arm-profile check True; control profile has no `FNX_CKPT_TURN`). Shared profile and B002 unchanged.
- Decision (result): **do not pin; keep B for growing sessions only, B002/stock remains the exact default.** The predeclared gate does not pass: the 406-token turn is +0.40% (a real, disjoint-repeat regression from the unaligned read shape), long write is +0.68%, and the declared S1 medium metric is −9.33%. The switch is fully clean and much faster (0.70 vs 3.10 s return, 0 evictions, bitwise control), and the growing session is 3.31× on turns-only vs the stock parked control (41.2× vs the full re-prefill), so the result is a scoped multi-turn win, not an S1/one-shot or default replacement. Classification: **path variant** (KL 0.037 growing / 0.039 switch, final text identical; not bitwise).
- Review note (2026-12-04): two of the three misses are not served regressions. The medium tok/s denominator changed because B reuses the previous depth's end (14,701 → 11,081 evaluated tokens) while its wall fell 16.9%; long write's +0.68% is inside the control's own 58.4–59.4 spread. The genuine miss is the 400-token new tool result: 406 unaligned rows at 4.89 ms/token vs 576 aligned rows at 3.43 ms/token, +0.4% net. Follow-ups: (1) A2 dual-shape/unified segmentation to make the 400-token tail aligned and bitwise; (2) report S1 medium by wall or keep a no-reuse control so a caching change does not move the metric's denominator; (3) scale the tail gate by new tokens rather than a flat ≤1 s. B stays default-off on `85ac16c`; the binary `90bda05f…` is archived at `bin/strata-split-2-turn`.
- Evidence/archive: `/home/trav/p100-research/artifacts/I068/r01/`: `bin/strata-split-2-turn` + `bin/SHA256`, `build.log`, `preflight/{preflight.txt,profile-diff.txt,profile-create.log}`, `agent-profile-5000-turn.json`, `diagnostic/rep-00/` (`FNX_CKPT_LOG`), `growing/{control,B}/rep-0{1,2,3}/`, `s1/{control,B}/repeat-0{1,2,3}/`, `switch/{control,B}/rep-0{1,2,3}/`, `s0/{profile.json,health.json,greedy.json,commands.txt,ctest/}`, `summary.{json,md}`, `SHA256SUMS` (313 entries, 140 MB); harness copy in `research/reproduction/I068/`; compact summary above.

### I069-r01 — A2 dual-shape base-read checkpoint, closed

- Task/status/operator/window: I069 / **closed — exact variant fails the base-read budget; cheap variant not bitwise** / omp agent, 2026-12-04 08:00–09:30 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every load.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `87e8c6e` (predeclaration); control B002 S4 binary `ebb8ad20` (engine `06845f0b`) on the I067 5,000 agent profile; parent A2 `a2957a1` (binary `210cbc45`, archived); candidate `codex/p100-exp/i069-dual-shape` at `302c8319` (`BASEEND=3`, binary `6a7bf43f`) and `6d2649e0` (`BASEEND=4`, binary `10c49b9b`). At the base read's end the stock read is left untouched for its own text; the cold 32,768 state is rebuilt from a checkpoint (6 rows for mode 3, the whole last aligned chunk for mode 4), saved **with its K/V rows** as one kv state, then the stock kv state is restored for generation. Stock default unchanged; no format/model/routing/profile change.
- Why: I065 A2 is bitwise for the resumed final turn (KL 0) and cuts turn 1 to 2.30 s, but it drops the base prompt's trailing in-chunk split, so the base read's own first-turn text changes. The base prompt's message boundary at 32,762 splits its last 4,096 chunk into 4,090+6 window rows, while the cold/resumed read uses one 4,096 chunk; no single checkpoint is both shapes. Saving both shapes is the exact path to the 4.4 s turn-1 gain without changing the base turn.
- Code pointers: `engine/src/session.cpp` (`Session::prefill`'s `cps`/`checkpoint`/`usable`), the A2 commit `a2957a1`, `engine/src/prefill.cu`/`engine.hpp` (`force_prompt`, `FNX_CKPT_ALIGN`), I054/I057 for the aligned bitwise path. Keep the change behind a switch, default stock.
- Cells: (1) growing cell control vs dual-shape, 3 fresh loads an arm; (2) S1 on both arms, 3 fresh loads; (3) switch cell at 5,000, control vs dual-shape, 3 reps; (4) S0/CTest on the candidate. One fresh load per rep; I043 transcript.
- Metrics: base-read first-turn text and TTFT; turn 1 TTFT/reuse/read; turns 2–9 tails; whole/turns-only wall; final logits; S1 five metrics (report medium by wall and tok/s); switch evictions/return; held bytes, `MemAvailable`/RSS.
- Gates: the base read's own first-turn text is identical to the control; final logits bitwise 3/3 (max |Δ| 0, KL 0); turn 1 reuses 32,768 with a ~72-token read and TTFT ≤2.5 s (A2 reference 2.30); S1 within 0.5% of the control (or wall-equivalent for a caching change) and no >3% guardrail; switch 0 evictions / return parity; `MemAvailable` >32 GiB; S0/CTest clean. If the extra state pushes the 5,000 cache over (the I067 peak is 97.0%), report the required budget; do not silently raise the shared profile.
- Decision: **close; do not pin.** The exact variant (`BASEEND=4`) passes the base-text, bitwise, turn-1, S1 and switch gates but is **+13.9% on the base read** (over the 3% gate) and the session is a wash (71.065 vs 70.515 s, single reps) because the 4,096-row rebuild is exactly the work turn 1 would have done (4,168 rows), moved into the base read. The cheap variant (`BASEEND=3`) passes the base budget (+1.99%) but is not bitwise from turn 1 (max |Δ| ≤1.60): the prompt path's state depends on the chunk it is called with, so a mid-chunk resume cannot reproduce the cold shape. B002/stock and the 5,000 agent profile are unchanged; the switch stays default-off on `codex/p100-exp/i069-dual-shape` (`6d2649e0`). B's turn-end tails remain a separate variant.
- Cache protocol: one fresh engine load per rep; the 5,000 agent profile; I043 transcript (`artifacts/I043/r01/record/transcript.json`, sha256 `2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b`); no global page-cache drops; PLE state/`MemAvailable`.
- Expected: base text identical; turn 1 6.73 → ~2.30 s; whole session ~70.7 → ~67.3 s; turns-only ~24.9 → ~20.6 s; final logits bitwise; S1 flat; switch as the control unless the extra state changes the cache; held bytes + one 32,768 state (~1.15 GiB) at the base end.
- Preflight shapes (FNX_CKPT_LOG=1): control `ebb8ad20` base 36.508 s, turn 1 6.730 s at 28,672/4,168, base text `I'll replace that heading.\n\noldString:`; the stock-shape proxy (i065 binary, `BASEEND=0`) logs cps 16,384/28,672/32,762/32,768, segs 4,096…28,672, 32,762, 32,768, checkpoints 16,384/28,672/32,762, turn 1 6.732 s — the 4,090+6 split and no 32,768 end checkpoint, as declared. A2 (`BASEEND=2`): segs one 4,096 chunk to 32,768, end checkpoint 32,768, turn 1 2.297 s at 32,768/72, base text changed, base logits max |Δ| 2.260 vs control, turns 1–9 bitwise.
- Mode 3 (`302c8319`, `BASEEND=3`, binary `6a7bf43f`): cold 32,768 rebuilt from 32,762 with 6 rows, **691,941,376 B**, 223 ms; base text identical and base logits max |Δ| 0; base 37.234 s (**+1.99%**), turn 1 1.963 s at 32,768/72; turns 1–9 **not bitwise** (max |Δ| 1.09–1.60); single-rep session wall 66.802 s.
- Mode 4 (`6d2649e0`, `BASEEND=4`, binary `10c49b9b`): cold 32,768 rebuilt from 28,672 with the full 4,096 rows, same **691,941,376 B**, 214 ms; base text identical; base 41.597 s (**+13.9%**), turn 1 1.952 s; **all 10 turns bitwise (max |Δ| 0)**; single-rep session wall 71.065 s vs control 70.515 s.
- Cells run: five diagnostics (control, control-shape, A2, mode 3, mode 4), the switch cell 3 reps/arm, S1 as a **1-load/arm screening**, and S0/CTest. The 3-rep growing and 3-load S1 cells were not run: the base gate fails deterministically at +13.9% (the workflow's stop rule), and the single-rep diagnostics carry the turn/parity evidence.
- S1 screening (1 load/arm): fresh 65.71/65.66 (−0.08%), mean edit 106.95/106.65 (−0.28%), long read 891.5/890.4 (−0.12%), long write 58.4/58.5 (+0.17%), medium 36k 866/870 tok/s (+0.46%) and wall 16,967/16,890 ms (−0.45%); evaluated tokens identical 14,701 (the change only triggers on an aligned 32,768 end with an in-chunk boundary); probes identical 2/2.
- Switch (3 reps/arm): control 3.088–3.119 s, dual 3.119–3.140 s (+1.0–1.2%), both 32,768/145, **0 evictions**, dual bitwise vs control 3/3 and control bitwise vs I066 3/3; parked max 3,322,777,600 B (dual) / 3,495,710,720 (control); `MemAvailable` min 40,465/40,355 MiB. The extra state fits 5,000 MiB; no budget increase is needed.
- S0/CTest: load 141 s, greedy `ready` 0.41 s, clean shutdown; CTest 10/10 in 20.61 s. Evaluation profile `agent-profile-5000-dual.json` sha256 `3d869cde…`, normalized diff vs I067 exactly `+ FNX_CKPT_BASEEND = '4'`.
- Budget: 1 build + growing 2×3 + S1 2×3 + switch 2×3 + S0/CTest ≈ 2–3 h; up to two revisions.
- Review note (2026-12-04): memory was never the blocker — the cold K/V state is 691,941,376 B and 5,000 MiB still holds both conversations with 0 evictions. The blocker is arithmetic: exactness costs one full 4,096-row prompt pass at the base read, and the stock turn 1 already pays for the same 4,168 rows; the two choices differ only in where the work happens. Reopen only if the prompt path becomes chunk-shape-independent (then mode 3's 6-row rebuild would give base +2.0% and the 4.8 s turn-1 gain, a ~5% session win), or if the exact pass can overlap generation. The `FNX_CKPT_BASEEND=3/4` switches remain default-off.
- Evidence/archive: `/home/trav/p100-research/artifacts/I069/r01/`: branch commits `302c8319`/`6d2649e0` (`branch.txt`, `dual-shape.diff`, `build.log`, `build-dual4.log`), `bin/strata-split-2-a2` (`210cbc45…`) and `bin/strata-split-2-dual4` (`10c49b9b…`) + `bin/SHA256`, `preflight/{preflight.txt,profile-diff.txt,profile-create.log}`, `agent-profile-5000-dual.json`, `diagnostic/{control,control-shape,a2,dual,dual4}/` (`FNX_CKPT_LOG`, result/engine/logits), `s1/{control,dual}/repeat-01/`, `switch/{control,dual}/rep-0{1,2,3}/`, `s0/{profile.json,health.json,greedy.json,commands.txt,ctest/}`, `summary.{json,md}`, `SHA256SUMS` (226 entries, 162 MB); harness copy in `research/reproduction/I069/`.

### I070-r01 — pin the B-enabled agent-session profile, pinned

- Task/status/operator/window: I070 / **pinned and installed; smoke gates pass** / omp agent, 2026-12-04 09:40–09:55 UTC, `p100-inference-server`, exclusive engine use, both cards idle before and after every load.
- Specs/control/candidate/parent: specs `codex/p100-research-specs` at `b1c8907` (predeclaration); parent I068-r01: B binary `90bda05f…` (rebuilt from `85ac16c`) and `agent-profile-5000-turn.json` (canonical sha256 `0a27757e…`, normalized diff `+ FNX_CKPT_TURN = '1'`); installed copy `/home/trav/inference/scream-flash-next/profile-agent.json` sha256 `fb7b4290…`, whose canonicalized form (exe/cwd/log/port restored to the I068 values) is byte-identical to `0a27757e…`; exe = the archived `artifacts/I068/r01/bin/strata-split-2-turn`, cwd = `i068-b/engine`, log = `artifacts/I070/r01/agent-engine.log`, port 19800. The only env difference from I068 is none; the only engine switch is `FNX_CKPT_TURN=1`, cache 5,000 MiB. The I067 5,000 profile and the shared profile (sha `8d020ad1…`) are untouched.
- Why: I068 measured B's growing 3.31× turns-only vs the stock parked control (41.2× vs the full re-prefill) and switch 3.10 → 0.70 s, 0 evictions, KL 0.037/0.039 and text identical; the pin makes it the agent-session default and documents the exceptions: the 0.4% 406-token tail (8 ms; 406 unaligned rows) and the S1 medium metric judged by wall (tok/s is a reuse-denominator artifact). B002/stock remains the exact default.
- Cells: S0 (binary/profile sha, load, health, short greedy, streaming, clean shutdown; CTest cited from I068's 10/10 or rerun); one growing smoke (1 rep) and one switch smoke (1 rep) with the installed profile; no full 3-rep rerun — I068 is the evidence. One fresh load; I043 transcript.
- Gates: installed binary sha256 `90bda05f…`; profile diff exactly `+ FNX_CKPT_TURN=1` and sha `0a27757e…`; S0 clean; smoke turn 1 ~0.565 s, whole ~53.1 s, final KL ≤0.05 vs the control; switch 0 evictions, return ~0.70 s; `MemAvailable` >32 GiB. If an installed sha differs or the smoke fails, do not pin.
- Decision: pin/serve the B-enabled agent profile; keep B002/stock as the exact default; record the profile path, binary sha, S0/smoke numbers and the documented 0.4% tail. The B path is a classified variant (KL ≤0.05, text identical), not bitwise.
- Cache protocol: one fresh load; the I043 transcript (`artifacts/I043/r01/record/transcript.json`, sha256 `2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b`); no global page-cache drops; PLE state/`MemAvailable`.
- Budget: ~30–45 min; no build (use the I068 binary); no full cells.
- Install check: installed raw sha256 `fb7b4290…`; canonicalizing only exe/cwd/log/port reproduces the I068 file byte-for-byte (`0a27757e…`); the binary at the profile's `exe` hashes to `90bda05f…`; env diff vs I068 is empty; the only engine switch is `FNX_CKPT_TURN=1`; cache 5,000. The installed file is mode 0600 and matches the archived copy (`profile-agent-installed.json`). The smoke profiles differ from the installed profile only in log/port plus the parity-dump flag, with the same exe/cwd and `FNX_CKPT_TURN=1`.
- S0 results: load 141 s; `/health` `loaded: true`, 262,144 context; greedy `17 × 23 = **391**` in 0.747 s; streamed request 0.033 s to first token (17 chars); clean shutdown, both cards 0 MiB, no engine left. CTest cited from I068-r01 (10/10, 20.68 s).
- Growing smoke (1 rep, installed profile, I043 transcript): turn 1 0.566 s at 32,799/41; wall 53.034 s; final-shift logits vs the I068 control rep 1: **KL 0.036960**, max |Δ| 1.894, top-1 agree; final text identical; 0 evictions, 0 parks; `MemAvailable` min 42,489,700 kB (40.52 GiB), RSS max 54.7 GiB.
- Switch smoke (1 rep): return **0.722 s** at 32,884/29, 0 evictions; return logits vs the I068 5,000 control rep 1: **KL 0.039330**, max |Δ| 2.097, top-1 agree; final text identical; parked max 1,762,926,592 B; `MemAvailable` min 41,801,368 kB (39.86 GiB).
- Decision (result): **pinned and installed** at `/home/trav/inference/scream-flash-next/profile-agent.json`; the agent-session default is the I068 B profile. B002/stock remains the exact default and the shared profile is unchanged. Classification and exceptions: B is a **path variant, not bitwise** (KL 0.037 growing / 0.039 switch, text identical); the 406-token turn is +0.40% (8 ms, 406 unaligned rows); S1 medium is judged by wall (tok/s moves with the reuse denominator; I068 wall −16.9%). If exact output is required, use B002/stock.
- **Review note (2026-12-04).** The pin passes and the smoke matches I068 (turn 1 0.566 vs 0.565 s; wall 53.034 vs 53.1 s; switch 0.722 vs 0.70 s; KL 0.037/0.039; text identical). Deployment caveat: the installed profile's `exe`/`cwd`/`log` point into the I068 artifact binary and the `i068-b/engine` build worktree. Copy the binary to a stable served path (e.g. `/home/trav/inference/scream-flash-next/bin/strata-split-2-turn`), use a stable cwd and log directory, update the profile, re-hash and rerun S0; keep the canonical profile sha `0a27757e…` as the record. The 1-rep smokes are an install check; I068's 3 reps remain the evidence.
- Evidence/archive: `/home/trav/p100-research/artifacts/I070/r01/`: `profile-agent-installed.json` (raw `fb7b4290…`, mode 0600 install at the lab path), `preflight.txt` (binary/profile/shared/I067 shas, CTest cited), `s0/{preflight.txt,health.json,greedy.json,stream.json,commands.txt,server.log}`, `agent-engine.log`, `smoke/growing/rep-01/` and `smoke/switch/rep-01/` (`result.json`, `engine.log`, `profile.json`, `logits.*`, `host-ram.csv`), `scripts/{analyze_i070.py,i043_session.py}`, `summary.{json,md}`, `smoke-run.log`, `SHA256SUMS` (42 entries, 15 MB); harness copy in `research/reproduction/I070/`.

## Detail entry template

Copy this structure under the register, fill the setup fields before timing and add results after the run.

```markdown
### <record ID> — <hypothesis or baseline>

- Task/status/operator/window, including date and timezone:
- Specs, control, candidate, parent and harness/fixture SHAs:
- Stratum (model, profile, cards/topology, workload and cache state):
- Intentional differences and fixed parameters:
- Suites, primary metric, guardrails, parity requirements and run budget:
- Reproduction commands and effective configuration location:
- Archive path and manifest/checksum; retention or access limits:
- Valid/attempted pairs, order, exclusions and rationale:
- Correctness/quality and uncovered cases:
- Decision, limitations, and follow-up idea IDs:

| Workload / metric / unit | Control median [min, max] | Candidate median [min, max] | Median paired change | Samples |
| --- | --- | --- | --- | --- |
| | | | | |
```

## Raw artifact contract

Use a stable, backed-up private artifact root on the Ubuntu server or other approved storage. Under it use `<task>/<record-id>/`, with `pair-01/control/` and `pair-01/candidate/` for matched measurements, or `repeat-01/control/` for baseline repetitions. Give excluded attempts their own directories and preserve the original files. Store in the record:

- A machine-readable manifest with the record/arm IDs, SHAs and binary checksums, resolved model assets or hashes, OS/toolchain and hardware snapshot, effective settings/diff, seeds, cache prep, suite and fixture versions, wall times, exit status and paths to files. Model hashes can be computed once and reused if exact file identity is verified.
- Per-arm files such as `commands.txt`, `profile.json`, `build.log`, `server.log`, `bench.json`, `requests.jsonl`, `telemetry.csv`, and correctness output as applicable. For request-level data include workload/request ID, sent/evaluated/reused input tokens and generated output tokens, TTFT and elapsed seconds, decode timing, status and any available draft/cache counters. Record telemetry units and sample interval. Store sensitive prompts, source files and response text only in the private archive.
- Profiling data, reproducible parity checks and the side-by-side calculation or script. Keep raw data and diagnostic traces outside Git, and keep the compact record plus a stable URI or host/path in this register. Keep evidence behind a reported decision available for reruns and review. Record unavailable artifacts and any loss of access.
