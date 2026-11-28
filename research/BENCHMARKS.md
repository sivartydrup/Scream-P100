# Benchmark register

B001 is awaiting its first run on the Ubuntu/P100 server. The upstream README and guide contain reference figures for another host. The local baseline and experiment results are registered here.

| Record | Task | Control | Candidate | Status | Evidence |
| --- | --- | --- | --- | --- | --- |
| B001 | Initial exact Flash-Next baseline | `1f4d1a046656ac19c4f9c9badb09abe42eab589b` | — | Planned | Pending first lab run |

Add one row and a detail heading per comparison, such as `E010-r01`. Use statuses `planned`, `running`, `passed`, `rejected`, `inconclusive` or `blocked`. For B001, `passed` means a reproducible control was established. Preserve completed records and link follow-on entries when a decision changes. Reference comparisons by ID from experiment commits, follow-up ideas and any PR the maintainer chooses to publish.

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
