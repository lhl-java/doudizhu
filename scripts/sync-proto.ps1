param(
    [string]$ProtocPath = "protoc"
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$protoRoot = Join-Path $root "server-ddz\proto"
$ddzProtoDir = Join-Path $protoRoot "doudizhu"
$goOutDir = Join-Path $root "server-ddz\pb"
$clientOutDir = Join-Path $root "client\Assets\Scripts\Proto\Generated\Doudizhu"

if (-not (Test-Path $ddzProtoDir)) {
    throw "Doudizhu proto directory not found: $ddzProtoDir"
}
if (-not (Get-Command $ProtocPath -ErrorAction SilentlyContinue)) {
    throw "protoc not found in PATH. Install protoc or pass -ProtocPath."
}

New-Item -ItemType Directory -Force $goOutDir, $clientOutDir | Out-Null
$protoFiles = Get-ChildItem -Path $ddzProtoDir -Filter "*.proto" -File
if ($protoFiles.Count -eq 0) {
    Write-Host "No .proto files found under $ddzProtoDir" -ForegroundColor Yellow
    exit 0
}

Write-Host "==> Generating Unity C# protos -> $clientOutDir" -ForegroundColor Cyan
$csArgs = @("-I=$protoRoot", "--csharp_out=$clientOutDir") + ($protoFiles | ForEach-Object { $_.FullName })
& $ProtocPath @csArgs
if ($LASTEXITCODE -ne 0) { throw "protoc C# generation failed ($LASTEXITCODE)" }

$goBin = Join-Path (go env GOPATH) "bin"
if (Test-Path $goBin) { $env:PATH = "$goBin;$env:PATH" }
if (-not (Get-Command protoc-gen-go -ErrorAction SilentlyContinue)) {
    throw "protoc-gen-go not found in PATH or $goBin"
}

Write-Host "==> Generating Go protos -> $goOutDir" -ForegroundColor Cyan
$goArgs = @("-I=$ddzProtoDir", "--go_out=$goOutDir", "--go_opt=paths=source_relative") + ($protoFiles | ForEach-Object { $_.FullName })
& $ProtocPath @goArgs
if ($LASTEXITCODE -ne 0) { throw "protoc Go generation failed ($LASTEXITCODE)" }

Write-Host "==> Proto sync complete ($($protoFiles.Count) file(s))." -ForegroundColor Green
