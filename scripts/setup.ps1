$ErrorActionPreference = "Stop"

$WorkspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ModelsDir = Join-Path $WorkspaceRoot "assets\models"
$VendorDir = Join-Path $WorkspaceRoot "rust\vendor"
$LanceTableDir = Join-Path $VendorDir "lance-table"
$CommitRsPath = Join-Path $LanceTableDir "src\io\commit.rs"

New-Item -ItemType Directory -Force -Path $ModelsDir | Out-Null
New-Item -ItemType Directory -Force -Path $VendorDir | Out-Null

$Models = @(
    @{
        Name = "vision_model_quantized.onnx"
        Url  = "https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/main/onnx/vision_model_quantized.onnx"
    },
    @{
        Name = "text_model_quantized.onnx"
        Url  = "https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/main/onnx/text_model_quantized.onnx"
    },
    @{
        Name = "face_detection_yunet_2023mar.onnx"
        Url  = "https://huggingface.co/opencv/face_detection_yunet/resolve/main/face_detection_yunet_2023mar.onnx"
    },
    @{
        Name = "face_recognition_sface_2021dec_int8bq.onnx"
        Url  = "https://huggingface.co/opencv/face_recognition_sface/resolve/main/face_recognition_sface_2021dec_int8bq.onnx"
    }
)

foreach ($m in $Models) {
    $Dest = Join-Path $ModelsDir $m.Name
    if ((Test-Path $Dest) -and ((Get-Item $Dest).Length -gt 0)) {
        Write-Output "[OK] Already present: assets/models/$($m.Name)"
    } else {
        Write-Output "Downloading $($m.Name)..."
        & curl.exe -fL -C - --retry 5 --retry-all-errors $m.Url -o $Dest
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to download $($m.Name) (exit code $LASTEXITCODE)"
        }
        Write-Output "[OK] Downloaded: assets/models/$($m.Name)"
    }
}

if (-not (Test-Path $CommitRsPath)) {
    $CrateArchive = Join-Path $VendorDir "lance-table-15.0.0.crate"
    $ExtractedDir = Join-Path $VendorDir "lance-table-15.0.0"

    Write-Output "Downloading lance-table 15.0.0 from crates.io..."
    & curl.exe -fL --retry 5 --retry-all-errors "https://static.crates.io/crates/lance-table/lance-table-15.0.0.crate" -o $CrateArchive
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to download lance-table-15.0.0.crate (exit code $LASTEXITCODE)"
    }

    if (Test-Path $ExtractedDir) { Remove-Item -Recurse -Force $ExtractedDir }
    if (Test-Path $LanceTableDir) { Remove-Item -Recurse -Force $LanceTableDir }

    & tar.exe -xzf $CrateArchive -C $VendorDir
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to extract lance-table-15.0.0.crate (exit code $LASTEXITCODE)"
    }

    Move-Item -Path $ExtractedDir -Destination $LanceTableDir
    Remove-Item -Force $CrateArchive
}

$CommitContent = Get-Content -Path $CommitRsPath -Raw -Encoding UTF8
if ($CommitContent -match 'target_os\s*=\s*"android"') {
    Write-Output "[OK] Already present & patched: rust/vendor/lance-table/src/io/commit.rs"
} else {
    $TargetSnippet = "    let local_handler: Arc<dyn CommitHandler> = if cfg!(windows) {"
    $ReplacementSnippet = @"
    // Android's filesystem/SELinux restricts hard_link() with EACCES, which both
    // ConditionalPutCommitHandler and RenameCommitHandler rely on internally.
    // UnsafeCommitHandler writes manifests via ObjectWriter + tempfile::persist (rename).
    let local_handler: Arc<dyn CommitHandler> = if cfg!(target_os = "android") {
        Arc::new(UnsafeCommitHandler)
    } else if cfg!(windows) {
"@.TrimEnd("`r", "`n")

    if (-not $CommitContent.Contains($TargetSnippet)) {
        throw "Could not find expected commit_handler_from_url snippet in $CommitRsPath"
    }

    $UpdatedContent = $CommitContent.Replace($TargetSnippet, $ReplacementSnippet)
    $Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($CommitRsPath, $UpdatedContent, $Utf8NoBom)
    Write-Output "[OK] Patched Android UnsafeCommitHandler in rust/vendor/lance-table/src/io/commit.rs"
}
