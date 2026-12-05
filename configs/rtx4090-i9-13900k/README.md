# Verified configuration — Qwen4-35B-A3B on an RTX 4090 (24 GB)

A measured configuration for Strata's Qwen4 engine on one specific machine,
with the numbers behind every choice. Documentation and launchers only; it does
not patch the engine and changes no default.

## Measured results

Strata 0.2.27 / `strata-q4-lite` 0.1.74, cuda13. Prefill = `prompt_tokens /
t_first_token` (first token of any kind); decode = `(completion_tokens - 1) /
(total - t_first_token)`, cross-checked against the engine's own
`answering: … tok/s` line.

| Build | Ctx | KV | MTP | Prompt | Prefill | Decode | VRAM |
|---|---|---|---|---|---|---|---|
| UD-IQ4_XS | 131,072 | int8 | off | 119,928 | 7,176 | 241.3 | 22,023 |
| **UD-IQ4_XS** | **131,072** | **int8** | **on** | 119,928 | 7,176 | **250.4** | 22,036 |
| UD-IQ4_XS | 131,072 | fp16 | on | 119,927 | 5,717 | 230.7 | 22,075 |
| UD-Q4_K_XL | 131,072 | int8 | on | 119,927 | 6,597 | 209.4 | 22,099 |
| UD-IQ4_XS | 262,144 | int8 | off | 233,815 | 6,744 | 209.0 | 22,098 |
| UD-IQ4_XS | 262,144 | int8 | on | 233,815 | 6,762 | 212.2 | 22,116 |
| **UD-IQ4_XS** | **262,144** | **q4_0** | **on** | 233,815 | 6,287 | **242.3** | 22,131 |

Four results that contradict the usual advice:

* **MTP buys only +3.8% at 128K and +1.5% at 256K**, not the ~1.3x seen on other
  builds. The expert cache already hits 99.8–99.9%, so the forward pass is no
  longer the bottleneck a drafter can fix.
* **fp16 KV is slower than int8** (7,176 → 5,717 prefill; 250.4 → 230.7 decode).
  The larger cache displaces expert-cache room and costs bandwidth. Do not pick
  fp16 "for quality" on a 24 GB card.
* **`q4_0` KV at 256K is the fastest configuration measured**, +14% over int8,
  because the smaller K/V leaves more VRAM for hot experts. That trades a 4-bit
  value cache for speed, so it is a speed choice, not a quality one.
* **`UD-Q4_K_XL` stays viable at 128K** (6,597 / 209.4). It is the better quant
  by KLD, and the expert cache absorbs the spill — the opposite of a plain mmap
  load, which collapses.

## Vision

`--vision yes`, with `mmproj-BF16.gguf` in the model folder.

| Test | Image | Prompt | First token | Result |
|---|---|---|---|---|
| Invoice number, total, shape count, region | 13.3 KB PNG | 362 tok | 1.27 s | **4/4 correct** |

What it costs for text work, same 128K configuration:

| | Prefill | Decode | VRAM |
|---|---|---|---|
| text only | 7,176 | 250.4 | 22,036 |
| vision loaded | 6,972 | 253.4 | 22,107 |

Vision is **effectively free here**: ~1–3% (inside noise) and +71 MiB of VRAM.

One catch: Strata's own fetch of the picture reader failed on this machine
(`the picture reader could not be fetched: pictures are off`). The file must be
put in the model folder by hand:

```
mmproj-BF16.gguf   902,822,144 bytes
sha256 db3ccef727493272bd338ca87a3e186caaf5fe442118de1c561f7e07ac15a70e
```

With the file present, `--vision yes` starts the engine with the encoder and the
API accepts images.

## The machine

| Component | Detail |
|---|---|
| GPU | RTX 4090, 24,563 MiB, driver 616.92 |
| CPU | Intel i9-13900K, 24C/32T (8 P + 16 E) |
| RAM | 128 GB |
| OS | Windows 11 Pro Education, build 26200 |
| Backend | CUDA 13 (`windows-x86_64-cuda-cuda13`) |

Model files: `unsloth/Qwen4-35B-A3B-GGUF` @ `85a51187…` — `UD-IQ4_XS` 29.84 GiB
(fits fully in VRAM), `UD-Q4_K_XL` 33.75 GiB (experts must live in host RAM).
The second shard of every quant is byte-identical: it is the ~11 GB PLE engram.

Why this card is the interesting case: Qwen4-35B-A3B is a hybrid SSM +
sparse-attention MoE. Only 10 of 41 blocks are full attention, so the KV cache
grows slowly (20.0 KiB/token f16, cross-checked: 149,248 × 20 KiB = 2,915 MiB,
exactly the buffer the server reports). With a 24 GB card the **weights**, not
the KV cache, are the constraint — which is why the quant choice decides
everything.

## Recommended profiles

In `launch.ps1` (`-Profile speed|balanced|quality`, dry-run by default).

| Profile | Build | Ctx | KV | MTP | Effort | Measured |
|---|---|---|---|---|---|---|
| **speed** | UD-IQ4_XS | 131,072 | int8 | on | off | 7,176 / **250.4** |
| **balanced** | UD-IQ4_XS | 262,144 | int8 | on | high | 6,762 / **212.2** |
| **quality** | UD-Q4_K_XL | 131,072 | int8 | on | xhigh | 6,597 / **209.4** |

```powershell
.\launch.ps1 -Profile speed              # preview the command
.\launch.ps1 -Profile balanced -Run      # start it
.\launch.ps1 -Profile quality -GgufDir 'D:\models\UD-Q4_K_XL' -Run
```

Two extra swaps: `-kv q4_0` on the balanced profile reaches 242.3 tok/s at 256K,
and `-effort xhigh` adds thinking depth without changing per-token throughput.

## Traps found on this machine

1. **`--moe-cache-mib auto` allocates nothing when `--cpu-moe` is set.**
   13,902 MiB idle, no "MoE cache size" line, decode 54.7 tok/s. With an
   explicit size the cache is 11,995 MiB and decode rises to 89.1 tok/s.
2. **Automatic placement fails in both directions.** It once left 2 GB on the
   GPU and pushed 17.5 GB to host; another time it packed 23,290 MiB onto the
   GPU and left 88 MiB free, collapsing prefill to 68.9 tok/s.
3. **`--kv k8v4` is slow on Unsloth GGUF builds** (25.8 tok/s vs 58–64 for
   int8/fp16/q4_0, per upstream's own measurement). `k8v8` has no Qwen4 entry in
   the KV size table and should not be used for this model.
4. **Bigger ubatch is not always faster.** For an all-resident build, 2048 at
   128K leaves ~300 MiB free and prefill falls from ~7,200 to ~2,400 tok/s.
5. **Thinking can consume the whole budget.** The engine reports
   `the reply reached max tokens while still thinking`; set
   `reasoning_budget_tokens` when an answer is required.

## Method notes

* A unique nonce sits **before** the document, so no prefix cache can serve it.
* Prefill is timed to the first generated token **of any kind**. With thinking
  on, the first tokens are reasoning, so timing the first *answer* token would
  mark the end of thinking, not the start of prefill.
* Decode from differencing two run lengths is **not** reliable here: prefill
  variance is the same order as the decode window. It was discarded.
* One server at a time; VRAM is confirmed free before the next starts.

## Caveats

Text only — vision was never exercised. One retrieval check at 256K, not a
scored quality benchmark. `--ple q8` (21.8 GB engram, ~6% lower KLD) untested.
512K is outside Qwen's envelope (262,144 reasoning + 131,072 answer) and was not
pursued.
