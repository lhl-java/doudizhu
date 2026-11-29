param(
    [ValidateSet("production-atlas-timelines", "production-source-timelines", "production-source-baked-fx")]
    [string]$Route = "production-atlas-timelines",
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$artRoot = Join-Path $root "art"
$planPath = Join-Path $artRoot "assets\game\loading-plan.json"
$destRoot = Join-Path $root "client\Assets\StreamingAssets\DdzArt"

if (-not (Test-Path $planPath)) {
    throw "Art loading plan not found: $planPath (run .\scripts\init-workspace.ps1 first)"
}

if ($Clean -and (Test-Path $destRoot)) {
    Get-ChildItem -Path $destRoot -Exclude ".gitkeep" -Force | Remove-Item -Recurse -Force
}
New-Item -ItemType Directory -Force $destRoot | Out-Null

$plan = Get-Content -Path $planPath -Raw -Encoding UTF8 | ConvertFrom-Json
$routeObj = $plan.loadingRoutes | Where-Object { $_.id -eq $Route } | Select-Object -First 1
if (-not $routeObj) {
    throw "Loading route '$Route' not found in $planPath"
}

$relFiles = New-Object System.Collections.Generic.HashSet[string]
foreach ($f in $routeObj.files) {
    [void]$relFiles.Add(($f -replace '\\', '/'))
}

# Include runtime JSON contracts, FX timelines, and character animation keyframes
$extraContracts = @(
    "assets/game/atlas.json",
    "assets/game/runtime-index.json",
    "assets/game/loading-plan.json",
    "assets/game/resolved-screen-art.json",
    "assets/game/font-requirements.json",
    "assets/game/font-characters.txt",
    "assets/animations/characters/manifest.json",
    "assets/fx/manifest.json",
    "assets/scenes/scenes.json",
    "assets/ui/runtime-kit/control-metrics.json",
    "assets/ui/runtime-kit/font-contract.json",
    "runtime/screens.json",
    "runtime/copy.zh-CN.json",
    "config/brand.json"
)
foreach ($c in $extraContracts) {
    if (Test-Path (Join-Path $artRoot $c)) {
        [void]$relFiles.Add($c)
    }
}
Get-ChildItem -Path (Join-Path $artRoot "assets\characters") -Filter "character.json" -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
    $rel = $_.FullName.Substring($artRoot.Length + 1) -replace '\\', '/'
    [void]$relFiles.Add($rel)
}
Get-ChildItem -Path (Join-Path $artRoot "assets\fx") -Filter "*.timeline.json" -ErrorAction SilentlyContinue | ForEach-Object {
    $rel = $_.FullName.Substring($artRoot.Length + 1) -replace '\\', '/'
    [void]$relFiles.Add($rel)
}
Get-ChildItem -Path (Join-Path $artRoot "assets\animations\characters") -Filter "*.json" -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike "*.derivation.json" } | ForEach-Object {
    $rel = $_.FullName.Substring($artRoot.Length + 1) -replace '\\', '/'
    [void]$relFiles.Add($rel)
}

$copied = 0
$totalBytes = [int64]0
foreach ($rel in ($relFiles | Sort-Object)) {
    $src = Join-Path $artRoot $rel
    if (-not (Test-Path $src)) {
        Write-Warning "Skipping missing file: $rel"
        continue
    }
    $dst = Join-Path $destRoot $rel
    $dstDir = Split-Path -Parent $dst
    if (-not (Test-Path $dstDir)) {
        New-Item -ItemType Directory -Force $dstDir | Out-Null
    }
    Copy-Item -Path $src -Destination $dst -Force
    $totalBytes += (Get-Item $src).Length
    $copied++
}

$mb = [math]::Round($totalBytes / 1MB, 2)
Write-Host "==> Exported $copied production art, animation & FX contract files (route=$Route, ${mb} MiB) -> $destRoot" -ForegroundColor Green
