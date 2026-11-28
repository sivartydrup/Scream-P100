# Ideas and source coverage

The task sequence and acceptance criteria live in [PLAN.md](PLAN.md). This register holds follow-ups and evidence that changes a task's scope or priority. Search existing tasks, source coverage and previous benchmark records before adding an idea. Assign the next unused I-number, cross-link the evidence, and fold duplicates into the earlier entry. When an idea becomes an assignment, link its new task ID and branch here.

| ID | Status | Related task | Idea and next check |
| --- | --- | --- | --- |
| I001 | Open | P010, E010 | Measure transferable demand misses by layer and phase before choosing a predictor. Split replays by project or session and compare with default next-layer guesses. |
| I002 | Open | P010, E020 | Measure VRAM headroom and phase-switch cost on short successive turns before changing pool sizes. |
| I003 | Open | P010, E030 | Check bandwidth, instruction and register bottlenecks separately for IQ3_S and Q4 before picking a repack layout. |
| I004 | Open | E040 | Compare RAM and NVMe checkpoint restore break-even versus token depth and concurrent model I/O before selecting a tiering policy. |
| I005 | Open | B001 | Run the default 512K 96 GB profile as a separate B001 stratum on the same host and binary. Preflight says it fits (85 GiB held of 94.1 GiB), and it is the faster file; compare reads/writes and KV layout against B001-r01 under the same cache protocol. |
| I006 | Open | B001, S2 | Add fixed-token streaming fixtures (~2K/8K/32K/128K) and an explicit cold-PLE protocol (drop shard 2 from page cache before a repeat) so TTFT and cold-read effects are comparable. B001-r01's 38,862-token read is warm-cache and 26.6% above the upstream cold reference. |
| I007 | Open | S3, harness | Bound the coding runner for baseline work: flush per-task progress, add per-task/suite timeouts, and preserve partial results when stopped. The unbounded full run produced no visible output in 7 min. Also make `bench.py` report fresh prompts that end thinking-only at the 300-token cap (3 of 12 in B001-r01). |
| I008 | Open | E100, S5 | Measure 1/2/4-client concurrency on the B001-r01 binary and profile before changing admission or batching; there is no local concurrency baseline yet. |
| I009 | Open | P010, E010 | Add explicit copy-wait and PLE-read counters to `FNX_PROF`. The synchronous-copy diagnostic put 4.9/12.9/26.3/87.9 ms a window in `cache` at T=2/4/5/16, while default arms report 0.2/1.2/1.4/2.3 ms because DMA waits sit inside `gu`/`down`; PLE file reads are outside every prompt key. |
| I010 | Open | E020, P010 | Recover exposed expert-copy time with phase-aware overlap and slot/staging budgets. The same diagnostic costs +3.1% (T=2), +7.6% (T=4), +14.9% (T=5, edits) and +27.5% (T=16) of window time against the overlapped default; test whether T=5/T=16 exposure can be hidden without changing bits. |
| I011 | Open | E030, P010 | Gate IQ3_S repacking/native kernels with a `gu`/`down`/`hc` microbenchmark. Those phases are 39% (T=2), 47% (T=4), 58% (T=16) of decode and 36% of the prompt long pass; prior `xmad`/row variants lost or tied, so establish memory versus instruction headroom before a full-engine arm. |

For new ideas record the hypothesis, affected workload, expected mechanism, existing approach, smallest discriminating test, prerequisites and links to source or results. Use `open`, `scheduled`, `superseded` or `closed` and give a reason when changing disposition.

## Source coverage matrix

Initial pointers from the local fork. P010 verifies implementation paths and surveys upstream Strata and related experiments before calling a direction unexplored. Add source URLs and full SHAs for verified external claims, including unsuccessful approaches and their tested conditions.

| Area | Starting evidence | What to establish |
| --- | --- | --- |
| Expert placement and phase budgets | [Switches](../docs/SWITCHES.md), [tuning](../tune/README.md), B001, P010 | Static route profiles, dynamic slots, next-layer PCIe prefetch, KV pool borrowing and previous refill tests. Verified paths: `engine/src/engine.cu:1802–1943` (router, `cache`, `gu`, `down`, prefetch publish), `engine/src/moe.cuh` (slot plan), `engine/src/p100_dma*.cuh` (copies), `engine/src/prefill.cu` (staging). Find measurable gaps on this host. |
| Exact CPU expert execution | [Guide](../docs/GUIDE.md), [CPU handoff](../docs/HANDOFF-FNX_CPU_EXACT.md), fork `cpu-experts` at `34b3aebe2695471d82eda4742c61fe4cf87f2` | Check supported formats, current row/window-dependent share and a cost-aware policy beyond the measured static control. |
| Four cards | Fork `poc-4x-p100` at `5007e530103d588172681e666204c96d9d2419d2` | Verify correctness status, topology assumptions and comparability of the two- and four-card branches. |
| Layouts and CUDA execution | [Engine](../engine/), [provenance](../docs/PROVENANCE.md), [switches](../docs/SWITCHES.md), P010 | Pin existing P100 kernels and capture paths. `FNX_PROF` keys in `engine/src/engine_impl.hpp:226` and marks in `engine.cu`/`prefill.cu`; `xmad`, row-block and hc variants are off (HISTORY "Tried and dropped"). Trace which are active under each tested profile. Verify upstream GP100 comparisons before using them as support. |
| Phase timing and instrumentation | `engine/src/engine.cu:1516–1663` (`ProfState`, `prof_mark`, `prof_collect`), `1594–1614` (prompt), `engine/src/engine_impl.hpp:226–232`, P010 | `FNX_PROF=1` reports decode windows every 100 per row count and prompt passes per request. Blind spots: DMA copy waits sit inside `gu`/`down`; PLE table reads happen in `embed_rows` outside the prompt keys. Measure overhead before using it for claims. |
| PLE page-cache path | `engine/src/engine.cu:1403–1450` (`embed_rows`, `MADV_WILLNEED`), `engine/src/model.cpp:1853–1890` (`FNX_PLE_RAM=0` mapping, `MADV_RANDOM`, `fadvise`), `FNX_PLE_WARM`, P010 | 26.8 GiB lookup table read through page cache; targeted `fadvise` cold/warm probe is the only local cache-state control. |
| Server admission and batching | Strata `serve/server.py`, `FNX_BATCH_*`, `FNX_ADMIT_*`, P010 | Batch 1 and one request at a time in this profile; no local concurrency baseline (I008). |
| Speculation, request batching and context reuse | [Guide](../docs/GUIDE.md), [switches](../docs/SWITCHES.md), [benchmark](../bench/bench.py) | Inventory behavior across engine and Strata server, including fallback and in-process parking. Treat measurements from other model engines and machines as reference. |
