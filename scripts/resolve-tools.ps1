# Portable cross-machine toolchain auto-discovery (no hardcoded drive letters or user paths).

function Resolve-UnityExe {
    param([string]$PreferredPath = "")

    if ($PreferredPath -and (Test-Path $PreferredPath)) { return (Resolve-Path $PreferredPath).Path }
    if ($env:UNITY_EXE -and (Test-Path $env:UNITY_EXE)) { return (Resolve-Path $env:UNITY_EXE).Path }

    $candidates = New-Object System.Collections.Generic.List[string]

    # 1. Unity Hub metadata (Windows / macOS / Linux)
    try {
        $hubJson = Join-Path $env:APPDATA "UnityHub\secondaryInstallPath.json"
        if ($env:APPDATA -and (Test-Path $hubJson -ErrorAction SilentlyContinue)) {
            $baseDir = (Get-Content $hubJson -Raw).Trim().Trim('"')
            if ($baseDir -and (Test-Path $baseDir -ErrorAction SilentlyContinue)) {
                Get-ChildItem -Path $baseDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    $exe = Join-Path $_.FullName "Editor\Unity.exe"
                    if (Test-Path $exe -ErrorAction SilentlyContinue) { $candidates.Add($exe) }
                }
            }
        }
    } catch {}

    # 2. Standard ProgramFiles Unity Hub installs
    foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not $pf) { continue }
        Get-Item (Join-Path $pf "Unity\Hub\Editor\*\Editor\Unity.exe") -ErrorAction SilentlyContinue | ForEach-Object {
            $candidates.Add($_.FullName)
        }
    }

    # 3. Any mounted local filesystem drive's top-level Unity/u3d install folder
    Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | ForEach-Object {
        $root = $_.Root
        foreach ($sub in @("u3d\*\Editor\Unity.exe", "Unity\*\Editor\Unity.exe", "UnityHub\*\Editor\Unity.exe")) {
            Get-Item (Join-Path $root $sub) -ErrorAction SilentlyContinue | ForEach-Object {
                $candidates.Add($_.FullName)
            }
        }
    }

    $unique = @($candidates | Select-Object -Unique | Sort-Object -Descending)
    if ($unique.Count -gt 0) { return $unique[0] }
    return ""
}

function Resolve-ProtocExe {
    param([string]$PreferredPath = "")

    if ($PreferredPath -and $PreferredPath -ne "protoc" -and (Test-Path $PreferredPath)) {
        return (Resolve-Path $PreferredPath).Path
    }
    if ($env:PROTOC_EXE -and (Test-Path $env:PROTOC_EXE)) {
        return (Resolve-Path $env:PROTOC_EXE).Path
    }
    $cmd = Get-Command "protoc" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return ""
}
