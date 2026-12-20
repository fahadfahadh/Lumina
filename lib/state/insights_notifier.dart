import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../data/lancedb/lancedb_repository.dart';
import 'app_providers.dart';
import 'gallery_notifier.dart';

class LuminaMemory {
  final String id;
  final String title;
  final String subtitle;
  final int accentHex;
  final List<AssetEntity> assets;

  const LuminaMemory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.accentHex,
    required this.assets,
  });

  AssetEntity get coverAsset => assets.first;
}

class InsightsState {
  final Map<String, PhotoInsightRecord> byId;
  final List<DuplicateGroupRecord> duplicateGroups;
  final bool isLoadingDuplicates;
  final bool isExtractingOcr;
  final String? error;

  const InsightsState({
    this.byId = const {},
    this.duplicateGroups = const [],
    this.isLoadingDuplicates = false,
    this.isExtractingOcr = false,
    this.error,
  });

  PhotoInsightRecord? forMedia(String mediaId) => byId[mediaId];

  InsightsState copyWith({
    Map<String, PhotoInsightRecord>? byId,
    List<DuplicateGroupRecord>? duplicateGroups,
    bool? isLoadingDuplicates,
    bool? isExtractingOcr,
    String? error,
  }) {
    return InsightsState(
      byId: byId ?? this.byId,
      duplicateGroups: duplicateGroups ?? this.duplicateGroups,
      isLoadingDuplicates: isLoadingDuplicates ?? this.isLoadingDuplicates,
      isExtractingOcr: isExtractingOcr ?? this.isExtractingOcr,
      error: error,
    );
  }
}

class InsightsNotifier extends Notifier<InsightsState> {
  static const double blurryThreshold = 0.24;

  @override
  InsightsState build() => const InsightsState();

  Future<void> loadAll() async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return;
    try {
      final map = await repo.getAllInsights();
      state = state.copyWith(byId: map, error: null);
    } catch (e) {
      debugPrint('Lumina loadAll insights error: $e');
    }
  }

  void mergeInsights(List<PhotoInsightRecord> records) {
    if (records.isEmpty) return;
    final next = Map<String, PhotoInsightRecord>.from(state.byId);
    for (final rec in records) {
      final prev = next[rec.mediaId];
      // Preserve previously extracted OCR text if the new batch didn't re-run OCR
      final ocr = rec.ocrText.isNotEmpty ? rec.ocrText : (prev?.ocrText ?? '');
      next[rec.mediaId] = rec.copyWith(ocrText: ocr);
    }
    state = state.copyWith(byId: next);
  }

  /// Picks highest-scoring "Best Shots" for Smart Folder & Memory covers.
  List<AssetEntity> bestCoverAssets(
    List<AssetEntity> assets, {
    int count = 3,
  }) {
    if (assets.length <= count) return assets;
    final scored = assets.toList(growable: true);
    scored.sort((a, b) {
      final sa = state.byId[a.id]?.aestheticScore ?? 0.5;
      final sb = state.byId[b.id]?.aestheticScore ?? 0.5;
      return sb.compareTo(sa);
    });
    return scored.take(count).toList(growable: false);
  }

  /// Picks the single sharpest/highest-aesthetic Best Shot inside a duplicate group.
  String? bestShotMediaId(List<String> mediaIds) {
    if (mediaIds.isEmpty) return null;
    var bestId = mediaIds.first;
    var bestScore = -1.0;
    final assetById = ref.read(galleryProvider).assetById;
    for (final id in mediaIds) {
      final ins = state.byId[id];
      final asset = assetById[id];
      final resBonus =
          asset != null ? ((asset.width * asset.height) / 16000000.0).clamp(0.0, 0.25) : 0.0;
      final score = (ins?.aestheticScore ?? 0.5) * 0.55 +
          (ins?.blurScore ?? 0.5) * 0.35 +
          resBonus * 0.10;
      if (score > bestScore) {
        bestScore = score;
        bestId = id;
      }
    }
    return bestId;
  }

  List<AssetEntity> blurryAssets(List<AssetEntity> allAssets) {
    final list = <AssetEntity>[];
    for (final a in allAssets) {
      final ins = state.byId[a.id];
      if (ins != null && !ins.isScreenshot && ins.blurScore < blurryThreshold) {
        list.add(a);
      }
    }
    list.sort((a, b) {
      final ba = state.byId[a.id]?.blurScore ?? 1.0;
      final bb = state.byId[b.id]?.blurScore ?? 1.0;
      return ba.compareTo(bb);
    });
    return list;
  }

  List<AssetEntity> screenshotAssets(List<AssetEntity> allAssets) {
    return allAssets
        .where((a) => state.byId[a.id]?.isScreenshot ?? false)
        .toList(growable: false);
  }

  /// Curates themed highlight Stories from existing CLIP/insight signals (+0 MB extra model).
  List<LuminaMemory> buildMemories(GalleryState gallery) {
    final all = gallery.allAssets;
    if (all.length < 3 || gallery.indexedById.isEmpty) return const [];

    final memories = <LuminaMemory>[];

    List<AssetEntity> sortBest(List<AssetEntity> items, {int cap = 16}) {
      final copy = List<AssetEntity>.from(items);
      copy.sort((a, b) {
        final sa = state.byId[a.id]?.aestheticScore ?? 0.5;
        final sb = state.byId[b.id]?.aestheticScore ?? 0.5;
        return sb.compareTo(sa);
      });
      return copy.take(cap).toList(growable: false);
    }

    // 1. Recent Best Highlights (last 30 days)
    final cutoff30 = DateTime.now()
        .subtract(const Duration(days: 30))
        .millisecondsSinceEpoch ~/
        1000;
    final recent = all
        .where(
          (a) =>
              (a.createDateSecond ?? 0) >= cutoff30 &&
              !(state.byId[a.id]?.isScreenshot ?? false),
        )
        .toList(growable: false);
    if (recent.length >= 3) {
      memories.add(
        LuminaMemory(
          id: 'mem_recent',
          title: 'Recent Best',
          subtitle: 'Top shots this month',
          accentHex: 0xFFE8C58E,
          assets: sortBest(recent),
        ),
      );
    }

    // 2. Scenic Escapes
    final scenery = gallery.assetsForSmartFolder('scenery');
    if (scenery.length >= 3) {
      memories.add(
        LuminaMemory(
          id: 'mem_scenery',
          title: 'Scenic Escapes',
          subtitle: 'Landscapes & travel',
          accentHex: 0xFF7AD7F0,
          assets: sortBest(scenery),
        ),
      );
    }

    // 3. Golden & Warm Vibes
    final warm = all
        .where(
          (a) =>
              state.byId[a.id]?.colorBucket == 'Warm' &&
              !(state.byId[a.id]?.isScreenshot ?? false),
        )
        .toList(growable: false);
    if (warm.length >= 3) {
      memories.add(
        LuminaMemory(
          id: 'mem_warm',
          title: 'Golden Glow',
          subtitle: 'Warm tones & sunsets',
          accentHex: 0xFFFFB74D,
          assets: sortBest(warm),
        ),
      );
    }

    // 4. People & Moments
    final portraits = [
      ...gallery.assetsForSmartFolder('single_photo'),
      ...gallery.assetsForSmartFolder('group_photos'),
    ];
    if (portraits.length >= 3) {
      memories.add(
        LuminaMemory(
          id: 'mem_people',
          title: 'Best Portraits',
          subtitle: 'Faces & gatherings',
          accentHex: 0xFFF48FB1,
          assets: sortBest(portraits),
        ),
      );
    }

    // 5. Night & Neon
    final night = all
        .where((a) {
          final ins = state.byId[a.id];
          if (ins == null || ins.isScreenshot) return false;
          return ins.moodTag == 'Neon Night' ||
              ins.moodTag == 'Night' ||
              ins.colorBucket == 'Dark';
        })
        .toList(growable: false);
    if (night.length >= 3) {
      memories.add(
        LuminaMemory(
          id: 'mem_night',
          title: 'After Dark',
          subtitle: 'Night & neon lights',
          accentHex: 0xFF9B8CFF,
          assets: sortBest(night),
        ),
      );
    }

    return memories;
  }

  Future<void> refreshDuplicates({double threshold = 0.94}) async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return;
    state = state.copyWith(isLoadingDuplicates: true, error: null);
    try {
      final groups = await repo.findDuplicates(threshold: threshold);
      state = state.copyWith(
        duplicateGroups: groups,
        isLoadingDuplicates: false,
      );
    } catch (e) {
      state = state.copyWith(isLoadingDuplicates: false, error: e.toString());
    }
  }

  /// Extracts text on-demand (Live Text button in Viewer) and caches it in LanceDB.
  Future<String> extractAndSaveOcrForAsset(AssetEntity asset) async {
    final existing = state.byId[asset.id]?.ocrText ?? '';
    if (existing.isNotEmpty) return existing;

    state = state.copyWith(isExtractingOcr: true);
    try {
      final ocr = ref.read(ocrServiceProvider);
      final text = await ocr.extractTextFromAsset(asset);

      if (text.isNotEmpty) {
        final prev = state.byId[asset.id] ?? PhotoInsightRecord(mediaId: asset.id);
        final updated = prev.copyWith(
          ocrText: text,
          isScreenshot: true,
          updatedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        );
        final repo = ref.read(lanceDbRepoProvider);
        if (repo.isOpen) {
          await repo.upsertPhotoInsights([updated]);
        }
        mergeInsights([updated]);
      }
      return text;
    } finally {
      state = state.copyWith(isExtractingOcr: false);
    }
  }
}

final insightsProvider = NotifierProvider<InsightsNotifier, InsightsState>(
  InsightsNotifier.new,
);
