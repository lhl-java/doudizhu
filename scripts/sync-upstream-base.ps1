param(
    [switch]$PreviewOnly,
    [string]$CherryPickCommit,
    [int]$UpstreamDepth = 50,
    [switch]$BypassLocalProxy = $true
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$baseDir = Join-Path $root "server-base"
$metaPath = Join-Path $baseDir ".upstream-sync.json"

$gitArgs = @(
    "-c", "http.postBuffer=524288000",
    "-c", "http.version=HTTP/1.1"
)
if ($BypassLocalProxy) {
    $gitArgs += @(
        "-c", "http.https://github.com.proxy=",
        "-c", "http.https://objects.githubusercontent.com.proxy=",
        "-c", "http.https://api.github.com.proxy=",
        "-c", "http.https://raw.githubusercontent.com.proxy=",
        "-c", "http.https://githubusercontent.com.proxy=",
        "-c", "http.https://codeload.github.proxy=",
        "-c", "http.proxy=",
        "-c", "https.proxy="
    )
}

$hasUpstream = git -C $baseDir remote | Where-Object { $_ -eq "upstream" }
if (-not $hasUpstream) {
    git -C $baseDir remote add upstream https://github.com/luyuan-cpp/xuanming-server-mmo.git
}

Write-Host "==> Fetching upstream (luyuan-cpp/xuanming-server-mmo, depth=$UpstreamDepth)..." -ForegroundColor Cyan
& git -C $baseDir @gitArgs fetch --depth=$UpstreamDepth upstream main
if ($LASTEXITCODE -ne 0) { throw "Failed to fetch upstream/main" }

$upstreamHead = (git -C $baseDir rev-parse FETCH_HEAD).Trim()
$syncedCommit = ""
if (Test-Path $metaPath) {
    $meta = Get-Content -Path $metaPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $syncedCommit = [string]$meta.synced_commit
}

if ($syncedCommit -eq $upstreamHead) {
    Write-Host "==> server-base already synced with upstream/main ($($upstreamHead.Substring(0,8)))." -ForegroundColor Green
    exit 0
}

Write-Host "==> Upstream HEAD: $upstreamHead (last synced: $syncedCommit)" -ForegroundColor Yellow
if ($syncedCommit) {
    $rangeLog = git -C $baseDir log --oneline "$syncedCommit..$upstreamHead" 2>$null
    if ($rangeLog) {
        Write-Host "==> New upstream commits:" -ForegroundColor Yellow
        $rangeLog | ForEach-Object { Write-Host "  $_" }
    }
}

if ($PreviewOnly) {
    Write-Host "`nRun without -PreviewOnly to sync upstream/main, or pass -CherryPickCommit <sha>." -ForegroundColor Cyan
    exit 0
}

if ($CherryPickCommit) {
    Write-Host "==> Cherry-picking $CherryPickCommit into server-base..." -ForegroundColor Cyan
    & git -C $baseDir @gitArgs cherry-pick -x $CherryPickCommit
    if ($LASTEXITCODE -ne 0) { throw "cherry-pick failed ($LASTEXITCODE)" }
} else {
    Write-Host "==> Syncing exact upstream/main tree ($($upstreamHead.Substring(0,8))) into server-base..." -ForegroundColor Cyan
    # Preserve zero local edits to upstream code -> guaranteed 0-conflict tree sync
    git -C $baseDir read-tree --reset -u $upstreamHead
    # Exclude upstream MMO GitHub Actions workflows so downstream mirror never runs MMO CI or requires workflow token scope
    git -C $baseDir rm -rf --ignore-unmatch .github/workflows | Out-Null
    @"
{
  "upstream": "https://github.com/luyuan-cpp/xuanming-server-mmo.git",
  "branch": "main",
  "synced_commit": "$upstreamHead",
  "synced_at": "$(Get-Date -Format 'yyyy-MM-ddTHH:mm:ssK')",
  "note": "History-slimmed baseline mirror of xuanming-server-mmo. Do NOT add Doudizhu code here; sync upstream bugfixes via scripts/sync-upstream-base.ps1."
}
"@ | Set-Content -Path $metaPath -Encoding UTF8
    git -C $baseDir add -A
    git -C $baseDir commit -m "Sync upstream xuanming-server-mmo@$($upstreamHead.Substring(0,8))"
}

Write-Host "==> Sync completed. Commit the updated server-base pointer in parent doudizhu repo when verified." -ForegroundColor Green
