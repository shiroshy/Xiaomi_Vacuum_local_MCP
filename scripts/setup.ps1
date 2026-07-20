[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$VenvPython = Join-Path $RepoRoot 'python\.venv\Scripts\python.exe'
$Requirements = Join-Path $RepoRoot 'python\vacuum_bridge\requirements.txt'
$Solution = Join-Path $RepoRoot 'XiaomiVacuumMcp.sln'

$DotNet = (Get-Command dotnet -ErrorAction SilentlyContinue).Source
$HasDotNet10 = $false
if ($DotNet) {
    $HasDotNet10 = [bool]((& $DotNet --list-sdks) | Where-Object { [version](($_ -split ' ')[0]) -ge [version]'10.0' })
}
if (-not $HasDotNet10) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw '.NET SDK 10 is required and winget is unavailable.'
    }
    & winget install --id Microsoft.DotNet.SDK.10 --exact --source winget --accept-source-agreements --accept-package-agreements --silent --disable-interactivity
    if ($LASTEXITCODE -ne 0) { throw '.NET SDK 10 installation failed.' }

    $DotNet = (Get-Command dotnet -ErrorAction SilentlyContinue).Source
    if (-not $DotNet -and (Test-Path -LiteralPath "$env:ProgramFiles\dotnet\dotnet.exe")) {
        $DotNet = "$env:ProgramFiles\dotnet\dotnet.exe"
    }
    if (-not $DotNet -or -not ((& $DotNet --list-sdks) | Where-Object { [version](($_ -split ' ')[0]) -ge [version]'10.0' })) {
        throw '.NET SDK 10 installation completed but the SDK is not available in this session.'
    }
}

if (-not (Get-Command py -ErrorAction SilentlyContinue)) {
    throw 'Python Launcher (py) is required.'
}

& py -3.12 --version *> $null
if ($LASTEXITCODE -ne 0) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'Python 3.12 is missing and winget is unavailable.'
    }
    & winget install --id Python.Python.3.12 --exact --source winget --accept-source-agreements --accept-package-agreements --silent --disable-interactivity
    if ($LASTEXITCODE -ne 0) { throw 'Python 3.12 installation failed.' }
}

if (-not (Test-Path -LiteralPath $VenvPython)) {
    & py -3.12 -m venv (Join-Path $RepoRoot 'python\.venv')
    if ($LASTEXITCODE -ne 0) { throw 'Virtual environment creation failed.' }
}

& $VenvPython -m pip install --upgrade pip
if ($LASTEXITCODE -ne 0) { throw 'pip upgrade failed.' }
& $VenvPython -m pip install -r $Requirements
if ($LASTEXITCODE -ne 0) { throw 'Python dependency installation failed.' }

& $DotNet restore $Solution
if ($LASTEXITCODE -ne 0) { throw 'dotnet restore failed.' }
& $DotNet build $Solution --no-restore
if ($LASTEXITCODE -ne 0) { throw 'dotnet build failed.' }

Write-Host 'Setup complete.' -ForegroundColor Green
