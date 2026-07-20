[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$MiioCli = Join-Path $RepoRoot 'python\.venv\Scripts\miiocli.exe'

if (-not (Test-Path -LiteralPath $MiioCli)) {
    throw 'Run scripts/setup.ps1 first.'
}

Write-Host '=== miiocli discover (UDP 54321 broadcast) ==='
& $MiioCli discover
Write-Host "exit code: $LASTEXITCODE"

Write-Host '=== arp -a ==='
& arp -a
Write-Host "exit code: $LASTEXITCODE"

Write-Host '=== Get-NetNeighbor ==='
Get-NetNeighbor -AddressFamily IPv4 |
    Sort-Object InterfaceAlias, IPAddress |
    Select-Object InterfaceAlias, IPAddress, LinkLayerAddress, State |
    Format-Table -AutoSize
