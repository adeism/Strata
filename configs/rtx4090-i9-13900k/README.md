# Verified configuration — Qwen4-35B-A3B on an RTX 4090 (24 GB)

This directory holds a configuration for Strata's Qwen4 engine that was
measured end to end on one specific machine, plus the numbers behind every
choice. It is documentation and launchers only; it does not patch the engine.

Everything here is measured on the hardware below, not copied from a vendor
table. Where something could not be proven, it is called out as unproven.

---

## The machine

| Component | Detail |
|---|---|
| GPU | NVIDIA GeForce RTX 4090, 24,563 MiB, driver 616.92 |
| CPU | Intel Core i9-13900K, 24 cores / 32 threads (8 P-cores + 16 E-cores) |
| RAM | 128 GB DDR5 |
| Storage | 2 TB NVMe |
| OS | Windows 11 Pro Education, build 26200 |
| GPU backend | CUDA 13 (the CUDA 12 build of this engine is ~9x slower on Blackwell; on Ada it is the supported path here) |
| Strata | terminal 0.2.27, engine `strata-q4-lite` 0.1.74, `windows-x86_64-cuda-cuda13` |

### Why the 4090 is the interesting case

Qwen4-35B-A3B is a **hybrid SSM + sparse-attention MoE**, not a plain
transformer: 41 blocks, of which only **10 are full attention** (Qwen Sparse
Attention with a `top_k 2048` indexer), 30 are Gated DeltaNet with a fixed-size
state, plus one MTP layer. It also carries a ~11 GB n-gram "engram" (PLE)
table that never belongs on the GPU.

Because the KV cache only grows on 10 of 41 layers, KV cost is unusually low:

```
full-attention K/V : 10 layers x 2 KV heads x (256 + 256) x 2 B = 20.0 KiB/token  (f16)
sparse indexer     :  5.0 KiB/token                                   (llama.cpp)
```

Measured cross-check: 149,248 tokens x 20.0 KiB = 2,915 MiB, exactly the buffer
llama-server reports. The arithmetic is validated, not assumed.

With a 24 GB card this means the model, not the KV cache, is the constraint —
and that is what makes the quant choice decisive.

---

## Model files used

Unsloth GGUF (`unsloth/Qwen4-35B-A3B-GGUF`, revision `85a51187…`):

| Build | Size | Role |
|---|---|---|
| `UD-IQ4_XS` | 29.84 GiB | fits fully in VRAM; the recommended build on 24 GB |
| `UD-Q4_K_XL` | 33.75 GiB | higher quality, experts must live in host RAM |
| `mmproj-F16.gguf` | 0.84 GiB | vision (not exercised here) |

Note: the second shard of every quant is **byte-identical** — it is the PLE
engram table. One copy on disk serves all builds.

---

## Method

* Prompt: a structured document (prose, Python/TypeScript/C++, JSON, CSV),
  sized so the server reports the intended token count.
* A **unique nonce is placed before the document**, so no prefix cache can
  serve the prompt.
* Prefill is measured from request start to the **first generated token of any
  kind**. Timing the first *answer* token would be wrong: with thinking on, the
  first tokens are reasoning, so it would mark the end of thinking rather than
  the start of generation.
* Decode is `(completion_tokens - 1) / (total - t_first_token)`, and is
  cross-checked against the engine's own `answering: … tok/s` line.
* One server at a time; the previous one is stopped and VRAM is confirmed free
  before the next starts.

| Build | Context | KV | MTP | Prompt tokens | Prefill tok/s | Decode tok/s | VRAM |
|---|---|---|---|---|---|---|---|
| UD-IQ4_XS | 131,072 | int8 | off | 119,928 | 7,176 | 241.3 | 22,023 |
| **UD-IQ4_XS** | **131,072** | **int8** | **on** | 119,928 | 7,176 | **250.4** | 22,036 |
| UD-IQ4_XS | 131,072 | fp16 | on | 119,927 | 5,717 | 230.7 | 22,075 |
| UD-Q4_K_XL | 131,072 | int8 | on | 119,927 | 6,597 | 209.4 | 22,099 |
| UD-IQ4_XS | 262,144 | int8 | off | 233,815 | 6,744 | 209.0 | 22,098 |
| UD-IQ4_XS | 262,144 | int8 | on | 233,815 | 6,762 | 212.2 | 22,116 |
| **UD-IQ4_XS** | **262,144** | **q4_0** | **on** | 233,815 | 6,287 | **242.3** | 22,131 |

Reading of the matrix, from what was measured rather than what was expected:

* **MTP buys little here: +3.8% at 128K, +1.5% at 256K.** Upstream targets ~1.3x
  for llama.cpp on other builds; on this engine the expert cache already hits
  99.8-99.9%, so the forward pass is not the bottleneck the drafter can fix.
* **fp16 KV is slower than int8, not faster.** 5,717 vs 7,176 tok/s prefill and
  230.7 vs 250.4 decode at 128K. The larger cache displaces expert-cache room
  and costs bandwidth. Do not pick fp16 "for quality" on a 24 GB card.
* **q4_0 KV at 256K is the fastest configuration measured** (242.3 tok/s, +14%
  over int8). The smaller K/V leaves more VRAM for hot experts. The cost is a
  4-bit value cache, so it is a speed choice, not a quality one.
* **UD-Q4_K_XL stays viable at 128K** (6,597 / 209.4). It is the better quant
  by KLD, and on this engine it keeps most of its speed because the expert
  cache absorbs the spill — unlike a plain mmap load, which collapses.

---

## Recommended profiles

## Recommended profiles

All three are in `launch.ps1` (`-Profile speed|balanced|quality`, dry-run by
default, `-Run` to start).

| Profile | Build | Context | KV | MTP | Effort | Measured |
|---|---|---|---|---|---|---|
| **speed** | UD-IQ4_XS | 131,072 | int8 | on | off | 7,176 / **250.4** |
| **balanced** | UD-IQ4_XS | 262,144 | int8 | on | high | 6,762 / **212.2** |
| **quality** | UD-Q4_K_XL | 131,072 | int8 | on | xhigh | 6,597 / **209.4** |

Two extra swaps worth knowing:

* **256K as fast as possible:** `-kv q4_0` instead of int8 → 242.3 tok/s
  (+14%), at the cost of a 4-bit value cache.
* **More thinking depth:** `-effort xhigh` on any profile. Token cost rises,
  throughput per token does not change.

```powershell
# preview the exact command
.\launch.ps1 -Profile speed

# start it
.\launch.ps1 -Profile balanced -Run

# point at your own copy of the GGUF shards
.\launch.ps1 -Profile quality -GgufDir 'D:\models\Qwen4-35B-A3B\UD-Q4_K_XL' -Run
```

The launcher refuses to start when the port is already listening, because two
engines on one 24 GB card cannot both hold the model.

---

## Traps found on this machine

These are the failures that cost the most time, all discovered from buffer
breakdowns in the logs rather than from docs:

1. **`--moe-cache-mib auto` allocates nothing when `--cpu-moe` is set.**
   Measured: 7,096 MiB used, **13,902 MiB idle**, no "MoE cache size" line.
   Decode 54.7 tok/s. With an explicit size the cache becomes 11,995 MiB and
   decode rises to 89.1 tok/s at 128K.
2. **Automatic placement is not trustworthy in either direction.**
   For a fully-resident build it can leave 2 GB on the GPU and push 17.5 GB to
   host; for a spilling build it can pack 23,290 MiB onto the GPU and leave
   88 MiB free, collapsing prefill to 68.9 tok/s. Fix: force the layout
   (`-ngl` for resident builds, `--cpu-moe` for spilling ones).
3. **`--kv k8v4` is slow on Unsloth GGUF builds** (25.8 tok/s vs 58–64 for
   int8/fp16/q4_0, per upstream's own measurement). `k8v8` has no Qwen4 entry
   in the KV size table and should not be used for this model.
4. **Bigger ubatch is not always faster.** For an all-resident build,
   `--ubatch-size 2048` at 128K leaves ~300 MiB free and prefill falls from
   ~7,200 to ~2,400 tok/s; 1024 keeps ~1.9 GB free.
5. **Thinking can consume the entire output budget.** The engine reports
   `the reply reached max tokens while still thinking`. Set
   `reasoning_budget_tokens` or raise the limit when an answer is required.

---

## Caveats

* Vision was not exercised; all runs are text only.
* Only one retrieval check was run at 256K, not a full quality benchmark.
* `--ple q8` (a 21.8 GB engram download) was not tested; upstream reports
  ~6% lower KLD on `UD-Q4_K_XL`.
* 512K is outside Qwen's own operating envelope (262,144 reasoning tokens plus
  131,072 answer tokens) and was not pursued.
