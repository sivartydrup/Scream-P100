# Benchmark register

B001-r01 established the local exact Flash-Next baseline on the Ubuntu/P100 server. The upstream README and guide contain reference figures for another host (and, for long reads, another cache state). The local baseline and experiment results are registered here.

| Record | Task | Control | Candidate | Status | Evidence |
| --- | --- | --- | --- | --- | --- |
| B001-r01 | Initial exact Flash-Next baseline, IQ3_S 256K | `1f4d1a046656ac19c4f9c9badb09abe42eab589b` | — | Passed | `/home/trav/p100-research/artifacts/B001/manifest.md` on p100-inference-server |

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
