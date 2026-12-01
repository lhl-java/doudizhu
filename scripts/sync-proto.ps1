param(
    [string]$ProtocPath = ""
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "resolve-tools.ps1")

$protoRoot = Join-Path $root "server-ddz\proto"
$ddzProtoDir = Join-Path $protoRoot "doudizhu"
$goOutDir = Join-Path $root "server-ddz\pb"
$clientOutDir = Join-Path $root "client\Assets\Scripts\Proto\Generated\Doudizhu"

if (-not (Test-Path $ddzProtoDir)) {
    throw "Doudizhu proto directory not found: $ddzProtoDir"
}

$protoFiles = Get-ChildItem -Path $ddzProtoDir -Filter "*.proto" -File
if ($protoFiles.Count -eq 0) {
    Write-Host "No .proto files found under $ddzProtoDir" -ForegroundColor Yellow
    exit 0
}

$resolvedProtoc = Resolve-ProtocExe -PreferredPath $ProtocPath
if (-not $resolvedProtoc) {
    $goPb = Join-Path $goOutDir "doudizhu.pb.go"
    $csPb = Join-Path $clientOutDir "Doudizhu.cs"
    $newestProto = ($protoFiles | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).LastWriteTimeUtc
    if ((Test-Path $goPb) -and (Test-Path $csPb) -and
        (Get-Item $goPb).LastWriteTimeUtc -ge $newestProto -and
        (Get-Item $csPb).LastWriteTimeUtc -ge $newestProto) {
        Write-Host "==> protoc not found in PATH, but generated Go & C# protos are already up-to-date. Skipping regeneration." -ForegroundColor Yellow
        exit 0
    }
    throw "protoc not found in PATH and .proto files were modified. Install protoc or set PROTOC_EXE / pass -ProtocPath."
}

New-Item -ItemType Directory -Force $goOutDir, $clientOutDir | Out-Null

Write-Host "==> Generating Unity C# protos -> $clientOutDir" -ForegroundColor Cyan
$csArgs = @("-I=$protoRoot", "--csharp_out=$clientOutDir") + ($protoFiles | ForEach-Object { $_.FullName })
& $resolvedProtoc @csArgs
if ($LASTEXITCODE -ne 0) { throw "protoc C# generation failed ($LASTEXITCODE)" }

$goBin = Join-Path (go env GOPATH) "bin"
if (Test-Path $goBin) { $env:PATH = "$goBin;$env:PATH" }
if (-not (Get-Command protoc-gen-go -ErrorAction SilentlyContinue)) {
    throw "protoc-gen-go not found in PATH or $goBin"
}

Write-Host "==> Generating Go protos -> $goOutDir" -ForegroundColor Cyan
$goArgs = @("-I=$ddzProtoDir", "--go_out=$goOutDir", "--go_opt=paths=source_relative") + ($protoFiles | ForEach-Object { $_.FullName })
& $resolvedProtoc @goArgs
if ($LASTEXITCODE -ne 0) { throw "protoc Go generation failed ($LASTEXITCODE)" }

Write-Host "==> Proto sync complete ($($protoFiles.Count) file(s))." -ForegroundColor Green
