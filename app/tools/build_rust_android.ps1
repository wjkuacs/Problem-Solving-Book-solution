# Cross-compile app/rust_core for Android arm64-v8a and copy librust_core.so into jniLibs
$ErrorActionPreference = "Stop"

$repoApp = Split-Path -Parent $PSScriptRoot
$crateDir = Join-Path $repoApp "rust_core"
$outDir = Join-Path $repoApp "android\app\src\main\jniLibs\arm64-v8a"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$ndkRoot = "D:\Program Files\FlutterDev\android-sdk\ndk\28.2.13676358"
$clang = Join-Path $ndkRoot "toolchains\llvm\prebuilt\windows-x86_64\bin\aarch64-linux-android24-clang.cmd"
$ar = Join-Path $ndkRoot "toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-ar.exe"

if (-not (Test-Path $clang)) {
    throw "NDK clang linker not found at: $clang"
}

$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = $clang
$env:CC_aarch64_linux_android = $clang
$env:AR_aarch64_linux_android = $ar

Push-Location $crateDir
try {
    cargo build --release --target aarch64-linux-android
} finally {
    Pop-Location
}

$soSrc = Join-Path $crateDir "target\aarch64-linux-android\release\librust_core.so"
$soDst = Join-Path $outDir "librust_core.so"
Copy-Item -Force $soSrc $soDst
Write-Host ("Built and copied: {0} ({1:N1} KB)" -f $soDst, ((Get-Item $soDst).Length / 1KB))
