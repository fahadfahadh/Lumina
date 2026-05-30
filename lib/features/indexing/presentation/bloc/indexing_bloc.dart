import 'dart:typed_data';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../data/datasources/exif_datasource.dart';
import '../../data/datasources/tflite_embedding_datasource.dart';
import '../../../../objectbox/indexed_photo.dart';
import '../../../../main.dart';
import '../../../../objectbox.g.dart';

// ── Events ────────────────────────────────────────────────────────────────

abstract class IndexingEvent extends Equatable {
  @override List<Object?> get props => [];
}

class IndexingStart extends IndexingEvent {}
class IndexingForceReindex extends IndexingEvent {}
class IndexingPause extends IndexingEvent {}
class _IndexingProgress extends IndexingEvent {
  final int done;
  final int total;
  _IndexingProgress(this.done, this.total);
  @override List<Object?> get props => [done, total];
}
class _IndexingDone extends IndexingEvent {}
class _IndexingFailed extends IndexingEvent {
  final String message;
  _IndexingFailed(this.message);
  @override List<Object?> get props => [message];
}

// ── States ────────────────────────────────────────────────────────────────

abstract class IndexingState extends Equatable {
  @override List<Object?> get props => [];
}

class IndexingIdle extends IndexingState {}
class IndexingRunning extends IndexingState {
  final int done;
  final int total;
  final String phase;
  IndexingRunning({required this.done, required this.total, this.phase = 'Indexing'});
  double get progress => total == 0 ? 0.0 : done / total;
  @override List<Object?> get props => [done, total, phase];
}
class IndexingComplete extends IndexingState {
  final int total;
  IndexingComplete(this.total);
  @override List<Object?> get props => [total];
}
class IndexingError extends IndexingState {
  final String message;
  IndexingError(this.message);
  @override List<Object?> get props => [message];
}

// ── BLoC ──────────────────────────────────────────────────────────────────

/// Current embedding schema version.
/// Increment this when the embedding pipeline changes so old embeddings
/// are automatically re-generated on next indexing run.
const int _kCurrentEmbeddingVersion = 1;

class IndexingBloc extends Bloc<IndexingEvent, IndexingState> {
  final _embedding = TfliteEmbeddingDatasource();
  final _exif = ExifDatasource();
  bool _paused = false;

  IndexingBloc(dynamic datasource) : super(IndexingIdle()) {
    on<IndexingStart>(_onStart);
    on<IndexingForceReindex>(_onForceReindex);
    on<IndexingPause>(_onPause);
    on<_IndexingProgress>((e, emit) =>
        emit(IndexingRunning(done: e.done, total: e.total)));
    on<_IndexingDone>((_, emit) {
      final prev = state;
      final total = prev is IndexingRunning ? prev.total : 0;
      emit(IndexingComplete(total));
    });
    on<_IndexingFailed>((e, emit) => emit(IndexingError(e.message)));
  }

  /// Force re-index: clears all embedding data so every photo is re-processed.
  Future<void> _onForceReindex(
      IndexingForceReindex event, Emitter<IndexingState> emit) async {
    final box = globalStore.photoBox;
    // Reset all embedding versions to 0 — they will be re-embedded on next run
    final all = box.getAll();
    for (final photo in all) {
      photo.embeddingVersion = 0;
      photo.embedding = null;
    }
    box.putMany(all);
    add(IndexingStart());
  }

  Future<void> _onStart(IndexingStart event, Emitter<IndexingState> emit) async {
    _paused = false;
    emit(IndexingRunning(done: 0, total: 0, phase: 'Loading AI models…'));

    try {
      await _embedding.loadModels();
    } catch (e) {
      // Models may not be present yet — index metadata only
    }

    final box = globalStore.photoBox;

    // Get all albums via photo_manager
    final albums = await PhotoManager.getAssetPathList(type: RequestType.image);
    if (albums.isEmpty) {
      add(_IndexingDone());
      return;
    }

    final allAlbum = albums.first; // "All Photos" is always first
    final total = await allAlbum.assetCountAsync;
    add(_IndexingProgress(0, total));

    int done = 0;
    const batchSize = 30;

    for (int page = 0; done < total && !_paused; page++) {
      final assets = await allAlbum.getAssetListPaged(page: page, size: batchSize);
      if (assets.isEmpty) break;

      // Check existing records
      final existingMap = <String, IndexedPhoto>{};
      box
          .query(IndexedPhoto_.assetId.oneOf(assets.map((a) => a.id).toList()))
          .build()
          .find()
          .forEach((p) => existingMap[p.assetId] = p);

      for (final asset in assets) {
        if (_paused) break;

        final existing = existingMap[asset.id];

        // Skip if already indexed with current embedding version
        if (existing != null &&
            existing.embeddingVersion >= _kCurrentEmbeddingVersion) {
          done++;
          continue;
        }

        // Create or update record
        final indexed = existing ?? IndexedPhoto();
        indexed
          ..assetId   = asset.id
          ..filePath  = asset.relativePath ?? ''
          ..fileName  = asset.title ?? ''      // e.g. "IMG_20231105_120304.jpg"
          ..albumName = allAlbum.name
          ..date      = asset.createDateTime
          ..widthPx   = asset.width
          ..heightPx  = asset.height;

        // Thumbnail bytes (224×224) for embedding + EXIF
        final Uint8List? thumb = await asset.thumbnailDataWithSize(
          const ThumbnailSize(224, 224),
          quality: 95,
        );

        // EXIF extraction
        if (thumb != null) {
          try {
            final exifMap = await _exif.extractExif(thumb);
            indexed.exifJson = _exif.toJson(exifMap);
          } catch (_) {}
        }

        // Embedding computation — only if models loaded
        if (thumb != null && _embedding.isImageLoaded) {
          try {
            indexed.embedding = await _embedding.embedImage(thumb);
            indexed.embeddingVersion = _kCurrentEmbeddingVersion;
          } catch (_) {
            // Leave embeddingVersion = 0 so it retries next time
          }
        }

        box.put(indexed);
        done++;
        add(_IndexingProgress(done, total));

        // Yield to event loop every 5 images to stay responsive
        if (done % 5 == 0) {
          await Future.delayed(Duration.zero);
        }
      }
    }

    add(_IndexingDone());
  }

  void _onPause(IndexingPause event, Emitter<IndexingState> emit) {
    _paused = true;
  }

  @override
  Future<void> close() {
    _embedding.dispose();
    return super.close();
  }
}
