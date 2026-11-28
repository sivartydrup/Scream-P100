# Agent workflow

Assign one task by ID. A task is complete when its evidence and decision can be reproduced from the benchmark register, or when the specific missing prerequisite and completed work are recorded.

## Start an assignment

Paste this into a new agent chat in the fork. Fill in the host details or point to the existing lab configuration.

```text
Run <ID> from research/PLAN.md on codex/p100-research-specs.
Read AGENTS.md and research/WORKFLOW.md on that branch and follow them in all worktrees.
Ubuntu lab access and available test window: <SSH alias or existing session; time window>.
Model/profile and artifact storage: <paths or existing lab configuration>.
Parent/control: <use the task default, or give a measured parent SHA and benchmark ID>.
Budget override, if any: <time, attempts, scope>.
Own the task through baseline, research, implementation, testing, bounded iteration,
review, and the central benchmark record. Return the results and ranked follow-ups.
```

On the prepared lab server, the runner needs a checkout containing the selected commits, the model and pre-existing profile, a writable private artifact directory, and a reserved test window. Use a configured fork or an approved Git bundle to transfer committed refs. Record the SHA of these specs and the actual Ubuntu paths. Retrieve the specs before creating the experiment worktree. Credentials belong in the existing SSH or service configuration.

## Run the task

1. **Preflight.** Check Git status, worktrees and SHAs, lab access, clock and toolchain, GPU availability, model/profile readiness, storage headroom and artifact permissions. Reserve the host or use its existing shared lock for exclusive use during measurements. Verify idleness separately from the lock. Capture topology, active link widths, thermals and other jobs. Use `tune/check.py` on idle cards for topology and copy measurements. Use `tune/tune.py --dry-run` where existing tuning is relevant. Keep builds and model loads from overlapping on a memory-constrained host. If the server or dependencies are unavailable, complete source review and relevant local checks, then report the missing prerequisite and the exact pending command or suite.
2. **Audit and register.** Read the engine paths, switches, history, existing tests and relevant fork/upstream work. Record primary source links and exact refs in the coverage matrix in [IDEAS.md](IDEAS.md), including controls that already exist and negative results that affect the design. Add a planned entry to [BENCHMARKS.md](BENCHMARKS.md) before timing, with a hypothesis, change/hold-fixed list, primary metric, suites, gates, cache-reset protocol and run budget. Unless overridden, allow an initial candidate and up to two focused revisions, with at most ten attempted pairs per matched confirmation stratum. Use short screening runs to narrow variants and reserve the benchmark window for confirmation.
3. **Build and measure the control.** Create or reuse an isolated baseline worktree and build from the recorded SHA. Store the binary checksum, exact commands, logs and effective profile. Run S0, then the applicable workload on the server. Use a fixed harness and fixture checkout. For a candidate/parent comparison, take fresh matched control measurements in the same window as the candidate even when historical runs are available. For B001 itself, repeat identical baseline runs.
4. **Implement the smallest testable change.** Use a task branch and independent build tree. Reuse the repository's normal build and entry points. Make a runtime or build toggle with the stock behavior as its default where practical. If a toggle is impractical, describe the two builds and isolate the diff. Give code, harness changes and distinct experimental variants attributable commits. Before a benchmark eligible for acceptance, commit the exact source under test, or rerun after committing it.
5. **Check correctness and measure.** Run the build, relevant tests and short smoke checks before long measurements. Inspect failure logs and verify the target path is active. Use matched and alternating runs as described in the plan, preserve every attempt, and verify process exit and card release between arms. Run coding tests that execute generated code with OS-level isolation, no network access, unprivileged permissions and disposable files. Collect profiler traces separately from headline results and keep request inputs and outputs in the private archive when needed for parity checks.
6. **Iterate from evidence.** Pick the next change from profiler counters, failed correctness checks or measured regressions. Change one factor at a time where practical. Preserve the previous commit and its results, and compare each iteration with the same control. If the evidence points to a different hypothesis, record it in the ideas register for its own branch. Stop at a confirmed result, a failed gate with no in-budget fix, an exhausted budget or a missing prerequisite. Classify the outcome in the register.
7. **Review and close.** Review the diff against its parent for fallback, memory ownership and cleanup, synchronization, regressions and reproducible invocation. Rerun the selected commit for confirmation as required by the plan. Check that timing matches the actual workload and that the evidence links resolve from the intended storage or host. Commit the compact summary and new ideas in a clean specs checkout, separately from the implementation on its task branch. If the shared register has concurrent work, add only the task's entries against its latest revision. Leave the control and shared setup intact. Report the decision, candidate/control SHAs, tested configuration, uncertainty and correctness, exact evidence locations, unrun checks and up to three evidence-based next steps, with idea IDs.

## Ubuntu command outline

Run the worktree commands from the prepared Ubuntu checkout. Set `LAB_WT`, `RUN_ROOT` and `DATA` to existing lab paths or approved isolated locations. Use `RUN_ROOT` for a unique arm/attempt, and `WORKTREE` for the worktree of that arm. Create worktrees only when absent and verify the ref and cleanliness before reusing one. When B001 is the assignment, use the detached control and create a task branch only for a separate harness or fixture change.

```bash
CONTROL=1f4d1a046656ac19c4f9c9badb09abe42eab589b
git worktree add --detach "$LAB_WT/b001" "$CONTROL"
git worktree add -b codex/p100-exp/e010-predictive-placement "$LAB_WT/e010" "$CONTROL"
```

For each arm, use the same tools and shared read-only model inputs. Set `HARNESS` to the common pinned harness checkout and `STRATA` to the pinned v0.2.9 fixture/server checkout. Using the shared profile as a starting point, write an arm-specific profile under the run directory. Set its `exe` field to that arm's absolute binary path and route any configurable logs to the run directory. Apply only the declared changes to configuration and verify the effective diff. Keep shared data and profiles unchanged.

```bash
cd "$WORKTREE"
mkdir -p "$RUN_ROOT"
set -o pipefail
bash build.sh 2>&1 | tee "$RUN_ROOT/build.log"
```

Proceed after a successful build. Start the service on the reserved loopback port in an owned shell or managed session. Capture its process identity and stop only the owned process tree on completion or failure.

```bash
bash run.sh "$DATA" --port "$PORT" --config "$RUN_ROOT/profile.json" --strata "$STRATA" \
  >"$RUN_ROOT/server.log" 2>&1
```

In the test shell, use the same port, runner and model alias for each arm. The command below assumes the default API alias `strata`; pass `--model` if needed. Verify the output contains all selected subtests.

```bash
set -o pipefail
python3 "$HARNESS/bench/bench.py" --strata-dir "$STRATA" \
  --url "http://127.0.0.1:$PORT" --wait 20 --tests fresh,edit,long,medium \
  --out "$RUN_ROOT/bench.json" 2>&1 | tee "$RUN_ROOT/bench.log"
```

For CTest, configure the separate test build with `STRATA_BUILD_TESTS=ON` using the same pinned toolchain and configure options as `build.sh`, build the relevant targets and run `ctest --test-dir <test-build> --output-on-failure -R <pattern>`. Confirm tests were discovered and ran. For S3, see [the existing coding runner](../bench/coding/README.md) and use a disposable harness copy for its fixed output filenames. For S6, use existing counters and choose available on-host tools such as Nsight Systems, CUDA events, `nvidia-smi`/NVML or CUPTI when the question requires them. Record the tool version and whether it supports GP100 before relying on its measurements.

## Boundaries during unattended work

Run reversible, task-scoped changes and retries autonomously inside the reserved window. Record exploratory arms as such. Obtain authorization before changing production services, system or GPU settings, downloading large models outside the allocation, publishing pushes or PRs, or expanding into a separate hypothesis. Keep generated files, profiles and raw telemetry out of Git. Commit narrowly and avoid mixing reformatting, dependency changes or unrelated housekeeping with an experiment.
