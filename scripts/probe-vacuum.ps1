[CmdletBinding()]
param(
    [switch]$WriteProfile
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Python = Join-Path $RepoRoot 'python\.venv\Scripts\python.exe'

if (-not (Test-Path -LiteralPath $Python)) {
    throw 'Python virtual environment is absent. Run scripts/setup.ps1 first.'
}

$env:PYTHONPATH = Join-Path $RepoRoot 'python'
$Arguments = @('-m', 'vacuum_bridge.probe_device')
if ($WriteProfile) { $Arguments += '--write-profile' }

& $Python @Arguments
exit $LASTEXITCODE
