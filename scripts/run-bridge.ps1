[CmdletBinding()]
param(
    [switch]$Fake
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Python = Join-Path $RepoRoot 'python\.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $Python)) { throw 'Run scripts/setup.ps1 first.' }

$env:PYTHONPATH = Join-Path $RepoRoot 'python'
if ($Fake) { $env:XIAOMI_VACUUM_FAKE = '1' }
try {
    & $Python -m uvicorn vacuum_bridge.bridge:app --host 127.0.0.1 --port 8765 --no-access-log
    exit $LASTEXITCODE
}
finally {
    Remove-Item Env:XIAOMI_VACUUM_FAKE -ErrorAction SilentlyContinue
}
