# Lumina — 100% On-Device AI Photo Gallery & Viewer

**Lumina** is a completely offline, zero-copy Android photo gallery, full-featured images-only viewer, semantic visual search engine, and virtual AI Smart Folder organizer built with **Flutter**, **CLIP ViT-B/32 INT8 ONNX**, and embedded **Rust LanceDB**.

## Key Architecture

- **Zento CLIP ViT-B/32 INT8 Pipeline (`lib/data/clip/`)**
  - Uses `Xenova/clip-vit-base-patch32` INT8 quantized ONNX vision & text encoders (`assets/models/vision_model_quantized.onnx`, `assets/models/text_model_quantized.onnx`) via `flutter_onnxruntime`.
  - Faithful CLIP BPE tokenizer (`BOS=49406`, `EOS=49407`, `maxLen=77`) and EXIF-aware NCHW `224x224` preprocessing inside background Dart isolates.
- **Embedded Rust LanceDB Vector Store (`rust/lancedb_ffi/` & `lib/data/lancedb/`)**
  - Runs `lancedb 0.42.1` + Apache Arrow directly on-device via C-ABI FFI (`liblancedb_ffi.so` for `arm64-v8a`, `lancedb_ffi.dll` for Windows tests).
  - Includes an Android SELinux `UnsafeCommitHandler` patch on `lance-table 15.0.0` (`rust/vendor/lance-table`).
  - Zero-copy indexing: stores only MediaStore `media_id` pointers, metadata, and 512-D embeddings (**0 bytes of copied images**).
- **Virtual AI Smart Auto-Folders (`lib/state/smart_folders_notifier.dart`)**
  - Built-in suggested Smart Folders: **Documents**, **Group Photos**, **Single Photo**, **Scenery**, and **Wallpapers**.
  - Add any custom folder name & visual hint to instantly reclassify AI-managed photos inside LanceDB without moving or duplicating files on disk.
- **Images-Only Gallery & Pro Viewer (`lib/ui/`)**
  - Strict `RequestType.image` MediaStore filtering with smooth Android 7–16 permission onboarding.
  - Pinch-to-scale timeline grid, multi-select batch actions, 1x–6x zoomable Pro Viewer, synchronized filmstrip scrubber, Ken Burns slideshow, live RGB histogram + EXIF inspector, **More Like This** similarity search, and native Android **Set as Wallpaper** (Home / Lock / Both).

## Build & Verification

For full step-by-step instructions from `git clone` to `app-release.apk`, see [INSTALLATION.md](INSTALLATION.md).

```powershell
. .\scripts\env.ps1
.\scripts\setup.ps1

# Rust LanceDB FFI tests
Set-Location rust\lancedb_ffi
cargo test --release -- --nocapture

# Dart static analysis & Flutter tests (CLIP, LanceDB FFI, Widget tests)
flutter analyze
flutter test

# Production Release APK (arm64-v8a)
flutter build apk --release --target-platform android-arm64
```
