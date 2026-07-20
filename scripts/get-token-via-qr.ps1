[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Python = Join-Path $RepoRoot 'python\.venv\Scripts\python.exe'
$Extractor = Join-Path $RepoRoot 'work\xiaomi-token-extractor'
$PinnedCommit = 'c4db715dace9806e905153c2977608873e8ab7c9'
if (-not (Test-Path -LiteralPath $Python)) { throw 'Run scripts/setup.ps1 first.' }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'Git is required.' }

if (-not (Test-Path -LiteralPath (Join-Path $Extractor '.git'))) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Extractor) | Out-Null
    & git clone --no-checkout https://github.com/PiotrMachowski/Xiaomi-cloud-tokens-extractor.git $Extractor
    if ($LASTEXITCODE -ne 0) { throw 'Unable to clone Xiaomi token extractor.' }
}
& git -C $Extractor fetch --depth 1 origin $PinnedCommit
if ($LASTEXITCODE -ne 0) { throw 'Unable to fetch the reviewed extractor revision.' }
& git -C $Extractor checkout --detach --force $PinnedCommit
if ($LASTEXITCODE -ne 0) { throw 'Unable to select the reviewed extractor revision.' }
if ((& git -C $Extractor rev-parse HEAD) -ne $PinnedCommit) { throw 'Extractor revision verification failed.' }

$env:PYTHONPATH = Join-Path $RepoRoot 'python'
try {
    & $Python -m vacuum_bridge.qr_token
    exit $LASTEXITCODE
}
finally {
    Remove-Item Env:PYTHONPATH -ErrorAction SilentlyContinue
}
