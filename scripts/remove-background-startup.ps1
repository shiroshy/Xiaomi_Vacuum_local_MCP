[CmdletBinding()]
param(
    [switch]$RemoveStoredTunnelKey
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$TaskName = 'XiaomiVacuumMcp'
$StatePath = Join-Path $RepoRoot 'config\tunnel\background-pids.json'
Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue

if (Test-Path -LiteralPath $StatePath) {
    $State = Get-Content -Raw -LiteralPath $StatePath | ConvertFrom-Json
    $Ids = @($State.listeners | ForEach-Object owningProcess) + @($State.tunnelRunner, $State.serverRunner, $State.bridgeRunner, $State.supervisor)
    foreach ($Id in $Ids | Where-Object { $_ } | Select-Object -Unique) {
        Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $StatePath -Force -ErrorAction SilentlyContinue
}

Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
if ($RemoveStoredTunnelKey) {
    Remove-Item -LiteralPath (Join-Path $RepoRoot 'config\tunnel\control-plane-key.dpapi') -Force -ErrorAction SilentlyContinue
}
Write-Host "Scheduled task '$TaskName' removed." -ForegroundColor Green
