import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../core/performance/ui_interaction_gate.dart';
import '../data/lancedb/lancedb_repository.dart';
import 'app_providers.dart';
import 'gallery_notifier.dart';
import 'insights_notifier.dart';
import 'people_notifier.dart';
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

/// Pipelined, batched zero-copy CLIP ViT-B/32 background indexing controller.
/// - Prefetches next batch of 256×256 JPEG thumbnails while ONNX embeds the current batch of 8.
/// - Uses native Rust `rayon` preprocessing + dynamic batched ONNX Runtime inference.
/// - Flushes LanceDB every 64 photos with incremental in-memory merge (no full readbacks).
/// - Yields whenever the user scrolls, switches tabs, or reloads.
class IndexingController extends Notifier<IndexingState> {
  static const int _clipBatchSize = 8;
  static const int _thumbConcurrency = 4;
  static const int _dbFlushSize = 64;
  static const int _compactEvery = 1000;
  static const ThumbnailSize _clipThumbSize = ThumbnailSize.square(256);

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

  Future<List<Uint8List?>> _prefetchThumbBatch(List<AssetEntity> assets) async {
    final out = List<Uint8List?>.filled(assets.length, null);
    var nextIdx = 0;

    Future<void> worker() async {
      while (true) {
        final idx = nextIdx++;
        if (idx >= assets.length) return;
        try {
          out[idx] = await assets[idx].thumbnailDataWithSize(
            _clipThumbSize,
            format: ThumbnailFormat.jpeg,
            quality: 80,
          );
        } catch (e) {
          debugPrint('Thumbnail fetch skipped for ${assets[idx].id}: $e');
          out[idx] = null;
        }
      }
    }

    final workers = assets.length < _thumbConcurrency
        ? assets.length
        : _thumbConcurrency;
    await Future.wait(List.generate(workers, (_) => worker()));
    return out;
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
      final insightsClassifier = ref.read(clipInsightsClassifierProvider);
      final ocrService = ref.read(ocrServiceProvider);
      final repo = ref.read(lanceDbRepoProvider);
      final foldersCtrl = ref.read(smartFoldersProvider.notifier);

      await clip.ensureInitialized();
      await insightsClassifier.ensureInitialized();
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
      final dbBatch = <PhotoUpsertEntry>[];
      final insightBatch = <PhotoInsightRecord>[];
      final faceBatch = <FaceDetectionRecord>[];
      final faceCandidateAssets = <AssetEntity>[];
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      var processedCount = 0;
      var sinceLastCompact = 0;
      String? lastFolderName;
      int? lastFolderColor;

      // Double-buffered prefetch: start loading batch 0 thumbnails immediately
      var batchStart = 0;
      Future<List<Uint8List?>>? nextThumbFuture;
      if (queue.isNotEmpty) {
        final firstEnd = queue.length < _clipBatchSize
            ? queue.length
            : _clipBatchSize;
        nextThumbFuture = _prefetchThumbBatch(queue.sublist(0, firstEnd));
      }

      while (batchStart < queue.length) {
        if (_paused) {
          _pendingAssets = queue.sublist(batchStart);
          break;
        }

        await UiInteractionGate.instance.yieldIfBusy();
        if (_paused) {
          _pendingAssets = queue.sublist(batchStart);
          break;
        }

        final batchEnd = (batchStart + _clipBatchSize) > queue.length
            ? queue.length
            : batchStart + _clipBatchSize;
        final batchAssets = queue.sublist(batchStart, batchEnd);
        final thumbBytesList = await nextThumbFuture!;

        // Immediately kick off prefetch for the NEXT batch while ONNX runs on THIS batch
        if (batchEnd < queue.length) {
          final lookaheadEnd = (batchEnd + _clipBatchSize) > queue.length
              ? queue.length
              : batchEnd + _clipBatchSize;
          nextThumbFuture =
              _prefetchThumbBatch(queue.sublist(batchEnd, lookaheadEnd));
        } else {
          nextThumbFuture = null;
        }

        // Collect valid compressed thumbnail slices
        final validBytes = <Uint8List>[];
        final validAssetPositions = <int>[];
        for (var i = 0; i < thumbBytesList.length; i++) {
          final b = thumbBytesList[i];
          if (b != null && b.isNotEmpty) {
            validBytes.add(b);
            validAssetPositions.add(i);
          }
        }

        if (validBytes.isNotEmpty) {
          try {
            final analyzed = await clip.encodeAndAnalyzeImageBatch(validBytes);
            final embeddings = analyzed.vectors;
            final metrics = analyzed.metrics;
            final existingMap = ref.read(galleryProvider).indexedById;
            final foldersState = ref.read(smartFoldersProvider);

            for (var k = 0; k < embeddings.length; k++) {
              final vec = embeddings[k];
              if (vec == null) continue;
              final asset = batchAssets[validAssetPositions[k]];
              final metric = k < metrics.length ? metrics[k] : null;
              final existing = existingMap[asset.id];
              final (autoFolder, autoScore) = foldersCtrl.classifyVector(vec);
              final keepManual = existing?.isManualFolder ?? false;
              final assignedId =
                  keepManual ? existing!.smartFolderId : autoFolder;

              final folderRecord = foldersState.findById(assignedId);
              if (folderRecord != null) {
                lastFolderName = folderRecord.name;
                lastFolderColor = folderRecord.colorHex;
              }

              dbBatch.add(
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

              final ins = insightsClassifier.classify(
                imageVec: vec,
                metrics: metric,
                smartFolderId: assignedId,
              );

              var ocrText = '';
              if (assignedId == 'documents' || ins.isScreenshot) {
                ocrText = await ocrService.extractTextFromAsset(asset);
              }
              if (ins.likelyHasPerson && !ins.isScreenshot) {
                faceCandidateAssets.add(asset);
              }

              insightBatch.add(
                PhotoInsightRecord(
                  mediaId: asset.id,
                  ocrText: ocrText,
                  blurScore: metric?.blurScore ?? 0.55,
                  aestheticScore: ins.aestheticScore,
                  dominantColor: metric?.dominantColor ?? 0xFF888888,
                  colorBucket: metric?.colorBucket ?? 'Neutral',
                  moodTag: ins.moodTag,
                  autoTags: ins.autoTags,
                  isScreenshot: ins.isScreenshot,
                  updatedAt: nowSec,
                ),
              );
            }
          } catch (e) {
            debugPrint('Batch CLIP inference error at $batchStart: $e');
          }
        }

        processedCount += batchAssets.length;
        sinceLastCompact += batchAssets.length;
        batchStart = batchEnd;

        final flushed = dbBatch.length >= _dbFlushSize;
        if (flushed) {
          final toFlush = List<PhotoUpsertEntry>.from(dbBatch);
          final insFlush = List<PhotoInsightRecord>.from(insightBatch);
          dbBatch.clear();
          insightBatch.clear();
          await repo.upsertPhotos(toFlush);
          if (insFlush.isNotEmpty) {
            await repo.upsertPhotoInsights(insFlush);
            ref.read(insightsProvider.notifier).mergeInsights(insFlush);
          }
          ref.read(galleryProvider.notifier).mergeIndexedEntries(toFlush);
        }

        if (!_paused && sinceLastCompact >= _compactEvery) {
          sinceLastCompact = 0;
          await repo.compact();
        }

        final elapsedMs = stopwatch.elapsedMilliseconds;
        if (flushed ||
            processedCount >= queue.length ||
            (elapsedMs - lastUiEmitMs) >= 200) {
          lastUiEmitMs = elapsedMs;
          final rate = elapsedMs > 300
              ? processedCount / (elapsedMs / 1000.0)
              : 0.0;
          state = state.copyWith(
            phase: _paused ? IndexingPhase.paused : IndexingPhase.indexing,
            processed: processedCount,
            currentAsset: batchAssets.last,
            lastAssignedFolderName: lastFolderName,
            lastAssignedFolderColor: lastFolderColor,
            photosPerSecond: rate,
          );
        }

        // Brief yield so touch/scroll events are processed immediately
        await Future<void>.delayed(const Duration(milliseconds: 6));
      }

      if (dbBatch.isNotEmpty) {
        final toFlush = List<PhotoUpsertEntry>.from(dbBatch);
        dbBatch.clear();
        await repo.upsertPhotos(toFlush);
        ref.read(galleryProvider.notifier).mergeIndexedEntries(toFlush);
      }
      if (insightBatch.isNotEmpty) {
        final insFlush = List<PhotoInsightRecord>.from(insightBatch);
        insightBatch.clear();
        await repo.upsertPhotoInsights(insFlush);
        ref.read(insightsProvider.notifier).mergeInsights(insFlush);
      }

      // Opportunistic YuNet + SFace pass on portrait/people photos
      if (!_paused && faceCandidateAssets.isNotEmpty) {
        try {
          final faceEngine = ref.read(faceEngineProvider);
          await faceEngine.ensureInitialized();
          for (final asset in faceCandidateAssets.take(120)) {
            if (_paused) break;
            await UiInteractionGate.instance.yieldIfBusy();
            final bytes = await asset.thumbnailDataWithSize(
              const ThumbnailSize.square(420),
              format: ThumbnailFormat.jpeg,
              quality: 84,
            );
            if (bytes != null && bytes.isNotEmpty) {
              final faces = await faceEngine.detectAndEmbedFaces(bytes);
              for (var i = 0; i < faces.length; i++) {
                final f = faces[i];
                faceBatch.add(
                  FaceDetectionRecord(
                    faceId: '${asset.id}_$i',
                    mediaId: asset.id,
                    bboxX: f.bboxX,
                    bboxY: f.bboxY,
                    bboxW: f.bboxW,
                    bboxH: f.bboxH,
                    confidence: f.confidence,
                    vector: f.embedding128,
                  ),
                );
              }
            }
          }
          if (faceBatch.isNotEmpty) {
            await repo.upsertFaces(faceBatch);
            await repo.clusterFaces(threshold: 0.42);
            await ref.read(peopleProvider.notifier).loadPeople();
          }
        } catch (e) {
          debugPrint('Background face indexing skipped: $e');
        }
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
