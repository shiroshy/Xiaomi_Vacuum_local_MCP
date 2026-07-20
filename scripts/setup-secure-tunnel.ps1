[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$InstallRoot = Join-Path $RepoRoot 'tools\tunnel-client'
$WorkRoot = Join-Path $RepoRoot 'work\tunnel-install'
$Architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture
if ($Architecture -ne [System.Runtime.InteropServices.Architecture]::X64) {
    throw "This installer currently expects Windows x64; detected $Architecture."
}

$Headers = @{ 'User-Agent' = 'XiaomiVacuumMcp-setup' }
$Release = Invoke-RestMethod -Headers $Headers 'https://api.github.com/repos/openai/tunnel-client/releases/latest'
$AssetName = "tunnel-client-$($Release.tag_name)-windows-amd64.zip"
$Asset = $Release.assets | Where-Object name -eq $AssetName | Select-Object -First 1
$SumsAsset = $Release.assets | Where-Object name -eq 'SHA256SUMS.txt' | Select-Object -First 1
if (-not $Asset -or -not $SumsAsset) { throw 'Expected official Windows asset or checksums file is missing.' }

New-Item -ItemType Directory -Force -Path $WorkRoot | Out-Null
$Archive = Join-Path $WorkRoot $AssetName
$Sums = Join-Path $WorkRoot 'SHA256SUMS.txt'
Invoke-WebRequest -Headers $Headers -Uri $Asset.browser_download_url -OutFile $Archive
Invoke-WebRequest -Headers $Headers -Uri $SumsAsset.browser_download_url -OutFile $Sums

$ExpectedLine = Get-Content -LiteralPath $Sums | Where-Object { $_ -match "\s$([regex]::Escape($AssetName))$" } | Select-Object -First 1
if (-not $ExpectedLine) { throw "No checksum published for $AssetName." }
$ExpectedHash = ($ExpectedLine -split '\s+')[0].ToUpperInvariant()
$ActualHash = (Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash
if ($ActualHash -ne $ExpectedHash) { throw 'Official tunnel-client archive checksum mismatch.' }

New-Item -ItemType Directory -Force -Path $InstallRoot | Out-Null
Expand-Archive -LiteralPath $Archive -DestinationPath $InstallRoot -Force
$Executable = Get-ChildItem -LiteralPath $InstallRoot -Recurse -Filter 'tunnel-client.exe' | Select-Object -First 1
if (-not $Executable) { throw 'tunnel-client.exe was not found in the verified archive.' }

Write-Host "Installed official tunnel-client $($Release.tag_name)" -ForegroundColor Green
Write-Host "SHA256: $ActualHash"
Write-Host "Executable: $($Executable.FullName)"
& $Executable.FullName --version
exit $LASTEXITCODE
