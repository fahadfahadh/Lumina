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
}
