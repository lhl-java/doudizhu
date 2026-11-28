param(
    [switch]$SkipServerBase,
    [switch]$BypassLocalProxy = $true
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

$gitArgs = @()
if ($BypassLocalProxy) {
    $gitArgs += @(
        "-c", "http.https://github.com.proxy=",
        "-c", "http.https://objects.githubusercontent.com.proxy=",
        "-c", "http.https://api.github.com.proxy=",
        "-c", "http.https://raw.githubusercontent.com.proxy=",
        "-c", "http.https://githubusercontent.com.proxy=",
        "-c", "http.https://codeload.github.com.proxy=",
        "-c", "http.proxy=",
        "-c", "https.proxy="
    )
}

Write-Host "Before pushing, confirm you have authenticated as 'lhl-java' and created:" -ForegroundColor Yellow
Write-Host "  1. https://github.com/lhl-java/doudizhu              (empty Public repo)"
Write-Host "  2. https://github.com/lhl-java/doudizhu-client       (empty Public repo)"
Write-Host "  3. https://github.com/lhl-java/doudizhu-server       (empty Public repo)"
Write-Host "  4. https://github.com/lhl-java/xuanming-server-base  (Public Fork of luyuan-cpp/xuanming-server-mmo -> instant server-side copy)"
Write-Host "  (lhl-java/doudizhu-image already exists at fb033f7 and is left untouched.)"
Write-Host ""

Write-Host "==> [1/4] Pushing independent multiplayer server (lhl-java/doudizhu-server)..." -ForegroundColor Cyan
& git -C (Join-Path $root "server-ddz") @gitArgs push -u origin main

Write-Host "==> [2/4] Pushing 5-platform Unity 6 client (lhl-java/doudizhu-client)..." -ForegroundColor Cyan
& git -C (Join-Path $root "client") @gitArgs push -u origin main

if (-not $SkipServerBase) {
    Write-Host "==> [3/4] Syncing pure upstream base (lhl-java/xuanming-server-base)..." -ForegroundColor Cyan
    & git -C (Join-Path $root "server-base") @gitArgs push -u origin main
}

Write-Host "==> [4/4] Pushing parent umbrella repo (lhl-java/doudizhu)..." -ForegroundColor Cyan
& git -C $root @gitArgs push -u origin main

Write-Host "==> All repositories pushed cleanly!" -ForegroundColor Green
