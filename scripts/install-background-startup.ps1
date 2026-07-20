[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^tunnel_[A-Za-z0-9]+$')]
    [string]$TunnelId
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Runner = Join-Path $PSScriptRoot 'run-background.ps1'
$StoredKey = Join-Path $RepoRoot 'config\tunnel\control-plane-key.dpapi'
$TaskName = 'XiaomiVacuumMcp'
if (-not (Test-Path -LiteralPath $StoredKey -PathType Leaf)) {
    throw 'Store the tunnel key first with scripts/save-tunnel-key.ps1.'
}

try { ConvertTo-SecureString ([IO.File]::ReadAllText($StoredKey).Trim()) | Out-Null }
catch { throw 'The DPAPI tunnel key is not readable by this Windows user.' }

$User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$Action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Runner`" -TunnelId `"$TunnelId`"" -WorkingDirectory $RepoRoot
$Trigger = New-ScheduledTaskTrigger -AtLogOn -User $User
$Principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Limited
$Settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Principal $Principal -Settings $Settings -Description 'Loopback Xiaomi vacuum MCP bridge, C# server, and OpenAI Secure MCP Tunnel.' -Force | Out-Null
Write-Host "Scheduled task '$TaskName' installed for $User." -ForegroundColor Green
