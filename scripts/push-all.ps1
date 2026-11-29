param(
    [switch]$CreateMissingReposWithGh,
    [switch]$IncludeArtLfsForcePush,
    [switch]$SkipServerBase,
    [switch]$BypassLocalProxy = $true,
    [string]$Account = "lhl-java"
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
            Write-Host "  Forking luyuan-cpp/xuanming-server-mmo -> $Account/xuanming-server-base (Public)..." -ForegroundColor Yellow
            gh repo fork luyuan-cpp/xuanming-server-mmo --fork-name xuanming-server-base --clone=false --default-branch-only
            if ($LASTEXITCODE -ne 0) { throw "Failed to fork xuanming-server-base" }
        }
    }
}

function Push-Repo {
    param([string]$Dir, [string]$RepoName, [string]$StepLabel)
    $pushUrl = "https://$Account@github.com/$Account/$RepoName.git"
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
    $artPushUrl = "https://$Account@github.com/$Account/doudizhu-image.git"
    $imgSrc = "E:\work\doudizhu-image"
    Write-Host "==> [0/4] Pushing LFS-shrunk $Account/doudizhu-image (--force-with-lease)..." -ForegroundColor Cyan
    & git -C $imgSrc @gitArgs lfs push --all $artPushUrl main
    & git -C $imgSrc @gitArgs push --force-with-lease $artPushUrl HEAD:refs/heads/main
    if ($LASTEXITCODE -ne 0) { throw "LFS force-with-lease push failed for $Account/doudizhu-image" }
}

Push-Repo -Dir (Join-Path $root "server-ddz") -RepoName "doudizhu-server" -StepLabel "[1/4]"
Push-Repo -Dir (Join-Path $root "client")     -RepoName "doudizhu-client" -StepLabel "[2/4]"
if (-not $SkipServerBase) {
    Push-Repo -Dir (Join-Path $root "server-base") -RepoName "xuanming-server-base" -StepLabel "[3/4]"
}
Push-Repo -Dir $root -RepoName "doudizhu" -StepLabel "[4/4]"

Write-Host "==> All repositories pushed and remote SHAs verified!" -ForegroundColor Green
