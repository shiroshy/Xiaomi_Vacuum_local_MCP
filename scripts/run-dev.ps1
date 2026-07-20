[CmdletBinding()]
param(
    [switch]$Fake
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$BridgeScript = Join-Path $PSScriptRoot 'run-bridge.ps1'
$ServerScript = Join-Path $PSScriptRoot 'run-server.ps1'
$BridgeArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $BridgeScript)
if ($Fake) { $BridgeArgs += '-Fake' }

$Bridge = $null
$Server = $null
try {
    if ($Fake) { $env:XIAOMI_VACUUM_FAKE = '1' }
    $Bridge = Start-Process powershell -ArgumentList $BridgeArgs -WindowStyle Hidden -PassThru
    $BridgeReady = $false
    foreach ($Attempt in 1..30) {
        try {
            $Health = Invoke-RestMethod 'http://127.0.0.1:8765/health' -TimeoutSec 1
            if ($Health.status -eq 'ok' -and $Health.configured) {
                $BridgeReady = $true
                break
            }
        }
        catch { Start-Sleep -Milliseconds 250 }
    }
    if (-not $BridgeReady) { throw 'Python bridge did not become ready (profile/token may be incomplete).' }

    $Server = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ServerScript) -WindowStyle Hidden -PassThru
    Remove-Item Env:XIAOMI_VACUUM_FAKE -ErrorAction SilentlyContinue
    $ServerReady = $false
    foreach ($Attempt in 1..60) {
        try {
            Invoke-RestMethod 'http://127.0.0.1:5050/healthz' -TimeoutSec 1 | Out-Null
            $ServerReady = $true
            break
        }
        catch { Start-Sleep -Milliseconds 250 }
    }
    if (-not $ServerReady) { throw 'C# MCP server did not become ready.' }

    Write-Host "Python bridge: http://127.0.0.1:8765 (configured=$($Health.configured))" -ForegroundColor Green
    Write-Host 'MCP endpoint:  http://127.0.0.1:5050/mcp' -ForegroundColor Green
    Write-Host 'Press Ctrl+C to stop both processes.'
    while (-not $Bridge.HasExited -and -not $Server.HasExited) { Start-Sleep -Seconds 1 }
}
finally {
    Remove-Item Env:XIAOMI_VACUUM_FAKE -ErrorAction SilentlyContinue
    foreach ($Process in @($Server, $Bridge)) {
        if ($null -ne $Process -and -not $Process.HasExited) {
            Stop-Process -Id $Process.Id -ErrorAction SilentlyContinue
            $Process.WaitForExit(5000) | Out-Null
        }
    }
}
