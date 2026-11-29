param(
    [ValidateSet("production-atlas-timelines", "production-source-timelines")]
    [string]$Route = "production-atlas-timelines",
    [string]$OutDir = ""
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) {
    $OutDir = Join-Path $root "dist\cdn-art"
}

Write-Host "==> Syncing latest production art from art/ submodule..." -ForegroundColor Cyan
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root "scripts\sync-art.ps1") -Route $Route -Clean

$srcRoot = Join-Path $root "client\Assets\StreamingAssets\DdzArt"
$dstArt = Join-Path $OutDir "DdzArt"
if (Test-Path $OutDir) { Remove-Item -Recurse -Force $OutDir }
New-Item -ItemType Directory -Force $dstArt | Out-Null

$files = Get-ChildItem -Path $srcRoot -Recurse -File | Where-Object { $_.Name -ne ".gitkeep" }
$entries = New-Object System.Collections.Generic.List[object]
$totalBytes = [int64]0

foreach ($f in $files) {
    $rel = $f.FullName.Substring($srcRoot.Length + 1) -replace '\\', '/'
    $dst = Join-Path $dstArt ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
    New-Item -ItemType Directory -Force (Split-Path -Parent $dst) | Out-Null
    Copy-Item -Path $f.FullName -Destination $dst -Force
    $hash = (Get-FileHash -Path $dst -Algorithm SHA256).Hash.ToLowerInvariant()
    $entries.Add([PSCustomObject]@{
        path   = $rel
        bytes  = $f.Length
        sha256 = $hash
    })
    $totalBytes += $f.Length
}

$manifest = [PSCustomObject]@{
    schemaVersion = 1
    generatedAt   = (Get-Date).ToUniversalTime().ToString("o")
    route         = $Route
    fileCount     = $entries.Count
    totalBytes    = $totalBytes
    totalMiB      = [math]::Round($totalBytes / 1MB, 2)
    files         = $entries
}
$manifestPath = Join-Path $OutDir "cdn-manifest.json"
$manifest | ConvertTo-Json -Depth 4 | Set-Content -Path $manifestPath -Encoding UTF8

Write-Host ("==> Built CDN remote art bundle: {0} files ({1:N2} MiB) -> {2}" -f $entries.Count, ($totalBytes / 1MB), $OutDir) -ForegroundColor Green
Write-Host "    Upload 'dist/cdn-art/DdzArt' to your HTTPS CDN (e.g. https://cdn.example.com/doudizhu/DdzArt)" -ForegroundColor Cyan
Write-Host "    and set 'remoteArtBaseUrl' in StreamingAssets/ddz-runtime-config.json for WeChat Mini-Game / WebGL." -ForegroundColor Cyan
