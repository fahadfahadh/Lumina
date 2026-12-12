$WorkspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$JdkDir = Join-Path $WorkspaceRoot "jdk"
if (Test-Path $JdkDir) {
    $env:JAVA_HOME = $JdkDir
    $JavaBin = Join-Path $JdkDir "bin"
    if (Test-Path $JavaBin) { $env:PATH = "$JavaBin;$env:PATH" }
}

$AndroidSdkDir = Join-Path $WorkspaceRoot "android-sdk"
if (Test-Path $AndroidSdkDir) {
    $env:ANDROID_HOME = $AndroidSdkDir
    $env:ANDROID_SDK_ROOT = $AndroidSdkDir
    $NdkDir = Join-Path $AndroidSdkDir "ndk\28.2.13676358"
    if (Test-Path $NdkDir) { $env:ANDROID_NDK_HOME = $NdkDir }
}

$FlutterBin = Join-Path $WorkspaceRoot "flutter\bin"
if (Test-Path $FlutterBin) {
    $env:PATH = "$FlutterBin;$env:PATH"
}

$CargoDir = Join-Path $env:USERPROFILE ".cargo"
if (Test-Path $CargoDir) {
    $env:CARGO_HOME = $CargoDir
    $CargoBin = Join-Path $CargoDir "bin"
    if (Test-Path $CargoBin) { $env:PATH = "$CargoBin;$env:PATH" }
}

$RustupDir = Join-Path $env:USERPROFILE ".rustup"
if (Test-Path $RustupDir) {
    $env:RUSTUP_HOME = $RustupDir
}

$LdbTargetDir = Join-Path $env:USERPROFILE ".ldb_target"
if (Test-Path $LdbTargetDir) {
    $env:CARGO_TARGET_DIR = $LdbTargetDir
}

$LlvmBin = Join-Path $env:USERPROFILE ".llvm-mingw\llvm-mingw-20261202-ucrt-x86_64\bin"
if (Test-Path $LlvmBin) {
    $env:PATH = "$LlvmBin;$env:PATH"
}
