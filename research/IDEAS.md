# Ideas and source coverage

The task sequence and acceptance criteria live in [PLAN.md](PLAN.md). This register holds follow-ups and evidence that changes a task's scope or priority. Search existing tasks, source coverage and previous benchmark records before adding an idea. Assign the next unused I-number, cross-link the evidence, and fold duplicates into the earlier entry. When an idea becomes an assignment, link its new task ID and branch here.

| ID | Status | Related task | Idea and next check |
| --- | --- | --- | --- |
| I001 | Open | P010, E010 | Measure transferable demand misses by layer and phase before choosing a predictor. Split replays by project or session and compare with default next-layer guesses. |
| I002 | Open | P010, E020 | Measure VRAM headroom and phase-switch cost on short successive turns before changing pool sizes. |
| I003 | Open | P010, E030 | Check bandwidth, instruction and register bottlenecks separately for IQ3_S and Q4 before picking a repack layout. |
| I004 | Open | E040 | Compare RAM and NVMe checkpoint restore break-even versus token depth and concurrent model I/O before selecting a tiering policy. |

For new ideas record the hypothesis, affected workload, expected mechanism, existing approach, smallest discriminating test, prerequisites and links to source or results. Use `open`, `scheduled`, `superseded` or `closed` and give a reason when changing disposition.

## Source coverage matrix

Initial pointers from the local fork. P010 verifies implementation paths and surveys upstream Strata and related experiments before calling a direction unexplored. Add source URLs and full SHAs for verified external claims, including unsuccessful approaches and their tested conditions.

| Area | Starting evidence | What to establish |
| --- | --- | --- |
| Expert placement and phase budgets | [Switches](../docs/SWITCHES.md), [tuning](../tune/README.md), B001 | Static route profiles, dynamic slots, next-layer PCIe prefetch, KV pool borrowing and previous refill tests. Find measurable gaps on this host. |
| Exact CPU expert execution | [Guide](../docs/GUIDE.md), [CPU handoff](../docs/HANDOFF-FNX_CPU_EXACT.md), fork `cpu-experts` at `34b3aebe2695471d82eda4742c61fe4cf87f2` | Check supported formats, current row/window-dependent share and a cost-aware policy beyond the measured static control. |
| Four cards | Fork `poc-4x-p100` at `5007e530103d588172681e666204c96d9d2419d2` | Verify correctness status, topology assumptions and comparability of the two- and four-card branches. |
| Layouts and CUDA execution | [Engine](../engine/), [provenance](../docs/PROVENANCE.md), [switches](../docs/SWITCHES.md) | Pin existing P100 kernels and capture paths. Trace which are active under each tested profile. Verify upstream GP100 comparisons before using them as support. |
| Speculation, request batching and context reuse | [Guide](../docs/GUIDE.md), [switches](../docs/SWITCHES.md), [benchmark](../bench/bench.py) | Inventory behavior across engine and Strata server, including fallback and in-process parking. Treat measurements from other model engines and machines as reference. |
