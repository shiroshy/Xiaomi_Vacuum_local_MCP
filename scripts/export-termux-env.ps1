[CmdletBinding()]
param(
    [string]$SourceRepository,
    [string]$OutputFile,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $SourceRepository) { $SourceRepository = $RepoRoot }
if (-not $OutputFile) { $OutputFile = Join-Path $RepoRoot '.env' }

$SourceRoot = [IO.Path]::GetFullPath($SourceRepository)
$ResolvedOutput = [IO.Path]::GetFullPath($OutputFile)
$Python = Join-Path $SourceRoot 'python\.venv\Scripts\python.exe'
$Config = Join-Path $SourceRoot 'config\local.settings.json'
$Exporter = Join-Path $RepoRoot 'python\vacuum_bridge\export_termux_env.py'

if (-not (Test-Path -LiteralPath $Python -PathType Leaf)) {
    throw "Windows Python environment was not found in '$SourceRoot'. Run scripts/setup.ps1 there first."
}
if (-not (Test-Path -LiteralPath $Config -PathType Leaf)) {
    throw "Local vacuum configuration was not found in '$SourceRoot'."
}
if (Test-Path -LiteralPath $ResolvedOutput -PathType Container) {
    throw 'OutputFile must be a file path.'
}
if ((Test-Path -LiteralPath $ResolvedOutput -PathType Leaf) -and -not $Force) {
    throw "Output file already exists. Use -Force to replace it."
}

& $Python $Exporter --config $Config --output $ResolvedOutput
if ($LASTEXITCODE -ne 0) { throw 'Termux .env export failed.' }

Write-Host "Created Termux configuration: $ResolvedOutput" -ForegroundColor Green
Write-Host 'The file is ignored by Git. Transfer it to the repository root on the phone and run chmod 600 .env.'
