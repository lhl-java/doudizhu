param(
    [string]$HttpAddr = ":18082",
    [string]$TcpAddr = ":19200",
    [string]$WsAddr = ":19201",
    [string]$PlatformUrl = "",
    [string]$PlatformKey = "",
    [string]$TicketSecret = ""
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$serverDir = Join-Path $root "server-ddz"

Push-Location $serverDir
try {
    $argsList = @(
        "run", "./cmd/ddz-battle",
        "-http", $HttpAddr,
        "-tcp", $TcpAddr,
        "-ws", $WsAddr
    )
    if ($PlatformUrl) { $argsList += @("-platform-url", $PlatformUrl) }
    if ($PlatformKey) { $argsList += @("-platform-key", $PlatformKey) }
    if ($TicketSecret) { $argsList += @("-ticket-secret", $TicketSecret) }

    Write-Host "==> Starting standalone multiplayer Doudizhu battle server..." -ForegroundColor Cyan
    & go @argsList
} finally {
    Pop-Location
}
