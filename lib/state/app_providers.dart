import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/ai/clip_insights_classifier.dart';
import '../data/ai/face_onnx_engine.dart';
import '../data/ai/ocr_service.dart';
import '../data/clip/clip_onnx_engine.dart';
import '../data/lancedb/lancedb_repository.dart';
import '../data/media/media_gallery_service.dart';
import '../data/system/wallpaper_service.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden in main()');
});

final mediaGalleryServiceProvider = Provider<MediaGalleryService>(
  (ref) => MediaGalleryService(),
);

final wallpaperServiceProvider = Provider<WallpaperService>(
  (ref) => WallpaperService(),
);

final clipEngineProvider = Provider<ClipOnnxEngine>((ref) {
  final engine = ClipOnnxEngine(nativeRepo: ref.read(lanceDbRepoProvider));
  ref.onDispose(() => engine.dispose());
  return engine;
});

final lanceDbRepoProvider = Provider<LanceDbRepository>((ref) {
  final repo = LanceDbRepository();
  ref.onDispose(() => repo.close());
  return repo;
});

final clipInsightsClassifierProvider = Provider<ClipInsightsClassifier>(
  (ref) => ClipInsightsClassifier(ref.read(clipEngineProvider)),
);

final ocrServiceProvider = Provider<OcrService>((ref) {
  final svc = OcrService();
  ref.onDispose(() => svc.dispose());
  return svc;
});

final faceEngineProvider = Provider<FaceOnnxEngine>((ref) {
  final engine = FaceOnnxEngine();
  ref.onDispose(() => engine.dispose());
  return engine;
});

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _prefKey = 'lumina_theme_mode';

  @override
  ThemeMode build() {
    final prefs = ref.read(sharedPreferencesProvider);
    final raw = prefs.getString(_prefKey);
    if (raw == 'light') return ThemeMode.light;
    return ThemeMode.dark;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(_prefKey, mode == ThemeMode.light ? 'light' : 'dark');
  }

  Future<void> toggle() =>
      setThemeMode(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class GridColumnsNotifier extends Notifier<int> {
  static const _prefKey = 'lumina_grid_cols';

  @override
  int build() {
    final prefs = ref.read(sharedPreferencesProvider);
    return (prefs.getInt(_prefKey) ?? 3).clamp(2, 5);
  }

  Future<void> setColumns(int cols) async {
    final clamped = cols.clamp(2, 5);
    if (clamped == state) return;
    state = clamped;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(_prefKey, clamped);
  }
}

final gridColumnsProvider = NotifierProvider<GridColumnsNotifier, int>(
  GridColumnsNotifier.new,
);

class ActiveTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) {
    state = index.clamp(0, 3);
  }
}

final activeTabProvider = NotifierProvider<ActiveTabNotifier, int>(
  ActiveTabNotifier.new,
);
