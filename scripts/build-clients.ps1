param(
    [ValidateSet("PC", "WebGL", "WeChatWebGL", "Android", "iOS", "AllAvailable")]
    [string]$Target = "AllAvailable",
    [string]$UnityExe = "E:\u3d\6000.6.0f1\Editor\Unity.exe",
    [string]$ProdHttpBaseUrl = "",
    [string]$RemoteArtCdnUrl = ""
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$clientDir = Join-Path $root "client"

if (-not (Test-Path $UnityExe)) {
    throw "Unity Editor not found: $UnityExe"
}

$editorDir = Split-Path -Parent $UnityExe
$enginesDir = Join-Path $editorDir "Data\PlaybackEngines"
$installed = @{}
if (Test-Path $enginesDir) {
    Get-ChildItem $enginesDir -Directory | ForEach-Object { $installed[$_.Name.ToLowerInvariant()] = $true }
}

$hasPC      = $installed.ContainsKey("windowsstandalonesupport")
$hasWebGL   = $installed.ContainsKey("webglsupport")
$hasAndroid = $installed.ContainsKey("androidplayer")
$hasIOS     = $installed.ContainsKey("iossupport")

Write-Host "==> Detected Unity 6 PlaybackEngines under ${enginesDir}:" -ForegroundColor Cyan
Write-Host ("    PC={0}  WebGL/WeChat={1}  Android={2}  iOS={3}" -f $hasPC, $hasWebGL, $hasAndroid, $hasIOS)

# Ensure production art & protos are up to date before building
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root "scripts\sync-proto.ps1")
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root "scripts\sync-art.ps1")

function Invoke-UnityBuild {
    param([string]$Method, [string]$LogName)
    $logFile = Join-Path $clientDir "Logs\$LogName"
    New-Item -ItemType Directory -Force (Split-Path -Parent $logFile) | Out-Null
    if ($ProdHttpBaseUrl) { $env:DDZ_BUILD_HTTP_URL = $ProdHttpBaseUrl } else { Remove-Item Env:\DDZ_BUILD_HTTP_URL -ErrorAction SilentlyContinue }
    if ($RemoteArtCdnUrl) { $env:DDZ_BUILD_CDN_URL  = $RemoteArtCdnUrl } else { Remove-Item Env:\DDZ_BUILD_CDN_URL  -ErrorAction SilentlyContinue }
    try {
        Write-Host "==> Running Unity build method: $Method ..." -ForegroundColor Cyan
        $p = Start-Process -FilePath $UnityExe -ArgumentList @(
            "-batchmode", "-quit", "-nographics",
            "-projectPath", $clientDir,
            "-executeMethod", $Method,
            "-logFile", $logFile
        ) -Wait -PassThru
        if ($p.ExitCode -ne 0) {
            if (Test-Path $logFile) { Select-String -Path $logFile -Pattern "error|Exception|failed|Doudizhu" | Select-Object -Last 30 }
            throw "Unity build method $Method failed (ExitCode=$($p.ExitCode))"
        }
    } finally {
        Remove-Item Env:\DDZ_BUILD_HTTP_URL -ErrorAction SilentlyContinue
        Remove-Item Env:\DDZ_BUILD_CDN_URL  -ErrorAction SilentlyContinue
    }
}

$targetsToRun = if ($Target -eq "AllAvailable") { @("PC", "WeChatWebGL", "Android", "iOS") } else { @($Target) }

foreach ($t in $targetsToRun) {
    switch ($t) {
        "PC" {
            if (-not $hasPC) { throw "Missing Unity module: windowsstandalonesupport" }
            Invoke-UnityBuild -Method "Doudizhu.Editor.DdzPlatformBuildTools.BuildWindowsPC" -LogName "build-pc.log"
        }
        "WebGL" {
            if (-not $hasWebGL) {
                $msg = "Missing Unity 6000.6.0f1 module 'WebGL Build Support' (WebGLSupport). Install via Unity Hub -> Installs -> 6000.6.0f1 -> Add Modules -> WebGL Build Support."
                if ($Target -eq "AllAvailable") { Write-Warning $msg; continue } else { throw $msg }
            }
            Invoke-UnityBuild -Method "Doudizhu.Editor.DdzPlatformBuildTools.BuildWebGL" -LogName "build-webgl.log"
        }
        "WeChatWebGL" {
            if (-not $hasWebGL) {
                $msg = "Missing Unity 6000.6.0f1 module 'WebGL Build Support' (WebGLSupport). Install via Unity Hub -> Installs -> 6000.6.0f1 -> Add Modules -> WebGL Build Support."
                if ($Target -eq "AllAvailable") { Write-Warning $msg; continue } else { throw $msg }
            }
            Invoke-UnityBuild -Method "Doudizhu.Editor.DdzPlatformBuildTools.BuildWeChatMiniGameWebGL" -LogName "build-wechat-webgl.log"
        }
        "Android" {
            if (-not $hasAndroid) {
                $msg = "Missing Unity 6000.6.0f1 module 'Android Build Support' (AndroidPlayer + OpenJDK + SDK/NDK). Install via Unity Hub -> Installs -> 6000.6.0f1 -> Add Modules."
                if ($Target -eq "AllAvailable") { Write-Warning $msg; continue } else { throw $msg }
            }
            Invoke-UnityBuild -Method "Doudizhu.Editor.DdzPlatformBuildTools.BuildAndroidApk" -LogName "build-android.log"
        }
        "iOS" {
            if (-not $hasIOS) {
                $msg = "Missing Unity 6000.6.0f1 module 'iOS Build Support' (iOSSupport). Install via Unity Hub -> Installs -> 6000.6.0f1 -> Add Modules (Xcode required on macOS for final IPA)."
                if ($Target -eq "AllAvailable") { Write-Warning $msg; continue } else { throw $msg }
            }
            Invoke-UnityBuild -Method "Doudizhu.Editor.DdzPlatformBuildTools.BuildIOSProject" -LogName "build-ios.log"
        }
    }
}

Write-Host "==> Build pass completed." -ForegroundColor Green
