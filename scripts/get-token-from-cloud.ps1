[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Python = Join-Path $RepoRoot 'python\.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $Python)) { throw 'Run scripts/setup.ps1 first.' }

$env:PYTHONPATH = Join-Path $RepoRoot 'python'
& $Python -m vacuum_bridge.cloud_token
exit $LASTEXITCODE
