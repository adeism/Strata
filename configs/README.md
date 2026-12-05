# Configurations

Measured, machine-specific configurations for models this project runs. Each
folder documents the hardware it was measured on, the numbers behind every
setting, and the traps that were found along the way.

| Configuration | Hardware | Engine |
|---|---|---|
| [rtx4090-i9-13900k](rtx4090-i9-13900k/) | RTX 4090 24 GB, i9-13900K, 128 GB, Windows 11 | `strata-q4-lite` 0.1.74 (cuda13) |

These are documentation and launchers only. They do not patch the engine, and
they do not change any default: they call `strata install` with the flags that
were measured to work on that machine.

If you want to contribute a configuration, include the hardware, the exact
command, one measured throughput row per setting, and anything that failed.
A configuration without numbers is a guess.
