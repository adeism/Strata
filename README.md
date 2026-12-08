# Qwen4-35B-A3B on a 24 GB RTX 4090 — measured Strata configuration

> **Forked from [Niko1221/Strata](https://github.com/Niko1221/Strata)** (MIT).
> The engine, the installers and every default are the Strata authors' work and
> are **unmodified** here. This fork adds one thing: a measured configuration
> for Qwen4-35B-A3B on one specific machine, with the numbers behind it.
> To install Strata itself, use [upstream Releases](https://github.com/Niko1221/Strata/releases/latest).

Everything below was measured on this box, not copied from a vendor table.

**Machine:** RTX 4090 24,563 MiB (driver 616.92) · i9-13900K 24C/32T · 128 GB ·
Windows 11 build 26200 · Strata 0.2.27, `strata-q4-lite` 0.1.74 (cuda13)

**Models:** `unsloth/Qwen4-35B-A3B-GGUF` @ `85a51187…` — `UD-IQ4_XS` 29.84 GiB
(fits fully in VRAM), `UD-Q4_K_XL` 33.75 GiB (experts must live in host RAM)

---

## Results

Prefill = `prompt_tokens / t_first_token` (first token of any kind). Decode =
`(completion_tokens - 1) / (total - t_first_token)`, cross-checked against the
engine's own `answering: … tok/s` log line (241.3 measured vs 243.6 reported).

| Build | Ctx | KV | MTP | Prompt | Prefill tok/s | Decode tok/s | VRAM |
|---|---|---|---|---|---|---|---|
| UD-IQ4_XS | 131,072 | int8 | off | 119,928 | 7,176 | 241.3 | 22,023 |
| **UD-IQ4_XS** | **131,072** | **int8** | **on** | 119,928 | 7,176 | **250.4** | 22,036 |
| UD-IQ4_XS | 131,072 | fp16 | on | 119,927 | 5,717 | 230.7 | 22,075 |
| UD-Q4_K_XL | 131,072 | int8 | on | 119,927 | 6,597 | 209.4 | 22,099 |
| **UD-IQ4_XS** | **131,072** | **int8** | **on (Dec 7)** | 119,924 | 7,152 | **256.6** | same |
| **UD-Q4_K_XL** | **131,072** | **int8** | **on (Dec 7)** | 119,924 | 7,154 | **241.5** | same |
| **UD-IQ4_XS** | **262,144** | **int8** | **on (Dec 7)** | 233,813 | 6,545 | **249.0** | same |
| **UD-Q4_K_XL** | **262,144** | **int8** | **on (Dec 7)** | 233,812 | 6,188 | **219.9** | same |
| UD-IQ4_XS | 262,144 | int8 | off | 233,815 | 6,744 | 209.0 | 22,098 |
| UD-IQ4_XS | 262,144 | int8 | on | 233,815 | 6,762 | 212.2 | 22,116 |
| **UD-IQ4_XS** | **262,144** | **q4_0** | **on (Dec 5)** | 233,815 | 6,287 | **242.3** | 22,131 |

### What the numbers say

* **MTP (Dec 7 sidecar) adds +6.1% on UD-Q4_K_XL and +6.6–13% on UD-IQ4_XS**
  at 128K in a paired 6-run A/B, and at 256K **+13.6%** for IQ4_XS
  (219.1 → 249.0 tok/s) and **+7.2%** for Q4_K_XL (205.1 → 219.9 tok/s).
  Still not the ~1.3x seen on
  other builds: the expert cache already hits 99.8–99.9%, so the forward pass is
  no longer the bottleneck a drafter can fix.
* **fp16 KV is slower than int8** (7,176 → 5,717 prefill; 250.4 → 230.7 decode).
  The larger cache displaces expert-cache room. On 24 GB, "fp16 for quality" is
  a net loss.
* **`q4_0` KV at 256K is the fastest configuration measured**, +14% over int8,
  because the smaller K/V leaves more VRAM for hot experts. That trades a 4-bit
  value cache for speed, so it is a speed choice, not a quality one.
* **`UD-Q4_K_XL` stays usable at 128K** (6,597 / 209.4) because the expert cache
  absorbs the spill — unlike a plain mmap load, which collapses to 1.8k prefill.
* **Vision is effectively free.** 4/4 checks on a test image (invoice number,
  total, shape count, region), and text throughput is unchanged: 6,972 vs 7,176
  prefill, 253.4 vs 250.4 decode, +71 MiB VRAM.

### MTP draft layer (Dec 7 update)

The Dec 7 sidecar `MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf` (2,006,805,984 B,
SHA-256 `09ee7b…d7cf6`) replaces the Dec 5 one. Convert it with the shipped
`tools/mtp_qwen4_rt.py`; the runtime keeps the same VRAM footprint (MTP VRAM
928 → 926 MiB). The sidecar's `token_embd`/`output` tensors can be skipped
because the engine uses the main model's embedding and head (slim `mtp-rt`).

Paired A/B: 6 runs per arm, identical prompts (119,924 tokens at 128K; 233,813 at
256K), `--spec 3`, `--kv int8`, `--max-context` 131072 (128K) or 262144 (256K).
The 256K Q4_K_XL row uses a 233,812-token prompt.

| Build | MTP Dec 5 | MTP Dec 7 | Delta |
|---|---:|---:|---:|
| UD-Q4_K_XL | 227.6 tok/s | **241.5 tok/s** | +6.1% |
| UD-IQ4_XS | 227.0 tok/s | **256.6 tok/s** | +13.0% (5-run 240.7 → 256.6 = +6.6%) |
| UD-IQ4_XS @ 262,144 | 219.1 tok/s | **249.0 tok/s** | +13.6% |
| UD-Q4_K_XL @ 262,144 | 205.1 tok/s | **219.9 tok/s** | +7.2% |

Prefill is unchanged. The draft acceptance **rate** falls (76.6% → 65.3% and
76.8% → 61.0%) while proposals per request rise: the new drafter accepts longer
chains (drafts 2–3), which is exactly what raises the decode speed. Use the Q8_0
sidecar — the Q4_K sidecar is not supported by the converter (it requires Q8_0
experts).

### Context is not the limit; weights are

Qwen4-35B-A3B is a hybrid SSM + sparse-attention MoE: only 10 of 41 blocks are
full attention, so the KV cache grows slowly (20.0 KiB/token f16 — cross-checked
against the server: 149,248 × 20 KiB = 2,915 MiB, exactly the reported buffer).
On a 24 GB card the **weights** are the constraint, which is why the quant choice
decides everything, and why placement of the experts is worth more than any
sampling tweak.

---

## Use it

`configs/rtx4090-i9-13900k/launch.ps1` — dry-run by default, `-Run` to start.

| Profile | Build | Ctx | KV | MTP | Effort | Measured |
|---|---|---|---|---|---|---|
| **speed** | UD-IQ4_XS | 131,072 | int8 | on | off | 7,176 / **256.6** |
| **balanced** | UD-IQ4_XS | 262,144 | int8 | on | high | 6,545 / **249.0** |
| **quality** | UD-Q4_K_XL | 131,072 | int8 | on | xhigh | 6,597 / **241.5** |

```powershell
.\configs\rtx4090-i9-13900k\launch.ps1 -Profile speed              # print only
.\configs\rtx4090-i9-13900k\launch.ps1 -Profile balanced -Run      # start 256K
.\configs\rtx4090-i9-13900k\launch.ps1 -Profile quality -GgufDir 'D:\models\UD-Q4_K_XL' -Run
```

Two extra swaps worth knowing: `-kv q4_0` on the balanced profile reaches
242.3 tok/s at 256K, and `-effort xhigh` adds thinking depth without changing
per-token throughput.

Speed, balanced and quality rows above use the **Dec 7 MTP sidecar**
(2026-12-08 A/B). The `q4_0` 256K row in Results was measured with the Dec 5
sidecar and has not been re-measured with the new one.

---

## Traps found on this machine

All of these looked like "the model is slow" and were configuration, found in
the per-buffer breakdown of the logs.

1. **`--moe-cache-mib auto` allocates nothing when `--cpu-moe` is set.**
   13,902 MiB idle, no "MoE cache size" line, decode 54.7 tok/s. With an
   explicit size the cache is 11,995 MiB and decode rises to 89.1 tok/s.
2. **Automatic placement fails in both directions.** It once left 2,054 MiB on
   the GPU and pushed 17,501 MiB to host; another time it packed 23,290 MiB onto
   the GPU and left 88 MiB free, collapsing prefill to 68.9 tok/s.
3. **`--kv k8v4` is slow on Unsloth GGUF builds** (25.8 tok/s vs 58–64 for
   int8/fp16/q4_0, per upstream's own measurement). `k8v8` has no Qwen4 entry in
   the KV size table and should not be used for this model.
4. **Bigger ubatch is not always faster.** For an all-resident build, 2048 at
   128K leaves ~300 MiB free and prefill falls from ~7,200 to ~2,400 tok/s.
5. **Thinking can consume the whole budget.** The engine reports
   `the reply reached max tokens while still thinking`; set
   `reasoning_budget_tokens` when an answer is required.

---

## Method notes

* A unique nonce sits **before** the document, so no prefix cache can serve it.
* Prefill is timed to the first generated token of any kind. With thinking on,
  the first tokens are reasoning, so timing the first *answer* token would mark
  the end of thinking, not the start of prefill.
* Decode by differencing two run lengths was **discarded**: prefill variance is
  the same order as the decode window, which made it wrong by nearly 2x.
* One server at a time; VRAM confirmed free before each start.

## Not proven

One retrieval check at 256K and one vision check, not a scored quality
benchmark. `--ple q8` (21.8 GB engram, ~6% lower KLD) untested. 512K is outside
Qwen's envelope (262,144 reasoning + 131,072 answer).

---

## Attribution and license

* **Upstream:** [Niko1221/Strata](https://github.com/Niko1221/Strata) — model
  support, the `q4-lite` engine, installers, app and docs are all theirs.
  This fork changes none of it.
* **What this fork adds:** `configs/` only — hardware notes, the measurement
  matrix, and `launch.ps1`.
* **License:** MIT, inherited from upstream. See [LICENSE](LICENSE).
* **Getting Strata:** [Releases](https://github.com/Niko1221/Strata/releases/latest)
  or `irm https://github.com/Niko1221/Strata/releases/latest/download/install.ps1 | iex`.
* **Issues about the engine** belong upstream, not in this fork.
