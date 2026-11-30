param(
    [switch]$PreviewOnly,
    [string]$CherryPickCommit,
    [switch]$BypassLocalProxy = $true
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$baseDir = Join-Path $root "server-base"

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

$hasUpstream = git -C $baseDir remote | Where-Object { $_ -eq "upstream" }
if (-not $hasUpstream) {
    git -C $baseDir remote add upstream https://github.com/luyuan-cpp/xuanming-server-mmo.git
}

Write-Host "==> Fetching upstream (luyuan-cpp/xuanming-server-mmo)..." -ForegroundColor Cyan
& git -C $baseDir @gitArgs fetch upstream main

$ahead = git -C $baseDir log --oneline HEAD..upstream/main
if (-not $ahead) {
    Write-Host "==> server-base already contains all commits from upstream/main." -ForegroundColor Green
    exit 0
}

Write-Host "==> Commits available in upstream/main:" -ForegroundColor Yellow
$ahead | ForEach-Object { Write-Host "  $_" }

if ($PreviewOnly) {
    Write-Host "`nRun without -PreviewOnly to fast-forward/merge, or pass -CherryPickCommit <sha>." -ForegroundColor Cyan
    exit 0
}

if ($CherryPickCommit) {
    Write-Host "==> Cherry-picking $CherryPickCommit into server-base..." -ForegroundColor Cyan
    & git -C $baseDir @gitArgs cherry-pick -x $CherryPickCommit
    if ($LASTEXITCODE -ne 0) { throw "cherry-pick failed ($LASTEXITCODE)" }
} else {
    Write-Host "==> Fast-forwarding/merging upstream/main into server-base..." -ForegroundColor Cyan
    & git -C $baseDir @gitArgs merge --ff upstream/main -m "Sync upstream xuanming-server-mmo bugfixes into server-base"
    if ($LASTEXITCODE -ne 0) { throw "merge failed ($LASTEXITCODE)" }
}

Write-Host "==> Sync completed. Commit the updated server-base pointer in parent doudizhu repo when verified." -ForegroundColor Green
