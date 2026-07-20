[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
& dotnet run --project (Join-Path $RepoRoot 'src\XiaomiVacuumMcp.Server\XiaomiVacuumMcp.Server.csproj') --no-launch-profile
exit $LASTEXITCODE
