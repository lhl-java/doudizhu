param(
    [switch]$InitServerBaseThirdParty,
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

Write-Host "==> Initializing 4 top-level submodules (art, client, server-ddz, server-base)..." -ForegroundColor Cyan
& git -C $root @gitArgs submodule sync
& git -C $root @gitArgs submodule update --init art client server-ddz
& git -C $root @gitArgs submodule update --init --filter=tree:0 server-base

$artDir = Join-Path $root "art"
git -C $artDir lfs install --local
& git -C $artDir @gitArgs lfs pull

$baseDir = Join-Path $root "server-base"
$hasUpstream = git -C $baseDir remote 2>$null | Where-Object { $_ -eq "upstream" }
if (-not $hasUpstream) {
    git -C $baseDir remote add upstream https://github.com/luyuan-cpp/xuanming-server-mmo.git
}

if ($InitServerBaseThirdParty) {
    Write-Host "==> Shallow-initializing server-base third_party C++ submodules (--depth 1)..." -ForegroundColor Cyan
    & git -C $baseDir @gitArgs submodule update --init --depth 1 --recursive
}

Write-Host "==> Workspace initialization complete." -ForegroundColor Green
