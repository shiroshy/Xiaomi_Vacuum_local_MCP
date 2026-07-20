[CmdletBinding()]
param(
    [string]$EnvFile = (Join-Path (Split-Path -Parent $PSScriptRoot) '.env')
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Python = Join-Path $RepoRoot 'python\.venv\Scripts\python.exe'
$Importer = Join-Path $RepoRoot 'python\vacuum_bridge\import_vacuum_token.py'
$StoredTunnelKey = Join-Path $RepoRoot 'config\tunnel\control-plane-key.dpapi'
$ResolvedEnvFile = [IO.Path]::GetFullPath($EnvFile)
$ExpectedEnvFile = [IO.Path]::GetFullPath((Join-Path $RepoRoot '.env'))
if ($ResolvedEnvFile -ne $ExpectedEnvFile) { throw 'Secrets may only be imported from the repository-root .env file.' }
if (-not (Test-Path -LiteralPath $ResolvedEnvFile -PathType Leaf)) { throw '.env was not found.' }
if (-not (Test-Path -LiteralPath $Python -PathType Leaf)) { throw 'Run scripts/setup.ps1 first.' }

$AllowedNames = @('XIAOMI_VACUUM_TOKEN', 'OPENAI_TUNNEL_API_KEY')
$Values = @{}
foreach ($Line in [IO.File]::ReadAllLines($ResolvedEnvFile)) {
    $Trimmed = $Line.Trim()
    if (-not $Trimmed -or $Trimmed.StartsWith('#')) { continue }
    $Separator = $Trimmed.IndexOf('=')
    if ($Separator -le 0) { throw 'Each non-comment .env line must use NAME=VALUE.' }
    $Name = $Trimmed.Substring(0, $Separator).Trim()
    $Value = $Trimmed.Substring($Separator + 1).Trim()
    if ($Value.Length -ge 2 -and (($Value[0] -eq '"' -and $Value[-1] -eq '"') -or ($Value[0] -eq "'" -and $Value[-1] -eq "'"))) {
        $Value = $Value.Substring(1, $Value.Length - 2)
    }
    if ($Name -notin $AllowedNames) { throw "Unknown secret name '$Name'." }
    if ($Values.ContainsKey($Name)) { throw "Duplicate secret name '$Name'." }
    $Values[$Name] = $Value
}

foreach ($Name in $AllowedNames) {
    if (-not $Values.ContainsKey($Name) -or -not $Values[$Name]) { throw "Missing value for $Name." }
}
if ($Values.XIAOMI_VACUUM_TOKEN -notmatch '^[0-9A-Fa-f]{32}$') { throw 'XIAOMI_VACUUM_TOKEN must be 32 hexadecimal characters.' }
if ($Values.OPENAI_TUNNEL_API_KEY -notmatch '^sk-[A-Za-z0-9_-]{20,}$') { throw 'OPENAI_TUNNEL_API_KEY has an invalid format.' }

$TunnelCiphertext = ConvertFrom-SecureString (ConvertTo-SecureString $Values.OPENAI_TUNNEL_API_KEY -AsPlainText -Force)
$env:XIAOMI_VACUUM_IMPORT_TOKEN = $Values.XIAOMI_VACUUM_TOKEN
try {
    & $Python $Importer
    if ($LASTEXITCODE -ne 0) { throw 'Vacuum token import failed.' }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $StoredTunnelKey) | Out-Null
    [IO.File]::WriteAllText($StoredTunnelKey, $TunnelCiphertext, [Text.UTF8Encoding]::new($false))
    ConvertTo-SecureString ([IO.File]::ReadAllText($StoredTunnelKey)) | Out-Null
    Remove-Item -LiteralPath $ResolvedEnvFile -Force
}
finally {
    Remove-Item Env:XIAOMI_VACUUM_IMPORT_TOKEN -ErrorAction SilentlyContinue
    $Values.Clear()
    $TunnelCiphertext = $null
}

Write-Host 'Both secrets imported into protected Windows storage; .env deleted.' -ForegroundColor Green
