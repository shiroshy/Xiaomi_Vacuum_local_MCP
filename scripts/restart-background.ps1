[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$TaskName = 'XiaomiVacuumMcp'
$StatePath = Join-Path $RepoRoot 'config\tunnel\background-pids.json'
if (-not (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
    throw "Scheduled task '$TaskName' is not installed."
}

Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath $StatePath) {
    $State = Get-Content -Raw -LiteralPath $StatePath | ConvertFrom-Json
    $Ids = @($State.listeners | ForEach-Object owningProcess) + @($State.tunnelRunner, $State.serverRunner, $State.bridgeRunner, $State.supervisor)
    foreach ($Id in $Ids | Where-Object { $_ } | Select-Object -Unique) {
        Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue
    }
}

$Deadline = (Get-Date).AddSeconds(20)
do {
    $Listeners = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object LocalPort -in 5050, 8080, 8765
    if (-not $Listeners) { break }
    Start-Sleep -Milliseconds 500
} while ((Get-Date) -lt $Deadline)
if ($Listeners) { throw 'Managed loopback ports did not stop in time.' }

Start-ScheduledTask -TaskName $TaskName
$Deadline = (Get-Date).AddSeconds(180)
do {
    try {
        $Bridge = Invoke-RestMethod 'http://127.0.0.1:8765/health' -TimeoutSec 3
        $Server = Invoke-RestMethod 'http://127.0.0.1:5050/healthz' -TimeoutSec 3
        $Tunnel = Invoke-WebRequest 'http://127.0.0.1:8080/readyz' -UseBasicParsing -TimeoutSec 3
        if ($Bridge.status -eq 'ok' -and $Server.status -eq 'ok' -and $Tunnel.StatusCode -eq 200) { break }
    }
    catch { }
    Start-Sleep -Milliseconds 750
} while ((Get-Date) -lt $Deadline)
if (-not $Tunnel -or $Tunnel.StatusCode -ne 200) { throw 'Background chain did not become ready in time.' }
Write-Host 'Background bridge, MCP server, and tunnel are ready.' -ForegroundColor Green
