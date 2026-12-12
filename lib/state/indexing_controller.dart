import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../data/lancedb/lancedb_repository.dart';
import 'app_providers.dart';
import 'gallery_notifier.dart';
import 'smart_folders_notifier.dart';

enum IndexingPhase {
  idle,
  warmingUpModel,
  indexing,
  paused,
  compacting,
  complete,
}

class IndexingState {
  final IndexingPhase phase;
  final int processed;
  final int total;
  final AssetEntity? currentAsset;
  final String? lastAssignedFolderName;
  final int? lastAssignedFolderColor;
  final double photosPerSecond;
  final bool isMinimized;
  final String? error;

  const IndexingState({
    this.phase = IndexingPhase.idle,
    this.processed = 0,
    this.total = 0,
    this.currentAsset,
    this.lastAssignedFolderName,
    this.lastAssignedFolderColor,
    this.photosPerSecond = 0.0,
    this.isMinimized = false,
    this.error,
  });

  double get progress =>
      total <= 0 ? 0.0 : (processed / total).clamp(0.0, 1.0);

  bool get isActive =>
      phase == IndexingPhase.warmingUpModel ||
      phase == IndexingPhase.indexing ||
      phase == IndexingPhase.compacting;

  Duration? get estimatedRemaining {
    if (photosPerSecond <= 0.05 || processed >= total || total <= 0) {
      return null;
    }
    final secs = ((total - processed) / photosPerSecond).round();
    return Duration(seconds: secs);
  }

  IndexingState copyWith({
    IndexingPhase? phase,
    int? processed,
    int? total,
    AssetEntity? currentAsset,
    bool clearCurrentAsset = false,
    String? lastAssignedFolderName,
    int? lastAssignedFolderColor,
    double? photosPerSecond,
    bool? isMinimized,
    String? error,
  }) {
    return IndexingState(
      phase: phase ?? this.phase,
      processed: processed ?? this.processed,
      total: total ?? this.total,
      currentAsset:
          clearCurrentAsset ? null : (currentAsset ?? this.currentAsset),
      lastAssignedFolderName:
          lastAssignedFolderName ?? this.lastAssignedFolderName,
      lastAssignedFolderColor:
          lastAssignedFolderColor ?? this.lastAssignedFolderColor,
      photosPerSecond: photosPerSecond ?? this.photosPerSecond,
      isMinimized: isMinimized ?? this.isMinimized,
      error: error,
    );
  }
}

/// Incremental, zero-copy CLIP ViT-B/32 background indexing controller.
/// Processes photos sequentially from 320x320 MediaStore thumbnails with frame yields.
class IndexingController extends Notifier<IndexingState> {
  static const int _batchFlushSize = 16;
  bool _running = false;
  bool _paused = false;
  List<AssetEntity> _pendingAssets = const [];

  @override
  IndexingState build() => const IndexingState();

  void toggleMinimized() {
    state = state.copyWith(isMinimized: !state.isMinimized);
  }

  void syncAssets(List<AssetEntity> allAssets) =>
      startBackgroundPipeline(allAssets);

  void startBackgroundPipeline(List<AssetEntity> allAssets) {
    final snapshot = ref.read(galleryProvider).indexedById;
    final toIndex = <AssetEntity>[];

    for (final asset in allAssets) {
      final mod = asset.modifiedDateSecond ?? asset.createDateSecond ?? 0;
      final existing = snapshot[asset.id];
      if (existing == null || existing.modifiedAt != mod) {
        toIndex.add(asset);
      }
    }

    if (toIndex.isEmpty) {
      if (!_running) {
        state = IndexingState(
          phase: allAssets.isEmpty ? IndexingPhase.idle : IndexingPhase.complete,
          processed: allAssets.length,
          total: allAssets.length,
          isMinimized: state.isMinimized,
        );
      }
      return;
    }

    _pendingAssets = toIndex;
    if (!_running && !_paused) {
      Future.microtask(_runWorker);
    } else {
      state = state.copyWith(total: state.processed + toIndex.length);
    }
  }

  void pause() {
    _paused = true;
    state = state.copyWith(phase: IndexingPhase.paused);
  }

  void resume() {
    _paused = false;
    if (!_running && _pendingAssets.isNotEmpty) {
      Future.microtask(_runWorker);
    } else if (!_running) {
      startBackgroundPipeline(ref.read(galleryProvider.notifier).masterAssets);
    }
  }

  Future<void> rebuildAll() async {
    _paused = false;
    final masters = ref.read(galleryProvider.notifier).masterAssets;
    _pendingAssets = List<AssetEntity>.from(masters);
    if (!_running) {
      await _runWorker();
    }
  }

  Future<void> _runWorker() async {
    if (_running) return;
    _running = true;

    try {
      final queue = List<AssetEntity>.from(_pendingAssets);
      _pendingAssets = const [];

      state = IndexingState(
        phase: IndexingPhase.warmingUpModel,
        processed: 0,
        total: queue.length,
        currentAsset: queue.isNotEmpty ? queue.first : null,
        isMinimized: state.isMinimized,
      );

      final clip = ref.read(clipEngineProvider);
      final repo = ref.read(lanceDbRepoProvider);
      final foldersCtrl = ref.read(smartFoldersProvider.notifier);

      await clip.ensureInitialized();
      await foldersCtrl.ensureInitialized();

      if (_paused) {
        _pendingAssets = queue;
        state = state.copyWith(phase: IndexingPhase.paused);
        return;
      }

      state = state.copyWith(
        phase: IndexingPhase.indexing,
        processed: 0,
        total: queue.length,
      );

      final stopwatch = Stopwatch()..start();
      var lastUiEmitMs = 0;
      final batch = <PhotoUpsertEntry>[];
      var processedCount = 0;
      String? lastFolderName;
      int? lastFolderColor;

      for (final asset in queue) {
        if (_paused) {
          _pendingAssets = queue.sublist(processedCount);
          break;
        }

        try {
          final thumbBytes = await asset.thumbnailDataWithSize(
            const ThumbnailSize.square(320),
            format: ThumbnailFormat.jpeg,
            quality: 85,
          );

          if (thumbBytes != null && thumbBytes.isNotEmpty) {
            final vec = await clip.encodeImageBytes(thumbBytes);
            if (vec != null) {
              final existing = ref.read(galleryProvider).indexedById[asset.id];
              final (autoFolder, autoScore) = foldersCtrl.classifyVector(vec);
              final keepManual = existing?.isManualFolder ?? false;
              final assignedId =
                  keepManual ? existing!.smartFolderId : autoFolder;

              final folderRecord =
                  ref.read(smartFoldersProvider).findById(assignedId);
              if (folderRecord != null) {
                lastFolderName = folderRecord.name;
                lastFolderColor = folderRecord.colorHex;
              }

              batch.add(
                PhotoUpsertEntry(
                  mediaId: asset.id,
                  title: asset.title ?? 'IMG_${asset.id}',
                  albumName: asset.relativePath ?? 'Gallery',
                  width: asset.width,
                  height: asset.height,
                  createdAt: asset.createDateSecond ?? 0,
                  modifiedAt:
                      asset.modifiedDateSecond ?? asset.createDateSecond ?? 0,
                  smartFolderId: assignedId,
                  smartScore: keepManual ? existing!.smartScore : autoScore,
                  isManualFolder: keepManual,
                  isFavorite: existing?.isFavorite ?? false,
                  vector: vec,
                ),
              );
            }
          }
        } catch (e) {
          debugPrint('Skipping asset ${asset.id} during indexing: $e');
        }

        processedCount++;

        final flushed = batch.length >= _batchFlushSize;
        if (flushed) {
          await repo.upsertPhotos(batch);
          batch.clear();
          await ref.read(galleryProvider.notifier).refreshIndexSnapshot();
        }

        final elapsedMs = stopwatch.elapsedMilliseconds;
        if (flushed ||
            processedCount == queue.length ||
            (elapsedMs - lastUiEmitMs) >= 220) {
          lastUiEmitMs = elapsedMs;
          final rate = elapsedMs > 300
              ? processedCount / (elapsedMs / 1000.0)
              : 0.0;
          state = state.copyWith(
            phase: _paused ? IndexingPhase.paused : IndexingPhase.indexing,
            processed: processedCount,
            currentAsset: asset,
            lastAssignedFolderName: lastFolderName,
            lastAssignedFolderColor: lastFolderColor,
            photosPerSecond: rate,
          );
        }

        // Yield between photos so scrolling & UI stay at 120 FPS
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }

      if (batch.isNotEmpty) {
        await repo.upsertPhotos(batch);
        batch.clear();
      }

      if (!_paused) {
        state = state.copyWith(phase: IndexingPhase.compacting);
        await repo.compact();
        await ref.read(galleryProvider.notifier).refreshIndexSnapshot();
        state = state.copyWith(
          phase: IndexingPhase.complete,
          processed: queue.length,
          total: queue.length,
          clearCurrentAsset: true,
        );
      }
    } catch (e) {
      state = state.copyWith(
        phase: IndexingPhase.idle,
        error: e.toString(),
      );
    } finally {
      _running = false;
    }
  }
}

final indexingProvider = NotifierProvider<IndexingController, IndexingState>(
  IndexingController.new,
);
