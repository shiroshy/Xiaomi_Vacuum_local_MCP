[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^tunnel_[A-Za-z0-9]+$')]
    [string]$TunnelId,

    [string]$ApiKeyFile,

    [switch]$UseStoredKey
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Executable = Join-Path $RepoRoot 'tools\tunnel-client\tunnel-client.exe'
$ProfileDir = Join-Path $RepoRoot 'config\tunnel'
$StoredKeyPath = Join-Path $ProfileDir 'control-plane-key.dpapi'
$Profile = 'xiaomi-vacuum-local'
if (-not (Test-Path -LiteralPath $Executable)) {
    throw 'Run scripts/setup-secure-tunnel.ps1 first.'
}

$bridge = Invoke-RestMethod 'http://127.0.0.1:8765/health' -TimeoutSec 3
if ($bridge.status -ne 'ok' -or -not $bridge.configured) { throw 'Python bridge is not ready.' }
$server = Invoke-RestMethod 'http://127.0.0.1:5050/healthz' -TimeoutSec 3
if ($server.status -ne 'ok') { throw 'C# MCP server is not ready.' }

New-Item -ItemType Directory -Force -Path $ProfileDir | Out-Null
& $Executable init --force --sample sample_mcp_remote_no_auth --profile $Profile --profile-dir $ProfileDir --tunnel-id $TunnelId --mcp-server-url 'http://127.0.0.1:5050/mcp' --health-listen-addr '127.0.0.1:8080'
if ($LASTEXITCODE -ne 0) { throw 'tunnel-client profile creation failed.' }

$SecureKey = $null
if ($ApiKeyFile -and $UseStoredKey) {
    throw 'Use either -ApiKeyFile or -UseStoredKey, not both.'
}
if ($ApiKeyFile) {
    $ResolvedKeyFile = [IO.Path]::GetFullPath($ApiKeyFile)
    $AllowedKeyRoot = [IO.Path]::GetFullPath($ProfileDir + [IO.Path]::DirectorySeparatorChar)
    if (-not $ResolvedKeyFile.StartsWith($AllowedKeyRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The one-time API key file must be inside config/tunnel.'
    }
    if (-not (Test-Path -LiteralPath $ResolvedKeyFile -PathType Leaf)) {
        throw 'The one-time API key file was not found.'
    }

    $PlainKey = [IO.File]::ReadAllText($ResolvedKeyFile).Trim()
    if ($PlainKey -notmatch '^sk-[A-Za-z0-9_-]{20,}$') {
        throw 'The one-time file does not contain one valid OpenAI API key.'
    }
    $SecureKey = ConvertTo-SecureString $PlainKey -AsPlainText -Force
    $PlainKey = $null
    Remove-Item -LiteralPath $ResolvedKeyFile -Force
    Write-Host 'One-time API key file consumed and deleted.' -ForegroundColor DarkGray
}
elseif ($UseStoredKey) {
    if (-not (Test-Path -LiteralPath $StoredKeyPath -PathType Leaf)) {
        throw 'The DPAPI-protected tunnel key is missing. Run scripts/save-tunnel-key.ps1.'
    }
    try {
        $SecureKey = ConvertTo-SecureString ([IO.File]::ReadAllText($StoredKeyPath).Trim())
    }
    catch {
        throw 'The DPAPI-protected tunnel key cannot be decrypted by this Windows user.'
    }
}
else {
    $SecureKey = Read-Host 'OpenAI runtime API key (input hidden; not saved)' -AsSecureString
}

$Pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureKey)
try {
    $env:CONTROL_PLANE_API_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($Pointer)
    $DoctorOutput = & $Executable doctor --profile $Profile --profile-dir $ProfileDir --json 2>&1 | Out-String
    $DoctorExitCode = $LASTEXITCODE
    if ($DoctorExitCode -ne 0) {
        try {
            $DoctorResult = $DoctorOutput | ConvertFrom-Json
        }
        catch {
            throw 'tunnel-client doctor returned an unreadable failure.'
        }

        $FailedChecks = @($DoctorResult.failed_checks)
        if ($FailedChecks.Count -eq 1 -and $FailedChecks[0] -eq 'oauth_metadata') {
            Write-Warning 'OAuth metadata is intentionally absent for this private no-auth MCP target; continuing with tunnel readiness checks.'
        }
        else {
            throw "tunnel-client doctor failed: $($FailedChecks -join ', ')."
        }
    }
    else {
        Write-Host 'tunnel-client doctor passed.' -ForegroundColor DarkGray
    }
    Write-Host 'Starting tunnel; use /readyz to confirm readiness. Press Ctrl+C to stop it.' -ForegroundColor Green
    & $Executable run --profile $Profile --profile-dir $ProfileDir
    exit $LASTEXITCODE
}
finally {
    Remove-Item Env:CONTROL_PLANE_API_KEY -ErrorAction SilentlyContinue
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($Pointer)
}
