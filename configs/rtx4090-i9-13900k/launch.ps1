<#
    Launch Strata with one of the measured Qwen4-35B-A3B profiles.

    Dry run by default: prints the command and exits. Add -Run to start.
    One server at a time: this refuses to start if the port is already taken.

    Measured on: RTX 4090 24 GB, i9-13900K, 128 GB, Windows 11,
    Strata 0.2.27 / strata-q4-lite 0.1.74 (cuda13). See README.md.

    Examples
      .\launch.ps1 -Profile speed
      .\launch.ps1 -Profile balanced -Run
      .\launch.ps1 -Profile quality -GgufDir 'D:\models\UD-Q4_K_XL' -Run
#>
param(
    [ValidateSet('speed', 'balanced', 'quality')]
    [string]$Profile = 'speed',

    [string]$Model = '',        # defaults per profile
    [string]$GgufDir = '',      # a folder with the GGUF shards you already have
    [int]$Port = 18099,
    [ValidateSet('q4', 'q8')][string]$Ple = 'q4',
    [switch]$Run
)

$ErrorActionPreference = 'Stop'

$Strata = 'strata'
$cmd = Get-Command $Strata -ErrorAction SilentlyContinue
if (-not $cmd) { throw "The 'strata' command is not on PATH. Install Strata first." }

# Values below are the ones measured on this machine, not defaults.
$Profiles = @{
    speed = @{
        Model  = 'UD-IQ4_XS'
        Ctx    = 131072
        Kv     = 'int8'
        Effort = 'off'      # no thinking: fastest first token
        Mtp    = 'on'
        Why    = 'measured 7,176 prefill / 250.4 decode tok/s at 120K filled'
    }
    balanced = @{
        Model  = 'UD-IQ4_XS'
        Ctx    = 262144
        Kv     = 'int8'
        Effort = 'high'
        Mtp    = 'on'
        Why    = 'measured 6,762 prefill / 212.2 decode at 234K; q4_0 KV reaches 242.3'
    }
    quality = @{
        Model  = 'UD-Q4_K_XL'
        Ctx    = 131072
        Kv     = 'int8'
        Effort = 'xhigh'
        Mtp    = 'on'
        Why    = 'better quant (lower KLD); measured 6,597 prefill / 209.4 decode'
    }
}

$p = $Profiles[$Profile]
$model = if ($Model) { $Model } else { $p.Model }

$args = @(
    'install',
    '--family', 'qwen4-35b-a3b',
    '--model', $model,
    '--context', "$($p.Ctx)",
    '--kv', $p.Kv,
    '--ple', $Ple,
    '--effort', $p.Effort,
    '--mtp', $p.Mtp,
    '--parallel', '1',
    '--vram-reserve-mib', '1024',
    '--vision', 'no',
    '--port', "$Port",
    '--yes'
)
if ($GgufDir) { $args += @('--gguf-dir', $GgufDir) }

$free = 0
try { $free = [int](& nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits | Select-Object -First 1) } catch { }

Write-Host ''
Write-Host "Profile      : $Profile  ($($p.Why))" -ForegroundColor Cyan
Write-Host "Model        : $model"
Write-Host "Context      : $('{0:N0}' -f $p.Ctx) tokens   KV: $($p.Kv)   PLE: $Ple"
Write-Host "Effort / MTP : $($p.Effort) / $($p.Mtp)"
Write-Host "Port         : $Port"
if ($free) { Write-Host "Free VRAM    : $('{0:N0}' -f $free) MiB" }
Write-Host ''

$inUse = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
if ($inUse -and $Run) {
    Write-Host "Port $Port is in use (pid $($inUse[0].OwningProcess)). Stop that server first." -ForegroundColor Red
    exit 1
}
if ($free -and $free -lt 8000) {
    Write-Host "Only $free MiB free - another model is probably loaded." -ForegroundColor Yellow
}

Write-Host '--- command ---' -ForegroundColor Yellow
Write-Host ("{0} {1}" -f $Strata, ($args -join ' '))
Write-Host ''

if (-not $Run) {
    Write-Host 'DRY RUN: nothing started. Re-run with -Run.' -ForegroundColor Yellow
    exit 0
}

& $Strata @args
