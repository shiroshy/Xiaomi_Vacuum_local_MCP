[CmdletBinding()]
param(
    [switch]$AllowMovement
)

$ErrorActionPreference = 'Continue'
$BaseUri = 'http://127.0.0.1:8765'

function Invoke-RecordedRequest {
    param([string]$Method, [string]$Path)
    $Command = "$Method $BaseUri$Path"
    $Stdout = ''
    $Stderr = ''
    $ExitCode = 0
    $Response = $null
    try {
        $Response = Invoke-RestMethod -Method $Method -Uri "$BaseUri$Path" -TimeoutSec 20
        $Stdout = $Response | ConvertTo-Json -Depth 8 -Compress
    }
    catch {
        $ExitCode = 1
        $Stderr = $_.Exception.Message
    }
    $Record = [pscustomobject]@{
        command = $Command
        exitCode = $ExitCode
        stdout = if ($Stdout.Length -gt 500) { $Stdout.Substring(0, 500) + '...' } else { $Stdout }
        stderr = if ($Stderr.Length -gt 500) { $Stderr.Substring(0, 500) + '...' } else { $Stderr }
        result = if ($ExitCode -eq 0) { 'success' } else { 'failed' }
    } | ConvertTo-Json -Compress
    Write-Host $Record
    return [pscustomobject]@{ ExitCode = $ExitCode; Response = $Response }
}

$Before = Invoke-RecordedRequest GET '/status'
if ($Before.ExitCode -ne 0) { exit 1 }
$Locate = Invoke-RecordedRequest POST '/locate'
$AfterLocate = Invoke-RecordedRequest GET '/status'
Write-Host ([pscustomobject]@{
    operation = 'locate'
    stateBefore = $Before.Response.state
    stateAfter = $AfterLocate.Response.state
    stateChanged = $Before.Response.state -ne $AfterLocate.Response.state
} | ConvertTo-Json -Compress)

if (-not $AllowMovement) {
    Write-Warning 'Movement test skipped. Re-run with -AllowMovement only after checking the physical area.'
    exit 0
}

$Start = $null
if ($Before.Response.is_cleaning) {
    Write-Host ([pscustomobject]@{ operation = 'start'; result = 'skipped_already_cleaning'; stateBefore = $Before.Response.state; stateChanged = $false } | ConvertTo-Json -Compress)
    $AfterStart = $Before
    $StartConfirmed = $true
}
else {
    $Start = Invoke-RecordedRequest POST '/start'
    Start-Sleep -Seconds 5
    $AfterStart = Invoke-RecordedRequest GET '/status'
    $Started = [bool]$AfterStart.Response.is_cleaning
    $StartConfirmed = $Started
    Write-Host ([pscustomobject]@{ operation = 'start'; stateBefore = $Before.Response.state; stateAfter = $AfterStart.Response.state; stateChanged = $Before.Response.state -ne $AfterStart.Response.state; confirmedCleaning = $Started } | ConvertTo-Json -Compress)
    if (-not $Started) { Write-Error 'Start was not confirmed by device status.' }
}
$Pause = Invoke-RecordedRequest POST '/pause'
Start-Sleep -Seconds 2
$AfterPause = Invoke-RecordedRequest GET '/status'
$Paused = -not [bool]$AfterPause.Response.is_cleaning
Write-Host ([pscustomobject]@{ operation = 'pause'; stateBefore = $AfterStart.Response.state; stateAfter = $AfterPause.Response.state; stateChanged = $AfterStart.Response.state -ne $AfterPause.Response.state; confirmedPaused = $Paused } | ConvertTo-Json -Compress)
if (-not $Paused) { Write-Error 'Pause was not confirmed by device status.' }
$Dock = Invoke-RecordedRequest POST '/dock'
Start-Sleep -Seconds 5
$AfterDock = Invoke-RecordedRequest GET '/status'
$DockConfirmed = [bool]$AfterDock.Response.is_returning -or [bool]$AfterDock.Response.is_docked
Write-Host ([pscustomobject]@{ operation = 'dock'; stateBefore = $AfterPause.Response.state; stateAfter = $AfterDock.Response.state; stateChanged = $AfterPause.Response.state -ne $AfterDock.Response.state; confirmedReturningOrDocked = $DockConfirmed } | ConvertTo-Json -Compress)
if (-not $DockConfirmed) { Write-Error 'Dock/return was not confirmed by device status.' }

if (@($Locate, $AfterLocate, $Start, $AfterStart, $Pause, $AfterPause, $Dock, $AfterDock).ExitCode -contains 1 -or -not $StartConfirmed -or -not $Paused -or -not $DockConfirmed) { exit 1 }
