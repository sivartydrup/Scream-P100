# M5N two-upload benchmark results

Isolated A/B results for the two Mistral 5 Nano uploads supported by `engine-m5n`: the current
`ggml-org/NemoChonk-Nano-95B-A7B-Preview-GGUF` upload (`NemoChonk-Nano-95B-A7B-Preview-MXFP4.gguf`, revision
`f3fb9c7`, Q8_0 dense weights, `mmproj-NemoChonk-Nano-95B-A7B-Preview-Q8_0.gguf`) and Unsloth's `UD-Q8_K_XL` upload
(`unsloth/NemoChonk-Nano-95B-A7B-Preview-GGUF`, revision `230bd63`, two shards, BF16 dense weights, `mmproj-F16.gguf`).

`main` at `82d2db1` was compared with this branch (engine code at `2a71a30`) in fresh Docker containers on two Tesla P100
16 GB cards. CUDA 12.8, 200 W limit, host default clock, 64 GiB container memory; `M5N_Q8=1`, `M5N_MTP=0`,
`M5N_LOOKUP=3`, `M5N_CHUNK=4096`, `M5N_PF_HALF=auto`, `M5N_READ_POWER=0`, `-c 262144`, one conversation at a time. Both
engine trees were built from clean checkouts with the `sm_60` build. The same frozen 37,989-token corpus, deterministic
seeds and harness were used for every stage; the llama.cpp CPU reference was built at `b8cf501a3`. These are single runs
per cell; decode columns varied by about 1–2% between repeats.

## Speed and hidden tests

Values are tok/s, except the follow-up columns, which are wall seconds; Koda's rate is in parentheses. Every row passed
the whole-file edit task, the tool-edit task, and all 8 tasks in the Koda subset.

| Upload | Engine | `M5N_Q8_W` | Short code greedy / sampled | Whole-file edit | Tool edit | Koda subset | Follow-up small | Follow-up 4k |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| ggml-org current (Q8_0 dense) | `main` `82d2db1` | 0 | 114.5 / 124.1 | 203.7 | 117.7 | 8/8 (113.0) | 0.92 s | 4.10 s |
| ggml-org current (Q8_0 dense) | this branch | 0 | 113.7 / 122.6 | 199.6 | 114.8 | 8/8 (112.7) | 0.77 s | 3.97 s |
| ggml-org current (Q8_0 dense) | this branch | 1 | 115.0 / 123.8 | 200.4 | 116.0 | 8/8 (112.9) | 0.78 s | 3.97 s |
| Unsloth `UD-Q8_K_XL` (BF16 dense) | `main` `82d2db1` | 0 | 85.7 / 92.7 | 146.7 | 84.0 | 8/8 (84.5) | 1.18 s | 4.36 s |
| Unsloth `UD-Q8_K_XL` (BF16 dense) | this branch | 0 | 84.9 / 92.5 | 146.5 | 83.7 | 8/8 (84.4) | 1.02 s | 4.28 s |
| Unsloth `UD-Q8_K_XL` (BF16 dense) | this branch | 1 | 120.0 / 128.3 | 200.6 | 115.6 | 8/8 (115.1) | 0.78 s | 4.01 s |

On the current ggml-org upload, the dense weights are already Q8_0, so `M5N_Q8_W=1` is a no-op:
its checked CLI logits/tokens and deterministic server outputs are bit-identical to `M5N_Q8_W=0` and to `main`. Both cards
report `2.45 GiB` of dense weights and `7,713` expert slots at 262k positions.

On Unsloth's BF16-dense upload, `M5N_Q8_W=1` rounds the dense weights to Q8_0 at load (`llama.cpp`'s Q8_0 quantization) and
moves it to the Q8_0 dense kernels: `4.30 → 2.45 GiB` a card, `6,479 → 7,713` expert slots. Without the switch, branch
defaults remain bit-identical to `main` in CLI logits/tokens and deterministic server outputs.

## Accuracy against llama.cpp

Prompt logits compared with llama.cpp `b8cf501a3` on the CPU for the same upload. Each cell is mean KL and top-1
agreement; positions in parentheses.

| Upload | Engine / setting | `a_en` (20) | `b_prose` (36) | `c_code` (152) | `d_long` (last 102) |
|---|---|---:|---:|---:|---:|
| ggml-org current | `main`; this branch (`M5N_Q8_W=0` or `1`) | 0.00079 · 18/20 | 0.00084 · 35/36 | 0.00035 · 151/152 | 0.00252 · 101/102 |
| Unsloth `UD-Q8_K_XL` | `main`; this branch (`M5N_Q8_W=0`) | 0.00058 · 19/20 | 0.00098 · 36/36 | 0.00029 · 151/152 | 0.00545 · 95/102 |
| Unsloth `UD-Q8_K_XL` | this branch (`M5N_Q8_W=1`) | 0.00029 · 19/20 | 0.00090 · 35/36 | 0.00025 · 152/152 | 0.00493 · 99/102 |

On Unsloth, `M5N_Q8_W=1` changes the logits as expected but writes the same tokens as `main` on `c_code` and `d_long` in
these runs. `M5N_SWEEP=ms=0..5` produced identical logits and tokens across all six settings on both uploads
(95–104 tok/s for 64 tokens per run).

See [engine-m5n/README.md](README.md) for model download instructions and the `M5N_Q8_W` switch.
