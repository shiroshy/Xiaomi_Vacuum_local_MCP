[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ApiKeyFile
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$ProfileDir = Join-Path $RepoRoot 'config\tunnel'
$StoredKeyPath = Join-Path $ProfileDir 'control-plane-key.dpapi'
New-Item -ItemType Directory -Force -Path $ProfileDir | Out-Null

$ResolvedKeyFile = [IO.Path]::GetFullPath($ApiKeyFile)
$AllowedKeyRoot = [IO.Path]::GetFullPath($ProfileDir + [IO.Path]::DirectorySeparatorChar)
if (-not $ResolvedKeyFile.StartsWith($AllowedKeyRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The one-time API key file must be inside config/tunnel.'
}
if (-not (Test-Path -LiteralPath $ResolvedKeyFile -PathType Leaf)) {
    throw 'The one-time API key file was not found.'
}

$PlainKey = $null
$Pointer = [IntPtr]::Zero
try {
    $PlainKey = [IO.File]::ReadAllText($ResolvedKeyFile).Trim()
    if ($PlainKey -notmatch '^sk-[A-Za-z0-9_-]{20,}$') {
        throw 'The one-time file does not contain one valid OpenAI API key.'
    }

    $SecureKey = ConvertTo-SecureString $PlainKey -AsPlainText -Force
    $Ciphertext = ConvertFrom-SecureString $SecureKey
    [IO.File]::WriteAllText($StoredKeyPath, $Ciphertext, [Text.UTF8Encoding]::new($false))

    $RoundTrip = ConvertTo-SecureString ([IO.File]::ReadAllText($StoredKeyPath))
    $Pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($RoundTrip)
    $Verified = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($Pointer)
    if ($Verified -ne $PlainKey) { throw 'DPAPI round-trip verification failed.' }
}
finally {
    if ($Pointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($Pointer) }
    $PlainKey = $null
    $Verified = $null
    Remove-Item -LiteralPath $ResolvedKeyFile -Force -ErrorAction SilentlyContinue
}

Write-Host 'Tunnel API key stored with current-user DPAPI; one-time plaintext file deleted.' -ForegroundColor Green
