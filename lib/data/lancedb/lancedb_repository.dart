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

/// High-level async repository over embedded Rust LanceDB running heavy FFI off the UI isolate.
class LanceDbRepository {
  static const int embeddingDim = 512;
  int? _handle;

  bool get isOpen => _handle != null;

  int get _requireHandle {
    final h = _handle;
    if (h == null) {
      throw StateError('LanceDbRepository is not open.');
    }
    return h;
  }

  Future<void> open(String dbDir) async {
    if (_handle != null) return;
    _handle = await Isolate.run(() => LanceDbBindings().open(dbDir));
  }

  Future<void> close() async {
    final h = _handle;
    if (h == null) return;
    _handle = null;
    await Isolate.run(() => LanceDbBindings().close(h));
  }

  Future<IndexSnapshot> getIndexSnapshot() async {
    final h = _requireHandle;
    final raw = await Isolate.run(() => LanceDbBindings().getIndexSnapshot(h));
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

    return Isolate.run(
      () => LanceDbBindings().upsertPhotos(
        handle: h,
        metaJson: metaJson,
        flatVectors: flat,
        count: count,
        dim: embeddingDim,
      ),
    );
  }

  Future<List<VectorSearchHit>> vectorSearch({
    required Float32List queryVector,
    int limit = 120,
    String? filterSql,
  }) async {
    final h = _requireHandle;
    final rows = await Isolate.run(
      () => LanceDbBindings().vectorSearch(
        handle: h,
        queryVector: queryVector,
        limit: limit,
        filterSql: filterSql,
      ),
    );
    return rows
        .map((e) => VectorSearchHit.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<VectorSearchHit>> findSimilarToMedia({
    required String mediaId,
    int limit = 24,
  }) async {
    final h = _requireHandle;
    final rows = await Isolate.run(
      () => LanceDbBindings().findSimilarToMedia(
        handle: h,
        mediaId: mediaId,
        limit: limit,
      ),
    );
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

    return Isolate.run(
      () => LanceDbBindings().upsertSmartFolders(
        handle: h,
        foldersJson: foldersJson,
        flatVectors: flat,
        count: count,
        dim: embeddingDim,
      ),
    );
  }

  Future<List<SmartFolderRecord>> listSmartFolders() async {
    final h = _requireHandle;
    final rows = await Isolate.run(() => LanceDbBindings().listSmartFolders(h));
    return rows
        .map((e) => SmartFolderRecord.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> deleteSmartFolder({
    required String folderId,
    String? fallbackFolderId,
  }) async {
    final h = _requireHandle;
    await Isolate.run(
      () => LanceDbBindings().deleteSmartFolder(
        handle: h,
        folderId: folderId,
        fallbackFolderId: fallbackFolderId,
      ),
    );
  }

  Future<ReclassifyResult> reclassifyAllPhotos() async {
    final h = _requireHandle;
    final res = await Isolate.run(
      () => LanceDbBindings().reclassifyAllPhotos(h),
    );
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
    await Isolate.run(
      () => LanceDbBindings().setPhotoFolder(
        handle: h,
        mediaIdsJson: idsJson,
        folderId: folderId,
        isManual: isManual,
      ),
    );
  }

  Future<void> setFavorite({
    required String mediaId,
    required bool isFavorite,
  }) async {
    final h = _requireHandle;
    await Isolate.run(
      () => LanceDbBindings().setFavorite(
        handle: h,
        mediaId: mediaId,
        isFavorite: isFavorite,
      ),
    );
  }

  Future<void> deletePhotos(List<String> mediaIds) async {
    if (mediaIds.isEmpty) return;
    final h = _requireHandle;
    final idsJson = jsonEncode(mediaIds);
    await Isolate.run(
      () => LanceDbBindings().deletePhotos(
        handle: h,
        mediaIdsJson: idsJson,
      ),
    );
  }

  Future<int> compact() async {
    final h = _requireHandle;
    return Isolate.run(() => LanceDbBindings().compact(h));
  }
}
