import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'lancedb_bindings.dart';

class IndexedPhotoRecord {
  final String mediaId;
  final int modifiedAt;
  final String smartFolderId;
  final double smartScore;
  final bool isManualFolder;
  final bool isFavorite;

  const IndexedPhotoRecord({
    required this.mediaId,
    required this.modifiedAt,
    required this.smartFolderId,
    required this.smartScore,
    required this.isManualFolder,
    required this.isFavorite,
  });

  factory IndexedPhotoRecord.fromJson(Map<String, dynamic> json) {
    return IndexedPhotoRecord(
      mediaId: json['media_id'] as String,
      modifiedAt: (json['modified_at'] as num).toInt(),
      smartFolderId: json['smart_folder_id'] as String,
      smartScore: (json['smart_score'] as num).toDouble(),
      isManualFolder: json['is_manual_folder'] as bool,
      isFavorite: json['is_favorite'] as bool,
    );
  }
}

class PhotoUpsertEntry {
  final String mediaId;
  final String title;
  final String albumName;
  final int width;
  final int height;
  final int createdAt;
  final int modifiedAt;
  final String smartFolderId;
  final double smartScore;
  final bool isManualFolder;
  final bool isFavorite;
  final Float32List vector;

  const PhotoUpsertEntry({
    required this.mediaId,
    required this.title,
    required this.albumName,
    required this.width,
    required this.height,
    required this.createdAt,
    required this.modifiedAt,
    required this.smartFolderId,
    required this.smartScore,
    required this.isManualFolder,
    required this.isFavorite,
    required this.vector,
  });

  Map<String, dynamic> toMetaJson() => {
        'media_id': mediaId,
        'title': title,
        'album_name': albumName,
        'width': width,
        'height': height,
        'created_at': createdAt,
        'modified_at': modifiedAt,
        'smart_folder_id': smartFolderId,
        'smart_score': smartScore,
        'is_manual_folder': isManualFolder,
        'is_favorite': isFavorite,
      };
}

class SmartFolderRecord {
  final String folderId;
  final String name;
  final String prompt;
  final String iconName;
  final int colorHex;
  final bool isSystem;
  final int sortOrder;
  final Float32List vector;

  const SmartFolderRecord({
    required this.folderId,
    required this.name,
    required this.prompt,
    required this.iconName,
    required this.colorHex,
    required this.isSystem,
    required this.sortOrder,
    required this.vector,
  });

  Map<String, dynamic> toMetaJson() => {
        'folder_id': folderId,
        'name': name,
        'prompt': prompt,
        'icon_name': iconName,
        'color_hex': colorHex,
        'is_system': isSystem,
        'sort_order': sortOrder,
      };

  factory SmartFolderRecord.fromJson(Map<String, dynamic> json) {
    final rawVec = (json['vector'] as List<dynamic>)
        .map((e) => (e as num).toDouble())
        .toList(growable: false);
    return SmartFolderRecord(
      folderId: json['folder_id'] as String,
      name: json['name'] as String,
      prompt: json['prompt'] as String,
      iconName: json['icon_name'] as String,
      colorHex: (json['color_hex'] as num).toInt(),
      isSystem: json['is_system'] as bool,
      sortOrder: (json['sort_order'] as num).toInt(),
      vector: Float32List.fromList(rawVec),
    );
  }
}

class VectorSearchHit {
  final String mediaId;
  final String title;
  final String albumName;
  final String smartFolderId;
  final double smartScore;
  final bool isFavorite;
  final double distance;
  final double similarity;

  const VectorSearchHit({
    required this.mediaId,
    required this.title,
    required this.albumName,
    required this.smartFolderId,
    required this.smartScore,
    required this.isFavorite,
    required this.distance,
    required this.similarity,
  });

  factory VectorSearchHit.fromJson(Map<String, dynamic> json) {
    return VectorSearchHit(
      mediaId: json['media_id'] as String,
      title: json['title'] as String,
      albumName: json['album_name'] as String,
      smartFolderId: json['smart_folder_id'] as String,
      smartScore: (json['smart_score'] as num).toDouble(),
      isFavorite: json['is_favorite'] as bool,
      distance: (json['distance'] as num).toDouble(),
      similarity: (json['similarity'] as num).toDouble(),
    );
  }
}

class IndexSnapshot {
  final Map<String, IndexedPhotoRecord> byMediaId;
  final int storageBytes;

  const IndexSnapshot({
    required this.byMediaId,
    required this.storageBytes,
  });
}

class ReclassifyResult {
  final int reclassified;
  final int totalNonManual;

  const ReclassifyResult({
    required this.reclassified,
    required this.totalNonManual,
  });
}

class ImageVisualMetrics {
  final double blurScore;
  final int dominantColor;
  final String colorBucket;
  final double brightness;
  final double contrast;

  const ImageVisualMetrics({
    required this.blurScore,
    required this.dominantColor,
    required this.colorBucket,
    required this.brightness,
    required this.contrast,
  });

  factory ImageVisualMetrics.fromJson(Map<String, dynamic> json) {
    return ImageVisualMetrics(
      blurScore: (json['blur_score'] as num).toDouble(),
      dominantColor: (json['dominant_color'] as num).toInt(),
      colorBucket: json['color_bucket'] as String,
      brightness: (json['brightness'] as num).toDouble(),
      contrast: (json['contrast'] as num).toDouble(),
    );
  }
}

class PhotoInsightRecord {
  final String mediaId;
  final String ocrText;
  final double blurScore;
  final double aestheticScore;
  final int dominantColor;
  final String colorBucket;
  final String moodTag;
  final List<String> autoTags;
  final bool isScreenshot;
  final int updatedAt;

  const PhotoInsightRecord({
    required this.mediaId,
    this.ocrText = '',
    this.blurScore = 0.5,
    this.aestheticScore = 0.5,
    this.dominantColor = 0xFF888888,
    this.colorBucket = 'Neutral',
    this.moodTag = 'Nature',
    this.autoTags = const [],
    this.isScreenshot = false,
    this.updatedAt = 0,
  });

  PhotoInsightRecord copyWith({
    String? ocrText,
    double? blurScore,
    double? aestheticScore,
    int? dominantColor,
    String? colorBucket,
    String? moodTag,
    List<String>? autoTags,
    bool? isScreenshot,
    int? updatedAt,
  }) {
    return PhotoInsightRecord(
      mediaId: mediaId,
      ocrText: ocrText ?? this.ocrText,
      blurScore: blurScore ?? this.blurScore,
      aestheticScore: aestheticScore ?? this.aestheticScore,
      dominantColor: dominantColor ?? this.dominantColor,
      colorBucket: colorBucket ?? this.colorBucket,
      moodTag: moodTag ?? this.moodTag,
      autoTags: autoTags ?? this.autoTags,
      isScreenshot: isScreenshot ?? this.isScreenshot,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'media_id': mediaId,
        'ocr_text': ocrText,
        'blur_score': blurScore,
        'aesthetic_score': aestheticScore,
        'dominant_color': dominantColor,
        'color_bucket': colorBucket,
        'mood_tag': moodTag,
        'auto_tags_json': jsonEncode(autoTags),
        'is_screenshot': isScreenshot,
        'updated_at': updatedAt,
      };

  factory PhotoInsightRecord.fromJson(Map<String, dynamic> json) {
    List<String> parsedTags = const [];
    final rawTags = json['auto_tags_json'] as String? ?? '';
    if (rawTags.isNotEmpty) {
      try {
        parsedTags = (jsonDecode(rawTags) as List<dynamic>).cast<String>();
      } catch (_) {}
    }
    return PhotoInsightRecord(
      mediaId: json['media_id'] as String,
      ocrText: json['ocr_text'] as String? ?? '',
      blurScore: (json['blur_score'] as num? ?? 0.5).toDouble(),
      aestheticScore: (json['aesthetic_score'] as num? ?? 0.5).toDouble(),
      dominantColor: (json['dominant_color'] as num? ?? 0xFF888888).toInt(),
      colorBucket: json['color_bucket'] as String? ?? 'Neutral',
      moodTag: json['mood_tag'] as String? ?? 'Nature',
      autoTags: parsedTags,
      isScreenshot: json['is_screenshot'] as bool? ?? false,
      updatedAt: (json['updated_at'] as num? ?? 0).toInt(),
    );
  }
}

class OcrSearchHit {
  final String mediaId;
  final String snippet;

  const OcrSearchHit({
    required this.mediaId,
    required this.snippet,
  });

  factory OcrSearchHit.fromJson(Map<String, dynamic> json) {
    return OcrSearchHit(
      mediaId: json['media_id'] as String,
      snippet: json['snippet'] as String? ?? '',
    );
  }
}

class DuplicateGroupRecord {
  final String groupId;
  final List<String> mediaIds;
  final double maxSimilarity;

  const DuplicateGroupRecord({
    required this.groupId,
    required this.mediaIds,
    required this.maxSimilarity,
  });

  factory DuplicateGroupRecord.fromJson(Map<String, dynamic> json) {
    return DuplicateGroupRecord(
      groupId: json['group_id'] as String,
      mediaIds: (json['media_ids'] as List<dynamic>).cast<String>(),
      maxSimilarity: (json['max_similarity'] as num).toDouble(),
    );
  }
}

class FaceDetectionRecord {
  final String faceId;
  final String mediaId;
  final double bboxX;
  final double bboxY;
  final double bboxW;
  final double bboxH;
  final double confidence;
  final String clusterId;
  final String personName;
  final Float32List vector;

  const FaceDetectionRecord({
    required this.faceId,
    required this.mediaId,
    required this.bboxX,
    required this.bboxY,
    required this.bboxW,
    required this.bboxH,
    required this.confidence,
    this.clusterId = '',
    this.personName = '',
    required this.vector,
  });

  Map<String, dynamic> toMetaJson() => {
        'face_id': faceId,
        'media_id': mediaId,
        'bbox_x': bboxX,
        'bbox_y': bboxY,
        'bbox_w': bboxW,
        'bbox_h': bboxH,
        'confidence': confidence,
        'cluster_id': clusterId,
        'person_name': personName,
      };
}

class PersonClusterRecord {
  final String clusterId;
  final String personName;
  final int photoCount;
  final String coverMediaId;
  final double coverBboxX;
  final double coverBboxY;
  final double coverBboxW;
  final double coverBboxH;
  final List<String> mediaIds;

  const PersonClusterRecord({
    required this.clusterId,
    required this.personName,
    required this.photoCount,
    required this.coverMediaId,
    required this.coverBboxX,
    required this.coverBboxY,
    required this.coverBboxW,
    required this.coverBboxH,
    required this.mediaIds,
  });

  String get displayName =>
      personName.trim().isNotEmpty ? personName.trim() : 'Unnamed';

  bool get isNamed => personName.trim().isNotEmpty;

  factory PersonClusterRecord.fromJson(Map<String, dynamic> json) {
    return PersonClusterRecord(
      clusterId: json['cluster_id'] as String,
      personName: json['person_name'] as String? ?? '',
      photoCount: (json['photo_count'] as num).toInt(),
      coverMediaId: json['cover_media_id'] as String,
      coverBboxX: (json['cover_bbox_x'] as num? ?? 0.2).toDouble(),
      coverBboxY: (json['cover_bbox_y'] as num? ?? 0.2).toDouble(),
      coverBboxW: (json['cover_bbox_w'] as num? ?? 0.4).toDouble(),
      coverBboxH: (json['cover_bbox_h'] as num? ?? 0.4).toDouble(),
      mediaIds: (json['media_ids'] as List<dynamic>).cast<String>(),
    );
  }
}

class _WorkerRequest {
  final int id;
  final String op;
  final Map<String, dynamic> args;

  const _WorkerRequest(this.id, this.op, this.args);
}

class _WorkerResponse {
  final int id;
  final Object? result;
  final String? error;

  const _WorkerResponse.ok(this.id, this.result) : error = null;
  const _WorkerResponse.err(this.id, this.error) : result = null;
}

void _lanceDbWorkerEntry(SendPort mainPort) {
  final commandPort = ReceivePort();
  mainPort.send(commandPort.sendPort);

  LanceDbBindings? bindings;

  LanceDbBindings requireBindings() => bindings ??= LanceDbBindings();

  commandPort.listen((dynamic message) {
    if (message is! _WorkerRequest) return;
    if (message.op == 'shutdown') {
      commandPort.close();
      return;
    }

    try {
      final b = requireBindings();
      final a = message.args;
      final Object? result = switch (message.op) {
        'open' => b.open(a['dbDir'] as String),
        'close' => () {
            b.close(a['handle'] as int);
            return null;
          }(),
        'getIndexSnapshot' => b.getIndexSnapshot(a['handle'] as int),
        'upsertPhotos' => b.upsertPhotos(
            handle: a['handle'] as int,
            metaJson: a['metaJson'] as String,
            flatVectors: a['flatVectors'] as Float32List,
            count: a['count'] as int,
            dim: a['dim'] as int,
          ),
        'vectorSearch' => b.vectorSearch(
            handle: a['handle'] as int,
            queryVector: a['queryVector'] as Float32List,
            limit: a['limit'] as int,
            filterSql: a['filterSql'] as String?,
          ),
        'findSimilarToMedia' => b.findSimilarToMedia(
            handle: a['handle'] as int,
            mediaId: a['mediaId'] as String,
            limit: a['limit'] as int,
          ),
        'upsertSmartFolders' => b.upsertSmartFolders(
            handle: a['handle'] as int,
            foldersJson: a['foldersJson'] as String,
            flatVectors: a['flatVectors'] as Float32List,
            count: a['count'] as int,
            dim: a['dim'] as int,
          ),
        'listSmartFolders' => b.listSmartFolders(a['handle'] as int),
        'deleteSmartFolder' => () {
            b.deleteSmartFolder(
              handle: a['handle'] as int,
              folderId: a['folderId'] as String,
              fallbackFolderId: a['fallbackFolderId'] as String?,
            );
            return null;
          }(),
        'reclassifyAllPhotos' => b.reclassifyAllPhotos(a['handle'] as int),
        'setPhotoFolder' => () {
            b.setPhotoFolder(
              handle: a['handle'] as int,
              mediaIdsJson: a['mediaIdsJson'] as String,
              folderId: a['folderId'] as String,
              isManual: a['isManual'] as bool,
            );
            return null;
          }(),
        'setFavorite' => () {
            b.setFavorite(
              handle: a['handle'] as int,
              mediaId: a['mediaId'] as String,
              isFavorite: a['isFavorite'] as bool,
            );
            return null;
          }(),
        'deletePhotos' => () {
            b.deletePhotos(
              handle: a['handle'] as int,
              mediaIdsJson: a['mediaIdsJson'] as String,
            );
            return null;
          }(),
        'compact' => b.compact(a['handle'] as int),
        'preprocessClipBatch' => () {
            final res = b.preprocessClipBatch(
              (a['images'] as List<dynamic>).cast<Uint8List>(),
            );
            return <String, dynamic>{
              'packedTensors': res.packedTensors,
              'validIndices': res.validIndices,
            };
          }(),
        'analyzeClipBatch' => () {
            final res = b.analyzeClipBatch(
              (a['images'] as List<dynamic>).cast<Uint8List>(),
            );
            return <String, dynamic>{
              'packedTensors': res.packedTensors,
              'validIndices': res.validIndices,
              'metrics': res.metricsByInputIndex,
            };
          }(),
        'upsertPhotoInsights' => b.upsertPhotoInsights(
            handle: a['handle'] as int,
            insightsJson: a['insightsJson'] as String,
          ),
        'getAllInsights' => b.getAllInsights(a['handle'] as int),
        'searchOcr' => b.searchOcr(
            handle: a['handle'] as int,
            query: a['query'] as String,
            limit: a['limit'] as int,
          ),
        'findDuplicates' => b.findDuplicates(
            handle: a['handle'] as int,
            similarityThreshold: a['threshold'] as double,
            maxGroups: a['maxGroups'] as int,
          ),
        'upsertFaces' => b.upsertFaces(
            handle: a['handle'] as int,
            facesJson: a['facesJson'] as String,
            flatVectors: a['flatVectors'] as Float32List,
            count: a['count'] as int,
            dim: a['dim'] as int,
          ),
        'clusterFaces' => b.clusterFaces(
            handle: a['handle'] as int,
            similarityThreshold: a['threshold'] as double,
          ),
        'listPeople' => b.listPeople(a['handle'] as int),
        'renamePerson' => () {
            b.renamePerson(
              handle: a['handle'] as int,
              clusterId: a['clusterId'] as String,
              newName: a['newName'] as String,
            );
            return null;
          }(),
        'mergePeople' => () {
            b.mergePeople(
              handle: a['handle'] as int,
              sourceClusterId: a['sourceClusterId'] as String,
              targetClusterId: a['targetClusterId'] as String,
            );
            return null;
          }(),
        _ => throw LanceDbException('Unknown worker op: ${message.op}'),
      };
      mainPort.send(_WorkerResponse.ok(message.id, result));
    } catch (e) {
      mainPort.send(_WorkerResponse.err(message.id, e.toString()));
    }
  });
}

class _LanceDbWorker {
  ReceivePort? _receivePort;
  StreamSubscription<dynamic>? _sub;
  SendPort? _sendPort;
  Isolate? _isolate;
  Future<void>? _startFuture;
  int _nextId = 1;
  final Map<int, Completer<Object?>> _pending = {};

  Future<void> _ensureStarted() {
    if (_sendPort != null) return Future.value();
    _startFuture ??= _start();
    return _startFuture!;
  }

  Future<void> _start() async {
    final port = ReceivePort();
    _receivePort = port;
    final ready = Completer<SendPort>();

    _sub = port.listen((dynamic msg) {
      if (msg is SendPort) {
        if (!ready.isCompleted) ready.complete(msg);
        return;
      }
      if (msg is _WorkerResponse) {
        final completer = _pending.remove(msg.id);
        if (completer == null) return;
        if (msg.error != null) {
          completer.completeError(LanceDbException(msg.error!));
        } else {
          completer.complete(msg.result);
        }
      }
    });

    _isolate = await Isolate.spawn(_lanceDbWorkerEntry, port.sendPort);
    _sendPort = await ready.future;
  }

  Future<T> invoke<T>(String op, [Map<String, dynamic> args = const {}]) async {
    await _ensureStarted();
    final port = _sendPort;
    if (port == null) {
      throw const LanceDbException('LanceDB worker isolate is closed.');
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    port.send(_WorkerRequest(id, op, args));
    final value = await completer.future;
    return value as T;
  }

  Future<void> dispose() async {
    final port = _sendPort;
    _sendPort = null;
    _startFuture = null;

    if (port != null) {
      try {
        port.send(const _WorkerRequest(0, 'shutdown', {}));
      } catch (_) {}
    }

    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(const LanceDbException('LanceDB worker disposed'));
      }
    }
    _pending.clear();

    await _sub?.cancel();
    _sub = null;
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;
  }
}

/// High-level async repository over embedded Rust LanceDB running on a persistent worker isolate.
class LanceDbRepository {
  static const int embeddingDim = 512;
  int? _handle;
  _LanceDbWorker? _worker;

  bool get isOpen => _handle != null;

  _LanceDbWorker get _requireWorker => _worker ??= _LanceDbWorker();

  int get _requireHandle {
    final h = _handle;
    if (h == null) {
      throw StateError('LanceDbRepository is not open.');
    }
    return h;
  }

  Future<void> open(String dbDir) async {
    if (_handle != null) return;
    _handle = await _requireWorker.invoke<int>('open', {'dbDir': dbDir});
  }

  Future<void> close() async {
    final h = _handle;
    final worker = _worker;
    _handle = null;
    _worker = null;
    if (worker == null) return;
    try {
      if (h != null) {
        await worker.invoke<void>('close', {'handle': h});
      }
    } finally {
      await worker.dispose();
    }
  }

  /// Runs multi-threaded native Rust CLIP preprocessing on the persistent worker isolate.
  Future<({Float32List packedTensors, List<int> validIndices})>
      preprocessClipBatch(List<Uint8List> images) async {
    if (images.isEmpty) {
      return (packedTensors: Float32List(0), validIndices: const <int>[]);
    }
    final raw = await _requireWorker.invoke<Map<String, dynamic>>(
      'preprocessClipBatch',
      {'images': images},
    );
    return (
      packedTensors: raw['packedTensors'] as Float32List,
      validIndices: (raw['validIndices'] as List<dynamic>).cast<int>(),
    );
  }

  Future<IndexSnapshot> getIndexSnapshot() async {
    final h = _requireHandle;
    final raw = await _requireWorker
        .invoke<Map<String, dynamic>>('getIndexSnapshot', {'handle': h});
    final list = raw['photos'] as List<dynamic>;
    final map = <String, IndexedPhotoRecord>{};
    for (final item in list) {
      final rec = IndexedPhotoRecord.fromJson(item as Map<String, dynamic>);
      map[rec.mediaId] = rec;
    }
    return IndexSnapshot(
      byMediaId: map,
      storageBytes: (raw['storage_bytes'] as num).toInt(),
    );
  }

  Future<int> upsertPhotos(List<PhotoUpsertEntry> entries) async {
    if (entries.isEmpty) return 0;
    final h = _requireHandle;
    final count = entries.length;
    final metaJson = jsonEncode(
      entries.map((e) => e.toMetaJson()).toList(growable: false),
    );
    final flat = Float32List(count * embeddingDim);
    for (var i = 0; i < count; i++) {
      flat.setRange(i * embeddingDim, (i + 1) * embeddingDim, entries[i].vector);
    }

    return _requireWorker.invoke<int>('upsertPhotos', {
      'handle': h,
      'metaJson': metaJson,
      'flatVectors': flat,
      'count': count,
      'dim': embeddingDim,
    });
  }

  Future<List<VectorSearchHit>> vectorSearch({
    required Float32List queryVector,
    int limit = 120,
    String? filterSql,
  }) async {
    final h = _requireHandle;
    final rows = await _requireWorker.invoke<List<dynamic>>('vectorSearch', {
      'handle': h,
      'queryVector': queryVector,
      'limit': limit,
      'filterSql': filterSql,
    });
    return rows
        .map((e) => VectorSearchHit.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<VectorSearchHit>> findSimilarToMedia({
    required String mediaId,
    int limit = 24,
  }) async {
    final h = _requireHandle;
    final rows =
        await _requireWorker.invoke<List<dynamic>>('findSimilarToMedia', {
      'handle': h,
      'mediaId': mediaId,
      'limit': limit,
    });
    return rows
        .map((e) => VectorSearchHit.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<int> upsertSmartFolders(List<SmartFolderRecord> folders) async {
    if (folders.isEmpty) return 0;
    final h = _requireHandle;
    final count = folders.length;
    final foldersJson = jsonEncode(
      folders.map((f) => f.toMetaJson()).toList(growable: false),
    );
    final flat = Float32List(count * embeddingDim);
    for (var i = 0; i < count; i++) {
      flat.setRange(i * embeddingDim, (i + 1) * embeddingDim, folders[i].vector);
    }

    return _requireWorker.invoke<int>('upsertSmartFolders', {
      'handle': h,
      'foldersJson': foldersJson,
      'flatVectors': flat,
      'count': count,
      'dim': embeddingDim,
    });
  }

  Future<List<SmartFolderRecord>> listSmartFolders() async {
    final h = _requireHandle;
    final rows = await _requireWorker
        .invoke<List<dynamic>>('listSmartFolders', {'handle': h});
    return rows
        .map((e) => SmartFolderRecord.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> deleteSmartFolder({
    required String folderId,
    String? fallbackFolderId,
  }) async {
    final h = _requireHandle;
    await _requireWorker.invoke<void>('deleteSmartFolder', {
      'handle': h,
      'folderId': folderId,
      'fallbackFolderId': fallbackFolderId,
    });
  }

  Future<ReclassifyResult> reclassifyAllPhotos() async {
    final h = _requireHandle;
    final res = await _requireWorker
        .invoke<Map<String, dynamic>>('reclassifyAllPhotos', {'handle': h});
    return ReclassifyResult(
      reclassified: (res['reclassified'] as num).toInt(),
      totalNonManual: (res['total_non_manual'] as num).toInt(),
    );
  }

  Future<void> setPhotoFolder({
    required List<String> mediaIds,
    required String folderId,
    bool isManual = true,
  }) async {
    if (mediaIds.isEmpty) return;
    final h = _requireHandle;
    final idsJson = jsonEncode(mediaIds);
    await _requireWorker.invoke<void>('setPhotoFolder', {
      'handle': h,
      'mediaIdsJson': idsJson,
      'folderId': folderId,
      'isManual': isManual,
    });
  }

  Future<void> setFavorite({
    required String mediaId,
    required bool isFavorite,
  }) async {
    final h = _requireHandle;
    await _requireWorker.invoke<void>('setFavorite', {
      'handle': h,
      'mediaId': mediaId,
      'isFavorite': isFavorite,
    });
  }

  Future<void> deletePhotos(List<String> mediaIds) async {
    if (mediaIds.isEmpty) return;
    final h = _requireHandle;
    final idsJson = jsonEncode(mediaIds);
    await _requireWorker.invoke<void>('deletePhotos', {
      'handle': h,
      'mediaIdsJson': idsJson,
    });
  }

  Future<int> compact() async {
    final h = _requireHandle;
    return _requireWorker.invoke<int>('compact', {'handle': h});
  }

  /// Single-pass native Rust CLIP preprocessing + visual quality/color metrics.
  Future<
      ({
        Float32List packedTensors,
        List<int> validIndices,
        List<ImageVisualMetrics?> metricsByInputIndex,
      })> analyzeClipBatch(List<Uint8List> images) async {
    if (images.isEmpty) {
      return (
        packedTensors: Float32List(0),
        validIndices: const <int>[],
        metricsByInputIndex: const <ImageVisualMetrics?>[],
      );
    }
    final raw = await _requireWorker.invoke<Map<String, dynamic>>(
      'analyzeClipBatch',
      {'images': images},
    );
    final rawMetrics = (raw['metrics'] as List<dynamic>)
        .map(
          (e) => e == null
              ? null
              : ImageVisualMetrics.fromJson(e as Map<String, dynamic>),
        )
        .toList(growable: false);
    return (
      packedTensors: raw['packedTensors'] as Float32List,
      validIndices: (raw['validIndices'] as List<dynamic>).cast<int>(),
      metricsByInputIndex: rawMetrics,
    );
  }

  Future<int> upsertPhotoInsights(List<PhotoInsightRecord> records) async {
    if (records.isEmpty) return 0;
    final h = _requireHandle;
    final jsonStr = jsonEncode(records.map((r) => r.toJson()).toList());
    return _requireWorker.invoke<int>('upsertPhotoInsights', {
      'handle': h,
      'insightsJson': jsonStr,
    });
  }

  Future<Map<String, PhotoInsightRecord>> getAllInsights() async {
    final h = _requireHandle;
    final rows =
        await _requireWorker.invoke<List<dynamic>>('getAllInsights', {'handle': h});
    final map = <String, PhotoInsightRecord>{};
    for (final item in rows) {
      final rec = PhotoInsightRecord.fromJson(item as Map<String, dynamic>);
      map[rec.mediaId] = rec;
    }
    return map;
  }

  Future<List<OcrSearchHit>> searchOcr(String query, {int limit = 60}) async {
    final h = _requireHandle;
    final rows = await _requireWorker.invoke<List<dynamic>>('searchOcr', {
      'handle': h,
      'query': query,
      'limit': limit,
    });
    return rows
        .map((e) => OcrSearchHit.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<DuplicateGroupRecord>> findDuplicates({
    double threshold = 0.94,
    int maxGroups = 60,
  }) async {
    final h = _requireHandle;
    final rows = await _requireWorker.invoke<List<dynamic>>('findDuplicates', {
      'handle': h,
      'threshold': threshold,
      'maxGroups': maxGroups,
    });
    return rows
        .map((e) => DuplicateGroupRecord.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  static const int faceEmbeddingDim = 128;

  Future<int> upsertFaces(List<FaceDetectionRecord> faces) async {
    if (faces.isEmpty) return 0;
    final h = _requireHandle;
    final count = faces.length;
    final facesJson = jsonEncode(faces.map((f) => f.toMetaJson()).toList());
    final flat = Float32List(count * faceEmbeddingDim);
    for (var i = 0; i < count; i++) {
      flat.setRange(
        i * faceEmbeddingDim,
        (i + 1) * faceEmbeddingDim,
        faces[i].vector,
      );
    }
    return _requireWorker.invoke<int>('upsertFaces', {
      'handle': h,
      'facesJson': facesJson,
      'flatVectors': flat,
      'count': count,
      'dim': faceEmbeddingDim,
    });
  }

  Future<({int clusters, int totalFaces})> clusterFaces({
    double threshold = 0.42,
  }) async {
    final h = _requireHandle;
    final res = await _requireWorker.invoke<Map<String, dynamic>>(
      'clusterFaces',
      {'handle': h, 'threshold': threshold},
    );
    return (
      clusters: (res['clusters'] as num).toInt(),
      totalFaces: (res['total_faces'] as num).toInt(),
    );
  }

  Future<List<PersonClusterRecord>> listPeople() async {
    final h = _requireHandle;
    final rows =
        await _requireWorker.invoke<List<dynamic>>('listPeople', {'handle': h});
    return rows
        .map((e) => PersonClusterRecord.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> renamePerson({
    required String clusterId,
    required String newName,
  }) async {
    final h = _requireHandle;
    await _requireWorker.invoke<void>('renamePerson', {
      'handle': h,
      'clusterId': clusterId,
      'newName': newName,
    });
  }

  Future<void> mergePeople({
    required String sourceClusterId,
    required String targetClusterId,
  }) async {
    final h = _requireHandle;
    await _requireWorker.invoke<void>('mergePeople', {
      'handle': h,
      'sourceClusterId': sourceClusterId,
      'targetClusterId': targetClusterId,
    });
  }
}
