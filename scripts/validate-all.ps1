param(
    [string]$UnityExe = "",
    [switch]$SkipUnity
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "resolve-tools.ps1")

$UnityExe = Resolve-UnityExe -PreferredPath $UnityExe

Write-Host "==> [1/4] Syncing Protobuf contracts (Go + Unity C#)..." -ForegroundColor Cyan
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root "scripts\sync-proto.ps1")

Write-Host "==> [2/4] Syncing production art, FX timelines & actor clips..." -ForegroundColor Cyan
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root "scripts\sync-art.ps1")

Write-Host "==> [3/4] Running Go unit & 3-player cross-platform integration tests..." -ForegroundColor Cyan
Push-Location (Join-Path $root "server-ddz")
try {
    go test -v -count=1 ./...
    if ($LASTEXITCODE -ne 0) { throw "go test failed ($LASTEXITCODE)" }
    go build -o "$env:TEMP\ddz-battle-validate.exe" ./cmd/ddz-battle
    if ($LASTEXITCODE -ne 0) { throw "go build failed ($LASTEXITCODE)" }
    Remove-Item "$env:TEMP\ddz-battle-validate.exe" -Force -ErrorAction SilentlyContinue
} finally {
    Pop-Location
}

if (-not $SkipUnity -and $UnityExe -and (Test-Path $UnityExe)) {
    Write-Host "==> [4/4] Validating Unity client compilation, scene & art bindings ($UnityExe)..." -ForegroundColor Cyan
    $clientDir = Join-Path $root "client"
    $logFile = Join-Path $clientDir "Logs\unity-validate.log"
    New-Item -ItemType Directory -Force (Split-Path -Parent $logFile) | Out-Null
    $proc = Start-Process -FilePath $UnityExe -ArgumentList @(
        "-batchmode", "-quit", "-nographics",
        "-projectPath", $clientDir,
        "-executeMethod", "Doudizhu.Editor.DdzOnlineSceneBuilder.ValidateOnlineProject",
        "-logFile", $logFile
    ) -Wait -PassThru
    if ($proc.ExitCode -ne 0) {
        if (Test-Path $logFile) { Get-Content $logFile -Tail 60 }
        throw "Unity validation failed ($($proc.ExitCode))"
    }
    Get-Content (Join-Path $clientDir "Logs\DdzOnlineValidation.txt")
} else {
    Write-Host "==> [4/4] Skipped Unity batchmode validation (Unity not found or -SkipUnity)." -ForegroundColor Yellow
}

Write-Host "==> ALL VALIDATIONS PASSED!" -ForegroundColor Green
