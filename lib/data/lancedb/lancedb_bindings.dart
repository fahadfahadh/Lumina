import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

typedef _OpenNative = Pointer<Utf8> Function(Pointer<Utf8> dbDir);
typedef _CloseNative = Pointer<Utf8> Function(Int64 handle);
typedef _UpsertPhotosNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> metaJson,
  Pointer<Float> vectorsPtr,
  Int32 count,
  Int32 dim,
);
typedef _SnapshotNative = Pointer<Utf8> Function(Int64 handle);
typedef _VectorSearchNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Float> queryPtr,
  Int32 dim,
  Int32 limit,
  Pointer<Utf8> filterSql,
);
typedef _FindSimilarNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> mediaId,
  Int32 limit,
);
typedef _UpsertFoldersNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> foldersJson,
  Pointer<Float> vectorsPtr,
  Int32 count,
  Int32 dim,
);
typedef _ListFoldersNative = Pointer<Utf8> Function(Int64 handle);
typedef _DeleteFolderNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> folderId,
  Pointer<Utf8> fallbackFolderId,
);
typedef _ReclassifyNative = Pointer<Utf8> Function(Int64 handle);
typedef _SetPhotoFolderNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> mediaIdsJson,
  Pointer<Utf8> folderId,
  Int32 isManual,
);
typedef _SetFavoriteNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> mediaId,
  Int32 isFavorite,
);
typedef _DeletePhotosNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> mediaIdsJson,
);
typedef _CompactNative = Pointer<Utf8> Function(Int64 handle);
typedef _FreeStringNative = Void Function(Pointer<Utf8> ptr);
typedef _PreprocessClipBatchNative = Int32 Function(
  Pointer<Uint8> dataPtr,
  Pointer<Int32> offsetsPtr,
  Pointer<Int32> lengthsPtr,
  Int32 count,
  Pointer<Float> outTensorsPtr,
  Pointer<Uint8> outValidPtr,
);
typedef _AnalyzeClipBatchNative = Pointer<Utf8> Function(
  Pointer<Uint8> dataPtr,
  Pointer<Int32> offsetsPtr,
  Pointer<Int32> lengthsPtr,
  Int32 count,
  Pointer<Float> outTensorsPtr,
  Pointer<Uint8> outValidPtr,
);
typedef _UpsertInsightsNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> insightsJson,
);
typedef _GetAllInsightsNative = Pointer<Utf8> Function(Int64 handle);
typedef _SearchOcrNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> query,
  Int32 limit,
);
typedef _FindDuplicatesNative = Pointer<Utf8> Function(
  Int64 handle,
  Float similarityThreshold,
  Int32 maxGroups,
);
typedef _UpsertFacesNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> facesJson,
  Pointer<Float> vectorsPtr,
  Int32 count,
  Int32 dim,
);
typedef _ClusterFacesNative = Pointer<Utf8> Function(
  Int64 handle,
  Float similarityThreshold,
);
typedef _ListPeopleNative = Pointer<Utf8> Function(Int64 handle);
typedef _RenamePersonNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> clusterId,
  Pointer<Utf8> newName,
);
typedef _MergePeopleNative = Pointer<Utf8> Function(
  Int64 handle,
  Pointer<Utf8> sourceClusterId,
  Pointer<Utf8> targetClusterId,
);

typedef _OpenDart = Pointer<Utf8> Function(Pointer<Utf8> dbDir);
typedef _CloseDart = Pointer<Utf8> Function(int handle);
typedef _UpsertPhotosDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> metaJson,
  Pointer<Float> vectorsPtr,
  int count,
  int dim,
);
typedef _SnapshotDart = Pointer<Utf8> Function(int handle);
typedef _VectorSearchDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Float> queryPtr,
  int dim,
  int limit,
  Pointer<Utf8> filterSql,
);
typedef _FindSimilarDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> mediaId,
  int limit,
);
typedef _UpsertFoldersDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> foldersJson,
  Pointer<Float> vectorsPtr,
  int count,
  int dim,
);
typedef _ListFoldersDart = Pointer<Utf8> Function(int handle);
typedef _DeleteFolderDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> folderId,
  Pointer<Utf8> fallbackFolderId,
);
typedef _ReclassifyDart = Pointer<Utf8> Function(int handle);
typedef _SetPhotoFolderDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> mediaIdsJson,
  Pointer<Utf8> folderId,
  int isManual,
);
typedef _SetFavoriteDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> mediaId,
  int isFavorite,
);
typedef _DeletePhotosDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> mediaIdsJson,
);
typedef _CompactDart = Pointer<Utf8> Function(int handle);
typedef _FreeStringDart = void Function(Pointer<Utf8> ptr);
typedef _PreprocessClipBatchDart = int Function(
  Pointer<Uint8> dataPtr,
  Pointer<Int32> offsetsPtr,
  Pointer<Int32> lengthsPtr,
  int count,
  Pointer<Float> outTensorsPtr,
  Pointer<Uint8> outValidPtr,
);
typedef _AnalyzeClipBatchDart = Pointer<Utf8> Function(
  Pointer<Uint8> dataPtr,
  Pointer<Int32> offsetsPtr,
  Pointer<Int32> lengthsPtr,
  int count,
  Pointer<Float> outTensorsPtr,
  Pointer<Uint8> outValidPtr,
);
typedef _UpsertInsightsDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> insightsJson,
);
typedef _GetAllInsightsDart = Pointer<Utf8> Function(int handle);
typedef _SearchOcrDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> query,
  int limit,
);
typedef _FindDuplicatesDart = Pointer<Utf8> Function(
  int handle,
  double similarityThreshold,
  int maxGroups,
);
typedef _UpsertFacesDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> facesJson,
  Pointer<Float> vectorsPtr,
  int count,
  int dim,
);
typedef _ClusterFacesDart = Pointer<Utf8> Function(
  int handle,
  double similarityThreshold,
);
typedef _ListPeopleDart = Pointer<Utf8> Function(int handle);
typedef _RenamePersonDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> clusterId,
  Pointer<Utf8> newName,
);
typedef _MergePeopleDart = Pointer<Utf8> Function(
  int handle,
  Pointer<Utf8> sourceClusterId,
  Pointer<Utf8> targetClusterId,
);

class LanceDbException implements Exception {
  final String message;
  const LanceDbException(this.message);

  @override
  String toString() => 'LanceDbException: $message';
}

/// Low-level C-ABI wrapper around `liblancedb_ffi.so` / `lancedb_ffi.dll`.
/// Safe to construct on any Dart isolate; Rust holds a process-global handle table.
class LanceDbBindings {
  static DynamicLibrary _openLibrary() {
    if (Platform.isAndroid) {
      return DynamicLibrary.open('liblancedb_ffi.so');
    }
    if (Platform.isWindows) {
      final candidates = [
        'rust/lancedb_ffi/lancedb_ffi.dll',
        '${Directory.current.path}/rust/lancedb_ffi/lancedb_ffi.dll',
        'lancedb_ffi.dll',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) {
          return DynamicLibrary.open(path);
        }
      }
      return DynamicLibrary.open('lancedb_ffi.dll');
    }
    return DynamicLibrary.process();
  }

  final DynamicLibrary _lib;
  late final _OpenDart _open;
  late final _CloseDart _close;
  late final _UpsertPhotosDart _upsertPhotos;
  late final _SnapshotDart _getIndexSnapshot;
  late final _VectorSearchDart _vectorSearch;
  late final _FindSimilarDart _findSimilarToMedia;
  late final _UpsertFoldersDart _upsertSmartFolders;
  late final _ListFoldersDart _listSmartFolders;
  late final _DeleteFolderDart _deleteSmartFolder;
  late final _ReclassifyDart _reclassifyAllPhotos;
  late final _SetPhotoFolderDart _setPhotoFolder;
  late final _SetFavoriteDart _setFavorite;
  late final _DeletePhotosDart _deletePhotos;
  late final _CompactDart _compact;
  late final _FreeStringDart _freeString;
  _PreprocessClipBatchDart? _preprocessClipBatch;
  _AnalyzeClipBatchDart? _analyzeClipBatch;
  _UpsertInsightsDart? _upsertPhotoInsights;
  _GetAllInsightsDart? _getAllInsights;
  _SearchOcrDart? _searchOcr;
  _FindDuplicatesDart? _findDuplicates;
  _UpsertFacesDart? _upsertFaces;
  _ClusterFacesDart? _clusterFaces;
  _ListPeopleDart? _listPeople;
  _RenamePersonDart? _renamePerson;
  _MergePeopleDart? _mergePeople;

  bool get supportsClipPreprocess => _preprocessClipBatch != null;
  bool get supportsAnalyzeClipBatch => _analyzeClipBatch != null;
  bool get supportsPhase2Ai =>
      _upsertPhotoInsights != null &&
      _getAllInsights != null &&
      _searchOcr != null &&
      _findDuplicates != null &&
      _upsertFaces != null &&
      _clusterFaces != null &&
      _listPeople != null;

  static const int clipImageSize = 224;
  static const int clipTensorLen = 3 * clipImageSize * clipImageSize;

  LanceDbBindings() : _lib = _openLibrary() {
    _open = _lib.lookupFunction<_OpenNative, _OpenDart>('lancedb_open');
    _close = _lib.lookupFunction<_CloseNative, _CloseDart>('lancedb_close');
    _upsertPhotos = _lib.lookupFunction<_UpsertPhotosNative, _UpsertPhotosDart>(
      'lancedb_upsert_photos',
    );
    _getIndexSnapshot = _lib.lookupFunction<_SnapshotNative, _SnapshotDart>(
      'lancedb_get_index_snapshot',
    );
    _vectorSearch = _lib.lookupFunction<_VectorSearchNative, _VectorSearchDart>(
      'lancedb_vector_search',
    );
    _findSimilarToMedia = _lib.lookupFunction<_FindSimilarNative, _FindSimilarDart>(
      'lancedb_find_similar_to_media',
    );
    _upsertSmartFolders =
        _lib.lookupFunction<_UpsertFoldersNative, _UpsertFoldersDart>(
      'lancedb_upsert_smart_folders',
    );
    _listSmartFolders = _lib.lookupFunction<_ListFoldersNative, _ListFoldersDart>(
      'lancedb_list_smart_folders',
    );
    _deleteSmartFolder =
        _lib.lookupFunction<_DeleteFolderNative, _DeleteFolderDart>(
      'lancedb_delete_smart_folder',
    );
    _reclassifyAllPhotos =
        _lib.lookupFunction<_ReclassifyNative, _ReclassifyDart>(
      'lancedb_reclassify_all_photos',
    );
    _setPhotoFolder =
        _lib.lookupFunction<_SetPhotoFolderNative, _SetPhotoFolderDart>(
      'lancedb_set_photo_folder',
    );
    _setFavorite = _lib.lookupFunction<_SetFavoriteNative, _SetFavoriteDart>(
      'lancedb_set_favorite',
    );
    _deletePhotos = _lib.lookupFunction<_DeletePhotosNative, _DeletePhotosDart>(
      'lancedb_delete_photos',
    );
    _compact = _lib.lookupFunction<_CompactNative, _CompactDart>(
      'lancedb_compact',
    );
    _freeString = _lib.lookupFunction<_FreeStringNative, _FreeStringDart>(
      'lancedb_free_string',
    );
    try {
      _preprocessClipBatch = _lib
          .lookupFunction<_PreprocessClipBatchNative, _PreprocessClipBatchDart>(
        'lancedb_preprocess_clip_batch',
      );
    } catch (_) {
      _preprocessClipBatch = null;
    }
    try {
      _analyzeClipBatch = _lib
          .lookupFunction<_AnalyzeClipBatchNative, _AnalyzeClipBatchDart>(
        'lancedb_analyze_clip_batch',
      );
      _upsertPhotoInsights =
          _lib.lookupFunction<_UpsertInsightsNative, _UpsertInsightsDart>(
        'lancedb_upsert_photo_insights',
      );
      _getAllInsights =
          _lib.lookupFunction<_GetAllInsightsNative, _GetAllInsightsDart>(
        'lancedb_get_all_insights',
      );
      _searchOcr = _lib.lookupFunction<_SearchOcrNative, _SearchOcrDart>(
        'lancedb_search_ocr',
      );
      _findDuplicates =
          _lib.lookupFunction<_FindDuplicatesNative, _FindDuplicatesDart>(
        'lancedb_find_duplicates',
      );
      _upsertFaces = _lib.lookupFunction<_UpsertFacesNative, _UpsertFacesDart>(
        'lancedb_upsert_faces',
      );
      _clusterFaces =
          _lib.lookupFunction<_ClusterFacesNative, _ClusterFacesDart>(
        'lancedb_cluster_faces',
      );
      _listPeople = _lib.lookupFunction<_ListPeopleNative, _ListPeopleDart>(
        'lancedb_list_people',
      );
      _renamePerson =
          _lib.lookupFunction<_RenamePersonNative, _RenamePersonDart>(
        'lancedb_rename_person',
      );
      _mergePeople = _lib.lookupFunction<_MergePeopleNative, _MergePeopleDart>(
        'lancedb_merge_people',
      );
    } catch (_) {
      // Optional graceful degradation if running against an older native lib
    }
  }

  dynamic _consumeResult(Pointer<Utf8> ptr) {
    if (ptr == nullptr) {
      throw const LanceDbException('Native call returned null pointer');
    }
    try {
      final raw = ptr.toDartString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['ok'] != true) {
        throw LanceDbException(
          decoded['error']?.toString() ?? 'Unknown LanceDB error',
        );
      }
      return decoded['data'];
    } finally {
      _freeString(ptr);
    }
  }

  int open(String dbDir) {
    final cDir = dbDir.toNativeUtf8();
    try {
      final data = _consumeResult(_open(cDir)) as Map<String, dynamic>;
      return (data['handle'] as num).toInt();
    } finally {
      calloc.free(cDir);
    }
  }

  void close(int handle) {
    _consumeResult(_close(handle));
  }

  int upsertPhotos({
    required int handle,
    required String metaJson,
    required Float32List flatVectors,
    required int count,
    required int dim,
  }) {
    final cMeta = metaJson.toNativeUtf8();
    final vecPtr = calloc<Float>(flatVectors.length);
    try {
      vecPtr.asTypedList(flatVectors.length).setAll(0, flatVectors);
      final data = _consumeResult(
        _upsertPhotos(handle, cMeta, vecPtr, count, dim),
      ) as Map<String, dynamic>;
      return (data['upserted'] as num).toInt();
    } finally {
      calloc.free(cMeta);
      calloc.free(vecPtr);
    }
  }

  Map<String, dynamic> getIndexSnapshot(int handle) {
    return _consumeResult(_getIndexSnapshot(handle)) as Map<String, dynamic>;
  }

  List<dynamic> vectorSearch({
    required int handle,
    required Float32List queryVector,
    required int limit,
    String? filterSql,
  }) {
    final qPtr = calloc<Float>(queryVector.length);
    final cFilter =
        (filterSql != null && filterSql.isNotEmpty) ? filterSql.toNativeUtf8() : nullptr;
    try {
      qPtr.asTypedList(queryVector.length).setAll(0, queryVector);
      final data = _consumeResult(
        _vectorSearch(handle, qPtr, queryVector.length, limit, cFilter),
      );
      return data as List<dynamic>;
    } finally {
      calloc.free(qPtr);
      if (cFilter != nullptr) calloc.free(cFilter);
    }
  }

  List<dynamic> findSimilarToMedia({
    required int handle,
    required String mediaId,
    required int limit,
  }) {
    final cId = mediaId.toNativeUtf8();
    try {
      final data = _consumeResult(_findSimilarToMedia(handle, cId, limit));
      return data as List<dynamic>;
    } finally {
      calloc.free(cId);
    }
  }

  int upsertSmartFolders({
    required int handle,
    required String foldersJson,
    required Float32List flatVectors,
    required int count,
    required int dim,
  }) {
    final cFolders = foldersJson.toNativeUtf8();
    final vecPtr = calloc<Float>(flatVectors.length);
    try {
      vecPtr.asTypedList(flatVectors.length).setAll(0, flatVectors);
      final data = _consumeResult(
        _upsertSmartFolders(handle, cFolders, vecPtr, count, dim),
      ) as Map<String, dynamic>;
      return (data['upserted'] as num).toInt();
    } finally {
      calloc.free(cFolders);
      calloc.free(vecPtr);
    }
  }

  List<dynamic> listSmartFolders(int handle) {
    return _consumeResult(_listSmartFolders(handle)) as List<dynamic>;
  }

  void deleteSmartFolder({
    required int handle,
    required String folderId,
    String? fallbackFolderId,
  }) {
    final cId = folderId.toNativeUtf8();
    final cFb =
        (fallbackFolderId != null && fallbackFolderId.isNotEmpty)
            ? fallbackFolderId.toNativeUtf8()
            : nullptr;
    try {
      _consumeResult(_deleteSmartFolder(handle, cId, cFb));
    } finally {
      calloc.free(cId);
      if (cFb != nullptr) calloc.free(cFb);
    }
  }

  Map<String, dynamic> reclassifyAllPhotos(int handle) {
    return _consumeResult(_reclassifyAllPhotos(handle)) as Map<String, dynamic>;
  }

  void setPhotoFolder({
    required int handle,
    required String mediaIdsJson,
    required String folderId,
    required bool isManual,
  }) {
    final cIds = mediaIdsJson.toNativeUtf8();
    final cFolder = folderId.toNativeUtf8();
    try {
      _consumeResult(
        _setPhotoFolder(handle, cIds, cFolder, isManual ? 1 : 0),
      );
    } finally {
      calloc.free(cIds);
      calloc.free(cFolder);
    }
  }

  void setFavorite({
    required int handle,
    required String mediaId,
    required bool isFavorite,
  }) {
    final cId = mediaId.toNativeUtf8();
    try {
      _consumeResult(_setFavorite(handle, cId, isFavorite ? 1 : 0));
    } finally {
      calloc.free(cId);
    }
  }

  void deletePhotos({
    required int handle,
    required String mediaIdsJson,
  }) {
    final cIds = mediaIdsJson.toNativeUtf8();
    try {
      _consumeResult(_deletePhotos(handle, cIds));
    } finally {
      calloc.free(cIds);
    }
  }

  int compact(int handle) {
    final data = _consumeResult(_compact(handle)) as Map<String, dynamic>;
    return (data['storage_bytes'] as num).toInt();
  }

  /// Native multi-threaded CLIP ViT-B/32 NCHW preprocessing using Rust `image` + `rayon`.
  /// Returns contiguous packed tensors `[validCount, 3, 224, 224]` and original `validIndices`.
  ({Float32List packedTensors, List<int> validIndices}) preprocessClipBatch(
    List<Uint8List> images,
  ) {
    final fn = _preprocessClipBatch;
    if (fn == null) {
      throw const LanceDbException(
        'Native library does not export lancedb_preprocess_clip_batch',
      );
    }
    final count = images.length;
    if (count == 0) {
      return (packedTensors: Float32List(0), validIndices: const <int>[]);
    }

    var totalBytes = 0;
    for (final img in images) {
      totalBytes += img.length;
    }
    final safeBytes = totalBytes > 0 ? totalBytes : 1;

    final dataPtr = calloc<Uint8>(safeBytes);
    final offsetsPtr = calloc<Int32>(count);
    final lengthsPtr = calloc<Int32>(count);
    final outTensorsPtr = calloc<Float>(count * clipTensorLen);
    final outValidPtr = calloc<Uint8>(count);

    try {
      final dataView = dataPtr.asTypedList(safeBytes);
      final offsetsView = offsetsPtr.asTypedList(count);
      final lengthsView = lengthsPtr.asTypedList(count);

      var cursor = 0;
      for (var i = 0; i < count; i++) {
        final slice = images[i];
        offsetsView[i] = cursor;
        lengthsView[i] = slice.length;
        if (slice.isNotEmpty) {
          dataView.setRange(cursor, cursor + slice.length, slice);
          cursor += slice.length;
        }
      }

      final validCount = fn(
        dataPtr,
        offsetsPtr,
        lengthsPtr,
        count,
        outTensorsPtr,
        outValidPtr,
      );
      if (validCount < 0) {
        throw const LanceDbException('Native CLIP batch preprocessing failed');
      }
      if (validCount == 0) {
        return (packedTensors: Float32List(0), validIndices: const <int>[]);
      }

      final validView = outValidPtr.asTypedList(count);
      final outView = outTensorsPtr.asTypedList(count * clipTensorLen);
      final packed = Float32List(validCount * clipTensorLen);
      final validIndices = <int>[];

      var dstOffset = 0;
      for (var i = 0; i < count; i++) {
        if (validView[i] == 1) {
          final srcStart = i * clipTensorLen;
          packed.setRange(
            dstOffset,
            dstOffset + clipTensorLen,
            outView,
            srcStart,
          );
          validIndices.add(i);
          dstOffset += clipTensorLen;
        }
      }

      return (packedTensors: packed, validIndices: validIndices);
    } finally {
      calloc.free(dataPtr);
      calloc.free(offsetsPtr);
      calloc.free(lengthsPtr);
      calloc.free(outTensorsPtr);
      calloc.free(outValidPtr);
    }
  }

  /// Single-pass multi-threaded CLIP preprocessing + visual quality/color metrics.
  ({
    Float32List packedTensors,
    List<int> validIndices,
    List<Map<String, dynamic>?> metricsByInputIndex,
  }) analyzeClipBatch(List<Uint8List> images) {
    final fn = _analyzeClipBatch;
    if (fn == null) {
      final fallback = preprocessClipBatch(images);
      return (
        packedTensors: fallback.packedTensors,
        validIndices: fallback.validIndices,
        metricsByInputIndex: List<Map<String, dynamic>?>.filled(images.length, null),
      );
    }
    final count = images.length;
    if (count == 0) {
      return (
        packedTensors: Float32List(0),
        validIndices: const <int>[],
        metricsByInputIndex: const <Map<String, dynamic>?>[],
      );
    }

    var totalBytes = 0;
    for (final img in images) {
      totalBytes += img.length;
    }
    final safeBytes = totalBytes > 0 ? totalBytes : 1;

    final dataPtr = calloc<Uint8>(safeBytes);
    final offsetsPtr = calloc<Int32>(count);
    final lengthsPtr = calloc<Int32>(count);
    final outTensorsPtr = calloc<Float>(count * clipTensorLen);
    final outValidPtr = calloc<Uint8>(count);

    try {
      final dataView = dataPtr.asTypedList(safeBytes);
      final offsetsView = offsetsPtr.asTypedList(count);
      final lengthsView = lengthsPtr.asTypedList(count);

      var cursor = 0;
      for (var i = 0; i < count; i++) {
        final slice = images[i];
        offsetsView[i] = cursor;
        lengthsView[i] = slice.length;
        if (slice.isNotEmpty) {
          dataView.setRange(cursor, cursor + slice.length, slice);
          cursor += slice.length;
        }
      }

      final payload = _consumeResult(
        fn(dataPtr, offsetsPtr, lengthsPtr, count, outTensorsPtr, outValidPtr),
      ) as Map<String, dynamic>;
      final validCount = (payload['valid_count'] as num).toInt();
      final rawMetrics = (payload['metrics'] as List<dynamic>)
          .map((e) => e == null ? null : (e as Map<String, dynamic>))
          .toList(growable: false);

      if (validCount <= 0) {
        return (
          packedTensors: Float32List(0),
          validIndices: const <int>[],
          metricsByInputIndex: rawMetrics,
        );
      }

      final validView = outValidPtr.asTypedList(count);
      final outView = outTensorsPtr.asTypedList(count * clipTensorLen);
      final packed = Float32List(validCount * clipTensorLen);
      final validIndices = <int>[];

      var dstOffset = 0;
      for (var i = 0; i < count; i++) {
        if (validView[i] == 1) {
          packed.setRange(
            dstOffset,
            dstOffset + clipTensorLen,
            outView,
            i * clipTensorLen,
          );
          validIndices.add(i);
          dstOffset += clipTensorLen;
        }
      }

      return (
        packedTensors: packed,
        validIndices: validIndices,
        metricsByInputIndex: rawMetrics,
      );
    } finally {
      calloc.free(dataPtr);
      calloc.free(offsetsPtr);
      calloc.free(lengthsPtr);
      calloc.free(outTensorsPtr);
      calloc.free(outValidPtr);
    }
  }

  int upsertPhotoInsights({
    required int handle,
    required String insightsJson,
  }) {
    final fn = _upsertPhotoInsights;
    if (fn == null) return 0;
    final cJson = insightsJson.toNativeUtf8();
    try {
      final data = _consumeResult(fn(handle, cJson)) as Map<String, dynamic>;
      return (data['upserted'] as num).toInt();
    } finally {
      calloc.free(cJson);
    }
  }

  List<dynamic> getAllInsights(int handle) {
    final fn = _getAllInsights;
    if (fn == null) return const [];
    return _consumeResult(fn(handle)) as List<dynamic>;
  }

  List<dynamic> searchOcr({
    required int handle,
    required String query,
    required int limit,
  }) {
    final fn = _searchOcr;
    if (fn == null) return const [];
    final cQ = query.toNativeUtf8();
    try {
      return _consumeResult(fn(handle, cQ, limit)) as List<dynamic>;
    } finally {
      calloc.free(cQ);
    }
  }

  List<dynamic> findDuplicates({
    required int handle,
    required double similarityThreshold,
    required int maxGroups,
  }) {
    final fn = _findDuplicates;
    if (fn == null) return const [];
    return _consumeResult(fn(handle, similarityThreshold, maxGroups))
        as List<dynamic>;
  }

  int upsertFaces({
    required int handle,
    required String facesJson,
    required Float32List flatVectors,
    required int count,
    required int dim,
  }) {
    final fn = _upsertFaces;
    if (fn == null) return 0;
    final cJson = facesJson.toNativeUtf8();
    final vecPtr = calloc<Float>(flatVectors.length);
    try {
      vecPtr.asTypedList(flatVectors.length).setAll(0, flatVectors);
      final data = _consumeResult(fn(handle, cJson, vecPtr, count, dim))
          as Map<String, dynamic>;
      return (data['upserted'] as num).toInt();
    } finally {
      calloc.free(cJson);
      calloc.free(vecPtr);
    }
  }

  Map<String, dynamic> clusterFaces({
    required int handle,
    required double similarityThreshold,
  }) {
    final fn = _clusterFaces;
    if (fn == null) return const {'clusters': 0, 'total_faces': 0};
    return _consumeResult(fn(handle, similarityThreshold))
        as Map<String, dynamic>;
  }

  List<dynamic> listPeople(int handle) {
    final fn = _listPeople;
    if (fn == null) return const [];
    return _consumeResult(fn(handle)) as List<dynamic>;
  }

  void renamePerson({
    required int handle,
    required String clusterId,
    required String newName,
  }) {
    final fn = _renamePerson;
    if (fn == null) return;
    final cId = clusterId.toNativeUtf8();
    final cName = newName.toNativeUtf8();
    try {
      _consumeResult(fn(handle, cId, cName));
    } finally {
      calloc.free(cId);
      calloc.free(cName);
    }
  }

  void mergePeople({
    required int handle,
    required String sourceClusterId,
    required String targetClusterId,
  }) {
    final fn = _mergePeople;
    if (fn == null) return;
    final cSrc = sourceClusterId.toNativeUtf8();
    final cDst = targetClusterId.toNativeUtf8();
    try {
      _consumeResult(fn(handle, cSrc, cDst));
    } finally {
      calloc.free(cSrc);
      calloc.free(cDst);
    }
  }
}
