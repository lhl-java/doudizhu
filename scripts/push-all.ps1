param(
    [switch]$CreateMissingReposWithGh,
    [switch]$IncludeArtLfsForcePush,
    [switch]$SkipServerBase,
    [switch]$BypassLocalProxy = $true,
    [string]$Account = "lhl-java"
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

$gitArgs = @(
    "-c", "http.postBuffer=1048576",
    "-c", "http.version=HTTP/2",
    "-c", "http.lowSpeedLimit=1024",
    "-c", "http.lowSpeedTime=60"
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

if ($CreateMissingReposWithGh) {
    Write-Host "==> Checking gh CLI authentication for '$Account'..." -ForegroundColor Cyan
    $activeUser = (gh api user --jq ".login" 2>$null)
    if ($activeUser -ne $Account) {
        throw "gh CLI is currently logged in as '$activeUser', not '$Account'. Run 'gh auth login' (or 'gh auth switch -u $Account') first."
    }

    foreach ($repo in @("doudizhu-server", "doudizhu-client", "doudizhu")) {
        $exists = $true
        try { gh repo view "$Account/$repo" --json name 2>$null | Out-Null } catch { $exists = $false }
        if ($LASTEXITCODE -ne 0) { $exists = $false }
        if (-not $exists) {
            Write-Host "  Creating public repo $Account/$repo..." -ForegroundColor Yellow
            gh repo create "$Account/$repo" --public --description "《道友请出牌》全5端多人联机斗地主 ($repo)"
            if ($LASTEXITCODE -ne 0) { throw "Failed to create $Account/$repo" }
        }
    }

    if (-not $SkipServerBase) {
        $baseExists = $true
        try { gh repo view "$Account/xuanming-server-base" --json name 2>$null | Out-Null } catch { $baseExists = $false }
        if ($LASTEXITCODE -ne 0) { $baseExists = $false }
        if (-not $baseExists) {
            Write-Host "  Creating public tracking repo $Account/xuanming-server-base (synced from luyuan-cpp/xuanming-server-mmo)..." -ForegroundColor Yellow
            gh repo create "$Account/xuanming-server-base" --public --description "纯净跟踪 luyuan-cpp/xuanming-server-mmo 上游底座（《道友请出牌》零冲突同步平台底座）"
            if ($LASTEXITCODE -ne 0) { throw "Failed to create $Account/xuanming-server-base" }
        }
    }
}

function Push-Repo {
    param([string]$Dir, [string]$RepoName, [string]$StepLabel)
    $pushUrl = "https://github.com/$Account/$RepoName.git"
    Write-Host "==> $StepLabel Pushing $Account/$RepoName..." -ForegroundColor Cyan
    & git -C $Dir @gitArgs push $pushUrl HEAD:refs/heads/main
    if ($LASTEXITCODE -ne 0) {
        throw "Push failed for $Account/$RepoName. Ensure the repo exists on GitHub under '$Account' and your credentials for '$Account' are signed in."
    }
    $localSha = (git -C $Dir rev-parse HEAD).Trim()
    $remoteLine = (& git -C $Dir @gitArgs ls-remote $pushUrl refs/heads/main)
    Write-Host "  Verified local=$localSha | remote=$remoteLine" -ForegroundColor Green
}

if ($IncludeArtLfsForcePush) {
    $artDir = Join-Path $root "art"
    $artPushUrl = "https://github.com/$Account/doudizhu-image.git"
    Write-Host "==> [0/4] Pushing LFS-shrunk $Account/doudizhu-image..." -ForegroundColor Cyan
    & git -C $artDir @gitArgs lfs push --all $artPushUrl main
    if ($LASTEXITCODE -ne 0) { throw "LFS object push failed for $Account/doudizhu-image" }
    $remoteArtLine = (& git -C $artDir @gitArgs ls-remote $artPushUrl refs/heads/main)
    $remoteArtSha = if ($remoteArtLine) { ($remoteArtLine -split "\s+")[0] } else { "" }
    $localArtSha = (git -C $artDir rev-parse HEAD).Trim()
    if ($remoteArtSha -eq $localArtSha) {
        Write-Host "  doudizhu-image already up to date at $localArtSha" -ForegroundColor Green
    } elseif ($remoteArtSha) {
        & git -C $artDir @gitArgs push "--force-with-lease=refs/heads/main:$remoteArtSha" $artPushUrl HEAD:refs/heads/main
        if ($LASTEXITCODE -ne 0) { throw "LFS force-with-lease push failed for $Account/doudizhu-image" }
    } else {
        & git -C $artDir @gitArgs push $artPushUrl HEAD:refs/heads/main
        if ($LASTEXITCODE -ne 0) { throw "LFS push failed for $Account/doudizhu-image" }
    }
    $verifyArt = (& git -C $artDir @gitArgs ls-remote $artPushUrl refs/heads/main)
    Write-Host "  Verified local=$localArtSha | remote=$verifyArt" -ForegroundColor Green
}

Push-Repo -Dir (Join-Path $root "server-ddz") -RepoName "doudizhu-server" -StepLabel "[1/4]"
Push-Repo -Dir (Join-Path $root "client")     -RepoName "doudizhu-client" -StepLabel "[2/4]"
if (-not $SkipServerBase) {
    Push-Repo -Dir (Join-Path $root "server-base") -RepoName "xuanming-server-base" -StepLabel "[3/4]"
}
Push-Repo -Dir $root -RepoName "doudizhu" -StepLabel "[4/4]"

Write-Host "==> All repositories pushed and remote SHAs verified!" -ForegroundColor Green
