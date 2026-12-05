param(
    [int]$Clients = 1,
    [int]$HttpPort = 18086,
    [int]$TcpPort = 19200,
    [int]$WsPort = 19201,
    [switch]$ServerOnly
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$pcDir = Join-Path $root 'client\Builds\PC'
$pcExe = Join-Path $pcDir 'DoudizhuOnline.exe'
$cfgPath = Join-Path $pcDir 'DoudizhuOnline_Data\StreamingAssets\ddz-runtime-config.json'
$srvExe = Join-Path $root 'dist\server\ddz-battle.exe'
$artDir = Join-Path $root 'dist\cdn-art\DdzArt'
$dataFile = Join-Path $root 'run\ddz_state.json'
$baseUrl = "http://127.0.0.1:$HttpPort"

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $srvExe), (Split-Path -Parent $dataFile) | Out-Null

# 1. Check if ddz-battle is already healthy on HttpPort
$alreadyUp = $false
try {
    $r = Invoke-WebRequest -Uri "$baseUrl/healthz" -TimeoutSec 2 -UseBasicParsing
    if ($r.StatusCode -eq 200 -and $r.Content -match '"service":"ddz-battle"') {
        $alreadyUp = $true
        Write-Host "==> ddz-battle server already running at $baseUrl" -ForegroundColor Green
    }
} catch {}

if (-not $alreadyUp) {
    if (-not (Test-Path $srvExe)) {
        Write-Host "==> Building ddz-battle server..." -ForegroundColor Cyan
        Push-Location (Join-Path $root 'server-ddz')
        try { go build -o $srvExe ./cmd/ddz-battle } finally { Pop-Location }
    }
    $srvArgs = @('-http', ":$HttpPort", '-tcp', ":$TcpPort", '-ws', ":$WsPort", '-data-file', $dataFile)
    if (Test-Path $artDir) { $srvArgs += @('-art-dir', $artDir) }
    Write-Host "==> Starting ddz-battle at $baseUrl (TCP :$TcpPort / WS :$WsPort)..." -ForegroundColor Cyan
    Start-Process -FilePath $srvExe -ArgumentList $srvArgs -WorkingDirectory $root | Out-Null

    $ok = $false
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 300
        try {
            $r = Invoke-WebRequest -Uri "$baseUrl/healthz" -TimeoutSec 2 -UseBasicParsing
            if ($r.StatusCode -eq 200 -and $r.Content -match '"service":"ddz-battle"') { $ok = $true; break }
        } catch {}
    }
    if (-not $ok) { throw "ddz-battle failed to start on $baseUrl (port may be occupied; try -HttpPort 18087)." }
    Write-Host "==> ddz-battle ready at $baseUrl" -ForegroundColor Green
}

if ($ServerOnly) { return }

if (-not (Test-Path $pcExe)) {
    throw "PC build not found at $pcExe. Run '.\scripts\build-clients.ps1 -Target PC' first."
}

# Sync PC client runtime config to chosen HttpPort
@"
{
  "httpBaseUrl": "$baseUrl",
  "remoteArtBaseUrl": "",
  "preferWebSocketOnNative": true
}
"@ | Set-Content -Encoding UTF8 -Path $cfgPath

$nicks = @('青莲道长', '桃花仙子', '葫芦散人', '紫霄真人')
$count = [Math]::Max(1, [Math]::Min(4, $Clients))
$w = if ($count -eq 1) { 1280 } else { 960 }
$h = if ($count -eq 1) { 720 } else { 540 }

for ($i = 0; $i -lt $count; $i++) {
    $pidVal = 1001 + $i
    $nickVal = $nicks[$i]
    $cliArgs = @('-screen-fullscreen', '0', '-screen-width', "$w", '-screen-height', "$h")
    if ($count -gt 1) {
        $cliArgs += @('-ddz-pid', "$pidVal", '-ddz-nick', $nickVal)
    }
    Write-Host "==> Launching PC Client #$($i+1) ($nickVal, pid=$pidVal, ${w}x${h})..." -ForegroundColor Cyan
    Start-Process -FilePath $pcExe -ArgumentList $cliArgs -WorkingDirectory $pcDir | Out-Null
    if ($count -gt 1) { Start-Sleep -Milliseconds 600 }
}
