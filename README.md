# Strata — with a measured Qwen4-35B-A3B setup for a 24 GB RTX 4090

This is a fork of [Niko1221/Strata](https://github.com/Niko1221/Strata). It adds
one thing: a **measured configuration** for Qwen4-35B-A3B on a specific machine,
plus the numbers behind every choice. The engine itself is unchanged.

👉 **[configs/rtx4090-i9-13900k](configs/rtx4090-i9-13900k/)** — hardware notes,
the full matrix, and `launch.ps1` with three profiles.

---

## Measured results

RTX 4090 24 GB · i9-13900K · 128 GB · Windows 11 · Strata 0.2.27 /
`strata-q4-lite` 0.1.74 (cuda13) · Unsloth GGUFs @ `85a51187…`

| Build | Ctx | KV | MTP | Prompt | Prefill tok/s | Decode tok/s | VRAM |
|---|---|---|---|---|---|---|---|
| UD-IQ4_XS | 131,072 | int8 | off | 119,928 | 7,176 | 241.3 | 22,023 |
| **UD-IQ4_XS** | **131,072** | **int8** | **on** | 119,928 | 7,176 | **250.4** | 22,036 |
| UD-IQ4_XS | 131,072 | fp16 | on | 119,927 | 5,717 | 230.7 | 22,075 |
| UD-Q4_K_XL | 131,072 | int8 | on | 119,927 | 6,597 | 209.4 | 22,099 |
| UD-IQ4_XS | 262,144 | int8 | off | 233,815 | 6,744 | 209.0 | 22,098 |
| UD-IQ4_XS | 262,144 | int8 | on | 233,815 | 6,762 | 212.2 | 22,116 |
| **UD-IQ4_XS** | **262,144** | **q4_0** | **on** | 233,815 | 6,287 | **242.3** | 22,131 |

What the numbers say, including where they disagree with the usual advice:

* **MTP adds only +3.8% at 128K and +1.5% at 256K.** The expert cache already
  hits 99.8–99.9%, so the forward pass is not the bottleneck a drafter can fix.
* **fp16 KV is slower than int8** (7,176 → 5,717 prefill). The extra cache
  displaces expert-cache room; on 24 GB, "fp16 for quality" is a net loss.
* **`q4_0` KV at 256K is the fastest configuration measured**, +14% over int8,
  because the smaller K/V leaves more VRAM for hot experts.
* **`UD-Q4_K_XL` stays usable at 128K** (6,597 / 209.4) because the expert cache
  absorbs the spill — unlike a plain mmap load, which collapses.

Reproduce it:

```powershell
.\configs\rtx4090-i9-13900k\launch.ps1 -Profile speed          # print the command
.\configs\rtx4090-i9-13900k\launch.ps1 -Profile balanced -Run  # start 256K
```

---

# Upstream Strata

Free, open source, and yours to run. Run large models on your own computer —
desktop or terminal — with no account.

## Models

| Model | Notes |
|---|---|
| **Qwen4-35B-A3B** | this fork's focus: 35B MoE, 1M context, vision, MTP |
| Qwen3.8-Flash-Next | |
| Tencent Hy4-Flash | |
| Qwen3.6-35B-A3B · Ornith-1.5-35B-A3B | |
| Inkling 2 Mini | |

## Install

Download the app for Windows, Linux or macOS from
[Releases](https://github.com/Niko1221/Strata/releases/latest), or run the
terminal installer:

```powershell
irm -TimeoutSec 120 https://github.com/Niko1221/Strata/releases/latest/download/install.ps1 | iex
strata launch
```

Docker (`unsloth`-style images), Homebrew and WinGet are covered in
[docs/INSTALL.md](docs/INSTALL.md).

## Hardware

| Supported | Guide |
|---|---|
| NVIDIA RTX 20 / 30 / 40 / 50 series | [NVIDIA setup](docs/INSTALL.md#what-you-need) |
| AMD RX 7700–7900, RX 9060–9070, AI PRO R9700 | [AMD setup](docs/AMD_HIP.md) |
| Intel Arc (Linux) | [Intel setup](docs/INTEL_ARC.md) |
| Apple Silicon M1 or newer | [Mac setup](docs/MAC.md) |
| NVIDIA DGX Spark, AMD Strix Halo | [docs](docs/) |

## Tools

`strata connect` prints the setup for Claude Code, Codex CLI, OpenCode,
oh-my-pi, Hermes Agent, OpenClaw and others, through the OpenAI- and
Anthropic-compatible APIs.

## Notes about this fork

* The engine, the installers and the defaults are **upstream's, unmodified**.
  This fork only adds `configs/`.
* Results above are from one machine. A configuration without numbers is a
  guess; the raw runs are under `configs/rtx4090-i9-13900k/` and the audit
  behind them is in a separate repository.
* MIT licensed, same as upstream. Full documentation:
  [docs](docs/) · [upstream repo](https://github.com/Niko1221/Strata).
