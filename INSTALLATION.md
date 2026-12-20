# Lumina Installation & APK Build Guide

Complete step-by-step instructions to go from a fresh `git clone` to a release Android APK (`build/app/outputs/flutter-apk/app-release.apk`).

---

## Prerequisites

Install these tools before building:

| Tool | Required Version / Component |
| :--- | :--- |
| **Git** | Any recent version |
| **Flutter SDK** | `3.50.3` stable (Dart `3.14.3`+) |
| **JDK** | Java `17+` (`JAVA_HOME` configured) |
| **Android SDK** | Platform `android-36`, Build-Tools `36.0.0`, NDK `28.2.13676358` |
| **Rust** | `1.95+` with Android target + `cargo-ndk` |

Install the Rust Android target and `cargo-ndk` once:

```powershell
rustup target add aarch64-linux-android
cargo install cargo-ndk
```

---

## Quick Build (Windows PowerShell)

Run the commands below in order from your projects folder:

### 1. Clone the repository

```powershell
git clone https://github.com/fahadfahadh/Lumina.git
cd Lumina
```

### 2. Load toolchain environment (if using local bundled SDKs)

If you keep local `flutter/`, `android-sdk/`, or `jdk/` folders inside the repo root, load them into your shell:

```powershell
. .\scripts\env.ps1
```

*(Skip this if `flutter`, `java`, `cargo`, and `ANDROID_HOME` are already on your system `PATH`.)*

### 3. Download CLIP ONNX models & patch LanceDB for Android

Fetches the CLIP ViT-B/32 INT8 ONNX models into `assets/models/` and vendors + patches `lance-table 15.0.0` (`UnsafeCommitHandler` for Android SELinux):

```powershell
.\scripts\setup.ps1
```

### 4. Build embedded Rust LanceDB (`arm64-v8a`)

```powershell
Push-Location rust\lancedb_ffi
$env:CARGO_ENCODED_RUSTFLAGS = "-Clink-arg=-Wl,-z,max-page-size=16384" + [char]0x1f + "-Clink-arg=-Wl,--gc-sections"
cargo ndk -t arm64-v8a -P 24 -o ..\..\android\app\src\main\jniLibs build --release
Pop-Location
```

### 5. Install Flutter dependencies & build the Release APK

```powershell
flutter pub get
flutter build apk --release --target-platform android-arm64
```

Your release APK will be generated at:

```text
build\app\outputs\flutter-apk\app-release.apk
```

---

## Optional: Install Directly via ADB

Connect your Android phone (with **USB debugging** enabled) and run:

```powershell
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

> **OPPO / Realme / OnePlus (ColorOS) tip:** If `adb devices` shows nothing even when USB debugging is on, switch USB connection mode to **Charging only**, toggle **USB debugging** on, and enable **Disable permission monitoring** in Developer Options.

---

## Optional: Run Verification Checks

```powershell
# Verify Rust LanceDB FFI unit & vector search tests
Push-Location rust\lancedb_ffi
cargo test --release -- --nocapture
Pop-Location

# Verify Dart analyzer and Flutter unit/widget tests
flutter analyze
flutter test
```

---

## macOS / Linux (Bash) Equivalent

```bash
# 1. Clone & enter repo
git clone https://github.com/fahadfahadh/Lumina.git
cd Lumina

# 2. Download CLIP ViT-B/32 INT8 + YuNet/SFace INT8 ONNX models
mkdir -p assets/models rust/vendor
curl -fL --retry 5 -o assets/models/vision_model_quantized.onnx \
  https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/main/onnx/vision_model_quantized.onnx
curl -fL --retry 5 -o assets/models/text_model_quantized.onnx \
  https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/main/onnx/text_model_quantized.onnx
curl -fL --retry 5 -o assets/models/face_detection_yunet_2023mar.onnx \
  https://huggingface.co/opencv/face_detection_yunet/resolve/main/face_detection_yunet_2023mar.onnx
curl -fL --retry 5 -o assets/models/face_recognition_sface_2021dec_int8bq.onnx \
  https://huggingface.co/opencv/face_recognition_sface/resolve/main/face_recognition_sface_2021dec_int8bq.onnx

# 3. Vendor lance-table 15.0.0 & apply Android UnsafeCommitHandler patch
curl -fL --retry 5 -o rust/vendor/lance-table-15.0.0.crate \
  https://static.crates.io/crates/lance-table/lance-table-15.0.0.crate
tar -xzf rust/vendor/lance-table-15.0.0.crate -C rust/vendor
mv rust/vendor/lance-table-15.0.0 rust/vendor/lance-table
rm rust/vendor/lance-table-15.0.0.crate
python3 -c '
p = "rust/vendor/lance-table/src/io/commit.rs"
s = open(p).read()
old = "    let local_handler: Arc<dyn CommitHandler> = if cfg!(windows) {"
new = """    let local_handler: Arc<dyn CommitHandler> = if cfg!(target_os = "android") {
        Arc::new(UnsafeCommitHandler)
    } else if cfg!(windows) {"""
assert old in s
open(p, "w").write(s.replace(old, new, 1))
'

# 4. Build Rust LanceDB FFI for Android arm64-v8a
(
  cd rust/lancedb_ffi
  CARGO_ENCODED_RUSTFLAGS=$'-Clink-arg=-Wl,-z,max-page-size=16384\x1f-Clink-arg=-Wl,--gc-sections' \
    cargo ndk -t arm64-v8a -P 24 -o ../../android/app/src/main/jniLibs build --release
)

# 5. Build Release APK & install
flutter pub get
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```
