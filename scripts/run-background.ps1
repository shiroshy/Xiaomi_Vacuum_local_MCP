[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^tunnel_[A-Za-z0-9]+$')]
    [string]$TunnelId
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$LogDir = Join-Path $RepoRoot 'logs\background'
$StatePath = Join-Path $RepoRoot 'config\tunnel\background-pids.json'
$BridgeScript = Join-Path $PSScriptRoot 'run-bridge.ps1'
$ServerScript = Join-Path $PSScriptRoot 'run-server.ps1'
$TunnelScript = Join-Path $PSScriptRoot 'run-secure-tunnel.ps1'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

$Mutex = [Threading.Mutex]::new($false, 'Local\XiaomiVacuumMcpBackground')
if (-not $Mutex.WaitOne(0)) { exit 0 }

function Write-SupervisorLog([string]$Message) {
    Add-Content -LiteralPath (Join-Path $LogDir 'supervisor.log') -Value "$(Get-Date -Format o) $Message"
}

function Wait-HttpReady([string]$Url, [int]$Seconds) {
    $Deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $Deadline) {
        try {
            $Response = Invoke-WebRequest $Url -UseBasicParsing -TimeoutSec 3
            if ($Response.StatusCode -eq 200) { return $true }
        }
        catch { }
        Start-Sleep -Milliseconds 750
    }
    return $false
}

function Stop-ManagedProcesses([System.Diagnostics.Process[]]$Processes) {
    $PortOwners = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
        Where-Object LocalPort -in 5050, 8080, 8765 |
        Select-Object -ExpandProperty OwningProcess -Unique
    foreach ($Id in @($PortOwners) + @($Processes | Where-Object { $_ } | Select-Object -ExpandProperty Id)) {
        if ($Id -and $Id -ne $PID) { Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue }
    }
}

try {
    while ($true) {
        $Bridge = $null
        $Server = $null
        $Tunnel = $null
        try {
            Write-SupervisorLog 'Starting local vacuum chain.'
            $Bridge = Start-Process powershell.exe -ArgumentList @('-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File',('"' + $BridgeScript + '"')) -WindowStyle Hidden -RedirectStandardOutput (Join-Path $LogDir 'bridge.out.log') -RedirectStandardError (Join-Path $LogDir 'bridge.err.log') -PassThru
            if (-not (Wait-HttpReady 'http://127.0.0.1:8765/health' 60)) { throw 'Bridge readiness timed out.' }

            $Server = Start-Process powershell.exe -ArgumentList @('-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File',('"' + $ServerScript + '"')) -WindowStyle Hidden -RedirectStandardOutput (Join-Path $LogDir 'server.out.log') -RedirectStandardError (Join-Path $LogDir 'server.err.log') -PassThru
            if (-not (Wait-HttpReady 'http://127.0.0.1:5050/healthz' 60)) { throw 'Server readiness timed out.' }

            $Tunnel = Start-Process powershell.exe -ArgumentList @('-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File',('"' + $TunnelScript + '"'),'-TunnelId',$TunnelId,'-UseStoredKey') -WindowStyle Hidden -RedirectStandardOutput (Join-Path $LogDir 'tunnel.out.log') -RedirectStandardError (Join-Path $LogDir 'tunnel.err.log') -PassThru
            if (-not (Wait-HttpReady 'http://127.0.0.1:8080/readyz' 120)) { throw 'Tunnel readiness timed out.' }

            $PortProcesses = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
                Where-Object LocalPort -in 5050, 8080, 8765 |
                Select-Object LocalPort, OwningProcess
            [pscustomobject]@{
                supervisor = $PID
                bridgeRunner = $Bridge.Id
                serverRunner = $Server.Id
                tunnelRunner = $Tunnel.Id
                listeners = @($PortProcesses)
                readyAt = (Get-Date).ToString('o')
            } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $StatePath -Encoding utf8
            Write-SupervisorLog 'Chain ready on loopback; tunnel polling active.'

            $ReadinessFailures = 0
            while (-not $Bridge.HasExited -and -not $Server.HasExited -and -not $Tunnel.HasExited) {
                if (Wait-HttpReady 'http://127.0.0.1:8080/readyz' 5) { $ReadinessFailures = 0 }
                else { $ReadinessFailures++ }
                if ($ReadinessFailures -ge 6) { throw 'Tunnel remained unready for 30 seconds.' }
                Start-Sleep -Seconds 5
            }
            throw 'A managed process exited.'
        }
        catch {
            Write-SupervisorLog "Restarting chain after error: $($_.Exception.Message)"
        }
        finally {
            Stop-ManagedProcesses @($Tunnel, $Server, $Bridge)
            Remove-Item -LiteralPath $StatePath -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 10
    }
}
finally {
    $Mutex.ReleaseMutex()
    $Mutex.Dispose()
}
