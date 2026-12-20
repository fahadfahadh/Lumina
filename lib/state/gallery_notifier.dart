import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import '../core/performance/ui_interaction_gate.dart';
import '../data/lancedb/lancedb_repository.dart';
import '../data/media/media_gallery_service.dart';
import 'app_providers.dart';
import 'indexing_controller.dart';
import 'insights_notifier.dart';
import 'people_notifier.dart';
import 'smart_folders_notifier.dart';

enum GallerySortMode {
  newest('Newest First'),
  oldest('Oldest First'),
  name('Name A–Z'),
  resolution('Highest Res');

  final String label;
  const GallerySortMode(this.label);
}

class TimelineDateGroup {
  final String label;
  final List<AssetEntity> items;
  final int startFlatIndex;

  const TimelineDateGroup({
    required this.label,
    required this.items,
    required this.startFlatIndex,
  });
}

class GalleryState {
  final GalleryPermissionAccess permission;
  final bool hasPromptedPermission;
  final bool isLoading;
  final bool isScanningLibrary;
  final int scannedCount;
  final int totalLibraryCount;
  final List<DeviceAlbum> albums;
  final String? selectedAlbumId;
  final bool favoritesOnly;
  final GallerySortMode sortMode;
  final List<AssetEntity> allAssets;
  final List<AssetEntity> sortedVisibleAssets;
  final List<TimelineDateGroup> dateGroups;
  final Map<String, AssetEntity> assetById;
  final Map<String, IndexedPhotoRecord> indexedById;
  final Map<String, List<AssetEntity>> assetsBySmartFolder;
  final int lancedbStorageBytes;
  final String? error;

  const GalleryState({
    this.permission = GalleryPermissionAccess.unknown,
    this.hasPromptedPermission = false,
    this.isLoading = true,
    this.isScanningLibrary = false,
    this.scannedCount = 0,
    this.totalLibraryCount = 0,
    this.albums = const [],
    this.selectedAlbumId,
    this.favoritesOnly = false,
    this.sortMode = GallerySortMode.newest,
    this.allAssets = const [],
    this.sortedVisibleAssets = const [],
    this.dateGroups = const [],
    this.assetById = const {},
    this.indexedById = const {},
    this.assetsBySmartFolder = const {},
    this.lancedbStorageBytes = 0,
    this.error,
  });

  bool get hasAccess =>
      permission == GalleryPermissionAccess.authorized ||
      permission == GalleryPermissionAccess.limited;

  int get indexedCount => indexedById.length;

  int countForSmartFolder(String folderId) =>
      assetsBySmartFolder[folderId]?.length ?? 0;

  List<AssetEntity> assetsForSmartFolder(String folderId) =>
      assetsBySmartFolder[folderId] ?? const [];

  GalleryState copyWith({
    GalleryPermissionAccess? permission,
    bool? hasPromptedPermission,
    bool? isLoading,
    bool? isScanningLibrary,
    int? scannedCount,
    int? totalLibraryCount,
    List<DeviceAlbum>? albums,
    String? selectedAlbumId,
    bool clearSelectedAlbum = false,
    bool? favoritesOnly,
    GallerySortMode? sortMode,
    List<AssetEntity>? allAssets,
    List<AssetEntity>? sortedVisibleAssets,
    List<TimelineDateGroup>? dateGroups,
    Map<String, AssetEntity>? assetById,
    Map<String, IndexedPhotoRecord>? indexedById,
    Map<String, List<AssetEntity>>? assetsBySmartFolder,
    int? lancedbStorageBytes,
    String? error,
  }) {
    return GalleryState(
      permission: permission ?? this.permission,
      hasPromptedPermission:
          hasPromptedPermission ?? this.hasPromptedPermission,
      isLoading: isLoading ?? this.isLoading,
      isScanningLibrary: isScanningLibrary ?? this.isScanningLibrary,
      scannedCount: scannedCount ?? this.scannedCount,
      totalLibraryCount: totalLibraryCount ?? this.totalLibraryCount,
      albums: albums ?? this.albums,
      selectedAlbumId:
          clearSelectedAlbum ? null : (selectedAlbumId ?? this.selectedAlbumId),
      favoritesOnly: favoritesOnly ?? this.favoritesOnly,
      sortMode: sortMode ?? this.sortMode,
      allAssets: allAssets ?? this.allAssets,
      sortedVisibleAssets: sortedVisibleAssets ?? this.sortedVisibleAssets,
      dateGroups: dateGroups ?? this.dateGroups,
      assetById: assetById ?? this.assetById,
      indexedById: indexedById ?? this.indexedById,
      assetsBySmartFolder: assetsBySmartFolder ?? this.assetsBySmartFolder,
      lancedbStorageBytes: lancedbStorageBytes ?? this.lancedbStorageBytes,
      error: error,
    );
  }
}

class GalleryNotifier extends Notifier<GalleryState> {
  static const _promptedPrefKey = 'lumina_has_prompted_permission';
  static const int _initialBatchSize = 120;
  static const int _rangeChunkSize = 500;
  static const int _uiEmitInterval = 1000;

  static const List<String> _monthNames = [
    '',
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static final Map<int, String> _monthLabelCache = {};

  bool _listenerAttached = false;
  int _loadGeneration = 0;
  int _albumSwitchGen = 0;
  List<AssetEntity> _masterAssets = const [];

  @override
  GalleryState build() {
    var prompted = false;
    try {
      prompted =
          ref.read(sharedPreferencesProvider).getBool(_promptedPrefKey) ?? false;
    } catch (_) {}
    Future.microtask(bootstrap);
    return GalleryState(hasPromptedPermission: prompted);
  }

  Future<void> bootstrap() async {
    state = state.copyWith(isLoading: state.allAssets.isEmpty, error: null);
    try {
      final media = ref.read(mediaGalleryServiceProvider);
      final perm = await media.checkPermission();
      if (perm != GalleryPermissionAccess.authorized &&
          perm != GalleryPermissionAccess.limited) {
        state = state.copyWith(permission: perm, isLoading: false);
        return;
      }
      await _initializeAuthorizedLibrary(perm);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> requestPermissionAndLoad() async {
    try {
      await ref.read(sharedPreferencesProvider).setBool(_promptedPrefKey, true);
    } catch (_) {}

    final media = ref.read(mediaGalleryServiceProvider);
    final perm = await media.requestPermission();
    state = state.copyWith(
      permission: perm,
      hasPromptedPermission: true,
    );
    if (perm == GalleryPermissionAccess.authorized ||
        perm == GalleryPermissionAccess.limited) {
      await _initializeAuthorizedLibrary(perm);
    }
  }

  Future<void> recheckPermissionOnResume() async {
    final media = ref.read(mediaGalleryServiceProvider);
    final perm = await media.checkPermission();
    if (perm != state.permission) {
      state = state.copyWith(permission: perm);
      if (perm == GalleryPermissionAccess.authorized ||
          perm == GalleryPermissionAccess.limited) {
        await _initializeAuthorizedLibrary(perm);
      }
    }
  }

  Future<void> presentLimitedAccessManager() async {
    final media = ref.read(mediaGalleryServiceProvider);
    await media.presentLimitedPicker();
    await reloadLibrary();
  }

  /// Instant first-paint startup: renders the first 120 photos while LanceDB & albums open in parallel.
  Future<void> _initializeAuthorizedLibrary(GalleryPermissionAccess perm) async {
    final gen = ++_loadGeneration;
    state = state.copyWith(
      permission: perm,
      isLoading: state.allAssets.isEmpty,
      error: null,
    );

    final media = ref.read(mediaGalleryServiceProvider);
    final repo = ref.read(lanceDbRepoProvider);

    // Kick off LanceDB open concurrently with fast MediaStore first page
    final dbOpenFuture = () async {
      if (!repo.isOpen) {
        final appDir = await getApplicationDocumentsDirectory();
        await repo.open('${appDir.path}/lumina_lancedb');
      }
      await ref.read(insightsProvider.notifier).loadAll();
      await ref.read(peopleProvider.notifier).loadPeople();
    }();

    final fastAllFuture = media.loadAllAlbumFast();
    final albumsFuture = media.loadAlbums();

    final fastAll = await fastAllFuture;
    if (gen != _loadGeneration) return;

    List<AssetEntity> firstBatch = const [];
    final fastTotal = fastAll?.assetCount ?? 0;
    if (fastAll != null && fastTotal > 0) {
      final firstEnd =
          fastTotal < _initialBatchSize ? fastTotal : _initialBatchSize;
      firstBatch = await media.loadAlbumRange(
        fastAll.path,
        start: 0,
        end: firstEnd,
      );
    }
    if (gen != _loadGeneration) return;

    // Immediately show first screen with ZERO loading wait for LanceDB/albums!
    _masterAssets = firstBatch;
    final firstMap = <String, AssetEntity>{
      for (final a in firstBatch) a.id: a,
    };
    final firstGrouped = _buildSortedAndGrouped(
      firstBatch,
      state.indexedById,
      state.favoritesOnly,
      state.sortMode,
    );
    state = state.copyWith(
      isLoading: false,
      isScanningLibrary: fastTotal > firstBatch.length,
      scannedCount: firstBatch.length,
      totalLibraryCount: fastTotal,
      allAssets: firstBatch,
      sortedVisibleAssets: firstGrouped.$1,
      dateGroups: firstGrouped.$2,
      assetById: firstMap,
    );

    await dbOpenFuture;
    await ref.read(smartFoldersProvider.notifier).loadExistingFoldersFast();
    await _attachMediaListener();

    final snapshotFuture = repo.isOpen
        ? repo.getIndexSnapshot()
        : Future.value(const IndexSnapshot(byMediaId: {}, storageBytes: 0));
    final albums = await albumsFuture;
    final snapshot = await snapshotFuture;
    if (gen != _loadGeneration) return;

    final smartMap = _buildSmartFolderAssets(_masterAssets, snapshot.byMediaId);
    state = state.copyWith(
      albums: albums,
      indexedById: snapshot.byMediaId,
      assetsBySmartFolder: smartMap,
      lancedbStorageBytes: snapshot.storageBytes,
    );

    final allAlbum =
        albums.where((a) => a.isAll).firstOrNull ?? fastAll ?? albums.firstOrNull;
    await _scanRemainingAndFinalize(
      gen: gen,
      allAlbum: allAlbum,
      firstBatch: firstBatch,
      snapshot: snapshot,
      triggerIndexing: true,
    );
  }

  Future<void> _attachMediaListener() async {
    if (_listenerAttached) return;
    _listenerAttached = true;
    final media = ref.read(mediaGalleryServiceProvider);
    media.startChangeListener(() {
      reloadLibrary(triggerIndexing: true);
    });
  }

  Future<void> reloadLibrary({bool triggerIndexing = true}) async {
    UiInteractionGate.instance.notifyInteraction();
    final gen = ++_loadGeneration;
    try {
      final media = ref.read(mediaGalleryServiceProvider);
      final repo = ref.read(lanceDbRepoProvider);

      final snapshotFuture = repo.isOpen
          ? repo.getIndexSnapshot()
          : Future.value(const IndexSnapshot(byMediaId: {}, storageBytes: 0));
      final albums = await media.loadAlbums();
      final snapshot = await snapshotFuture;
      if (gen != _loadGeneration) return;

      final allAlbum =
          albums.where((a) => a.isAll).firstOrNull ?? albums.firstOrNull;
      final totalCount = allAlbum?.assetCount ?? 0;

      final firstEnd =
          totalCount < _initialBatchSize ? totalCount : _initialBatchSize;
      final List<AssetEntity> firstBatch = (allAlbum != null && totalCount > 0)
          ? await media.loadAlbumRange(allAlbum.path, start: 0, end: firstEnd)
          : const [];
      if (gen != _loadGeneration) return;

      _masterAssets = firstBatch;
      final firstMap = <String, AssetEntity>{
        for (final a in firstBatch) a.id: a,
      };

      final isPartialScan =
          allAlbum != null && totalCount > firstBatch.length;

      final initialSelectedId = state.selectedAlbumId;
      List<AssetEntity> initialDisplay = firstBatch;
      var clearSelected = false;
      if (initialSelectedId != null) {
        final selectedAlbum =
            albums.where((a) => a.id == initialSelectedId).firstOrNull;
        if (selectedAlbum != null && !selectedAlbum.isAll) {
          initialDisplay = await media.loadAllImages(selectedAlbum.path);
        } else {
          clearSelected = true;
        }
      }

      final initialGrouped = _buildSortedAndGrouped(
        initialDisplay,
        snapshot.byMediaId,
        state.favoritesOnly,
        state.sortMode,
      );

      state = state.copyWith(
        isLoading: false,
        isScanningLibrary: isPartialScan,
        scannedCount: firstBatch.length,
        totalLibraryCount: totalCount,
        albums: albums,
        clearSelectedAlbum: clearSelected,
        allAssets: initialDisplay,
        sortedVisibleAssets: initialGrouped.$1,
        dateGroups: initialGrouped.$2,
        assetById: firstMap,
        indexedById: snapshot.byMediaId,
        assetsBySmartFolder: _buildSmartFolderAssets(
          firstBatch,
          snapshot.byMediaId,
        ),
        lancedbStorageBytes: snapshot.storageBytes,
      );

      await _scanRemainingAndFinalize(
        gen: gen,
        allAlbum: allAlbum,
        firstBatch: firstBatch,
        snapshot: snapshot,
        triggerIndexing: triggerIndexing,
      );
    } catch (e) {
      debugPrint('Lumina reloadLibrary error: $e');
      state = state.copyWith(
        isLoading: false,
        isScanningLibrary: false,
        error: e.toString(),
      );
    }
  }

  /// Non-overlapping progressive range scan yielding during user gestures.
  Future<void> _scanRemainingAndFinalize({
    required int gen,
    required DeviceAlbum? allAlbum,
    required List<AssetEntity> firstBatch,
    required IndexSnapshot snapshot,
    required bool triggerIndexing,
  }) async {
    final media = ref.read(mediaGalleryServiceProvider);
    final repo = ref.read(lanceDbRepoProvider);
    final totalCount = allAlbum?.assetCount ?? firstBatch.length;

    final collected = List<AssetEntity>.from(firstBatch);
    final assetMap = <String, AssetEntity>{
      for (final a in firstBatch) a.id: a,
    };

    var incrementalGroups = (state.sortMode == GallerySortMode.newest &&
            !state.favoritesOnly &&
            state.selectedAlbumId == null)
        ? List<TimelineDateGroup>.from(state.dateGroups)
        : null;

    var cursor = firstBatch.length;
    var sinceLastEmit = 0;

    if (allAlbum != null && cursor < totalCount) {
      while (cursor < totalCount) {
        if (gen != _loadGeneration) return;
        await UiInteractionGate.instance.yieldIfBusy();
        if (gen != _loadGeneration) return;

        final nextEnd = (cursor + _rangeChunkSize) > totalCount
            ? totalCount
            : cursor + _rangeChunkSize;
        final batch = await media.loadAlbumRange(
          allAlbum.path,
          start: cursor,
          end: nextEnd,
        );
        if (batch.isEmpty) break;

        final startIdx = collected.length;
        collected.addAll(batch);
        for (final a in batch) {
          assetMap[a.id] = a;
        }
        cursor = nextEnd;
        sinceLastEmit += batch.length;

        if (incrementalGroups != null &&
            state.sortMode == GallerySortMode.newest &&
            !state.favoritesOnly &&
            state.selectedAlbumId == null) {
          incrementalGroups = _appendDateGroups(
            incrementalGroups,
            batch,
            startIdx,
          );
        } else {
          incrementalGroups = null;
        }

        if (sinceLastEmit >= _uiEmitInterval || cursor >= totalCount) {
          sinceLastEmit = 0;
          _masterAssets = collected;
          final mapSnapshot = Map<String, AssetEntity>.from(assetMap);

          if (state.selectedAlbumId == null) {
            if (incrementalGroups != null) {
              state = state.copyWith(
                scannedCount: collected.length,
                allAssets: List<AssetEntity>.from(collected),
                sortedVisibleAssets: List<AssetEntity>.from(collected),
                dateGroups: List<TimelineDateGroup>.from(incrementalGroups),
                assetById: mapSnapshot,
                assetsBySmartFolder: _buildSmartFolderAssets(
                  collected,
                  state.indexedById,
                ),
              );
            } else {
              final grouped = _buildSortedAndGrouped(
                collected,
                state.indexedById,
                state.favoritesOnly,
                state.sortMode,
              );
              state = state.copyWith(
                scannedCount: collected.length,
                allAssets: List<AssetEntity>.from(collected),
                sortedVisibleAssets: grouped.$1,
                dateGroups: grouped.$2,
                assetById: mapSnapshot,
                assetsBySmartFolder: _buildSmartFolderAssets(
                  collected,
                  state.indexedById,
                ),
              );
            }
          } else {
            state = state.copyWith(
              scannedCount: collected.length,
              assetById: mapSnapshot,
              assetsBySmartFolder: _buildSmartFolderAssets(
                collected,
                state.indexedById,
              ),
            );
          }
        }

        await Future<void>.delayed(const Duration(milliseconds: 8));
      }
    }
    if (gen != _loadGeneration) return;

    _masterAssets = collected;

    // Prune deleted device photos from LanceDB automatically after full scan
    var finalSnapshot = snapshot;
    if (repo.isOpen && snapshot.byMediaId.isNotEmpty) {
      final deletedIds = snapshot.byMediaId.keys
          .where((id) => !assetMap.containsKey(id))
          .toList(growable: false);
      if (deletedIds.isNotEmpty) {
        await repo.deletePhotos(deletedIds);
        finalSnapshot = await repo.getIndexSnapshot();
        await ref.read(insightsProvider.notifier).loadAll();
        await ref.read(peopleProvider.notifier).loadPeople();
      }
    }
    if (gen != _loadGeneration) return;

    final smartMap = _buildSmartFolderAssets(collected, finalSnapshot.byMediaId);

    if (state.selectedAlbumId == null) {
      final (sorted, groups) = (incrementalGroups != null &&
              state.sortMode == GallerySortMode.newest &&
              !state.favoritesOnly)
          ? (
              List<AssetEntity>.from(collected),
              List<TimelineDateGroup>.from(incrementalGroups),
            )
          : _buildSortedAndGrouped(
              collected,
              finalSnapshot.byMediaId,
              state.favoritesOnly,
              state.sortMode,
            );
      state = state.copyWith(
        isScanningLibrary: false,
        scannedCount: collected.length,
        totalLibraryCount: collected.length,
        allAssets: List<AssetEntity>.from(collected),
        sortedVisibleAssets: sorted,
        dateGroups: groups,
        assetById: assetMap,
        indexedById: finalSnapshot.byMediaId,
        assetsBySmartFolder: smartMap,
        lancedbStorageBytes: finalSnapshot.storageBytes,
      );
    } else {
      state = state.copyWith(
        isScanningLibrary: false,
        scannedCount: collected.length,
        totalLibraryCount: collected.length,
        assetById: assetMap,
        indexedById: finalSnapshot.byMediaId,
        assetsBySmartFolder: smartMap,
        lancedbStorageBytes: finalSnapshot.storageBytes,
      );
    }

    if (triggerIndexing) {
      ref.read(indexingProvider.notifier).startBackgroundPipeline(_masterAssets);
    }
  }

  Future<void> selectAlbum(String? albumId) async {
    UiInteractionGate.instance.notifyInteraction();
    final gen = ++_albumSwitchGen;

    final List<AssetEntity> nextAssets;
    final bool clear;
    if (albumId == null) {
      nextAssets = _masterAssets;
      clear = true;
    } else {
      final album = state.albums.where((a) => a.id == albumId).firstOrNull;
      if (album == null || album.isAll) {
        nextAssets = _masterAssets;
        clear = true;
      } else {
        final media = ref.read(mediaGalleryServiceProvider);
        nextAssets = await media.loadAllImages(album.path);
        clear = false;
      }
    }
    if (gen != _albumSwitchGen) return;

    final grouped = _buildSortedAndGrouped(
      nextAssets,
      state.indexedById,
      state.favoritesOnly,
      state.sortMode,
    );
    state = state.copyWith(
      selectedAlbumId: clear ? null : albumId,
      clearSelectedAlbum: clear,
      allAssets: nextAssets,
      sortedVisibleAssets: grouped.$1,
      dateGroups: grouped.$2,
    );
  }

  void toggleFavoritesOnly() {
    UiInteractionGate.instance.notifyInteraction();
    final nextFav = !state.favoritesOnly;
    final grouped = _buildSortedAndGrouped(
      state.allAssets,
      state.indexedById,
      nextFav,
      state.sortMode,
    );
    state = state.copyWith(
      favoritesOnly: nextFav,
      sortedVisibleAssets: grouped.$1,
      dateGroups: grouped.$2,
    );
  }

  void setSortMode(GallerySortMode mode) {
    UiInteractionGate.instance.notifyInteraction();
    if (mode == state.sortMode) return;
    final grouped = _buildSortedAndGrouped(
      state.allAssets,
      state.indexedById,
      state.favoritesOnly,
      mode,
    );
    state = state.copyWith(
      sortMode: mode,
      sortedVisibleAssets: grouped.$1,
      dateGroups: grouped.$2,
    );
  }

  /// Incrementally merges newly indexed batch records without a full LanceDB readback!
  void mergeIndexedEntries(List<PhotoUpsertEntry> entries) {
    if (entries.isEmpty) return;
    final updatedIndexed = Map<String, IndexedPhotoRecord>.from(state.indexedById);
    final affectedFolderIds = <String>{};

    for (final e in entries) {
      final prev = updatedIndexed[e.mediaId];
      if (prev != null && prev.smartFolderId != e.smartFolderId) {
        affectedFolderIds.add(prev.smartFolderId);
      }
      affectedFolderIds.add(e.smartFolderId);
      updatedIndexed[e.mediaId] = IndexedPhotoRecord(
        mediaId: e.mediaId,
        modifiedAt: e.modifiedAt,
        smartFolderId: e.smartFolderId,
        smartScore: e.smartScore,
        isManualFolder: e.isManualFolder,
        isFavorite: e.isFavorite,
      );
    }

    final smartMap = _buildSmartFolderAssets(_masterAssets, updatedIndexed);
    state = state.copyWith(
      indexedById: updatedIndexed,
      assetsBySmartFolder: smartMap,
    );
  }

  /// Updates in-memory smart folder assignments after manual move without full DB scan.
  void updatePhotoFoldersInMemory(
    List<String> mediaIds,
    String folderId, {
    bool isManual = true,
  }) {
    if (mediaIds.isEmpty) return;
    final updatedIndexed = Map<String, IndexedPhotoRecord>.from(state.indexedById);
    for (final id in mediaIds) {
      final prev = updatedIndexed[id];
      if (prev == null) continue;
      updatedIndexed[id] = IndexedPhotoRecord(
        mediaId: prev.mediaId,
        modifiedAt: prev.modifiedAt,
        smartFolderId: folderId,
        smartScore: prev.smartScore,
        isManualFolder: isManual,
        isFavorite: prev.isFavorite,
      );
    }
    state = state.copyWith(
      indexedById: updatedIndexed,
      assetsBySmartFolder: _buildSmartFolderAssets(_masterAssets, updatedIndexed),
    );
  }

  Future<void> refreshIndexSnapshot() async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return;
    final snapshot = await repo.getIndexSnapshot();
    final smartMap = _buildSmartFolderAssets(_masterAssets, snapshot.byMediaId);
    if (state.favoritesOnly) {
      final grouped = _buildSortedAndGrouped(
        state.allAssets,
        snapshot.byMediaId,
        true,
        state.sortMode,
      );
      state = state.copyWith(
        indexedById: snapshot.byMediaId,
        assetsBySmartFolder: smartMap,
        lancedbStorageBytes: snapshot.storageBytes,
        sortedVisibleAssets: grouped.$1,
        dateGroups: grouped.$2,
      );
    } else {
      state = state.copyWith(
        indexedById: snapshot.byMediaId,
        assetsBySmartFolder: smartMap,
        lancedbStorageBytes: snapshot.storageBytes,
      );
    }
  }

  Future<void> compactDatabase() async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return;
    final bytes = await repo.compact();
    state = state.copyWith(lancedbStorageBytes: bytes);
  }

  Future<void> toggleFavorite(String mediaId) async {
    final current = state.indexedById[mediaId];
    final nextFav = !(current?.isFavorite ?? false);

    if (current != null) {
      final updated = Map<String, IndexedPhotoRecord>.from(state.indexedById);
      updated[mediaId] = IndexedPhotoRecord(
        mediaId: current.mediaId,
        modifiedAt: current.modifiedAt,
        smartFolderId: current.smartFolderId,
        smartScore: current.smartScore,
        isManualFolder: current.isManualFolder,
        isFavorite: nextFav,
      );
      if (state.favoritesOnly) {
        final grouped = _buildSortedAndGrouped(
          state.allAssets,
          updated,
          true,
          state.sortMode,
        );
        state = state.copyWith(
          indexedById: updated,
          sortedVisibleAssets: grouped.$1,
          dateGroups: grouped.$2,
        );
      } else {
        state = state.copyWith(indexedById: updated);
      }
    }

    final repo = ref.read(lanceDbRepoProvider);
    if (repo.isOpen) {
      await repo.setFavorite(mediaId: mediaId, isFavorite: nextFav);
    }
  }

  Future<List<String>> deleteAssets(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final media = ref.read(mediaGalleryServiceProvider);
    final deleted = await media.deleteAssets(ids);
    if (deleted.isNotEmpty) {
      final repo = ref.read(lanceDbRepoProvider);
      if (repo.isOpen) {
        await repo.deletePhotos(deleted);
        await ref.read(insightsProvider.notifier).loadAll();
        await ref.read(peopleProvider.notifier).loadPeople();
      }
      await reloadLibrary(triggerIndexing: false);
    }
    return deleted;
  }

  List<AssetEntity> get masterAssets => _masterAssets;

  static Map<String, List<AssetEntity>> _buildSmartFolderAssets(
    List<AssetEntity> masterAssets,
    Map<String, IndexedPhotoRecord> indexedById,
  ) {
    if (indexedById.isEmpty || masterAssets.isEmpty) return const {};
    final map = <String, List<AssetEntity>>{};
    for (final asset in masterAssets) {
      final rec = indexedById[asset.id];
      if (rec == null) continue;
      (map[rec.smartFolderId] ??= []).add(asset);
    }
    return map;
  }

  static String _dateLabelFor(
    DateTime dt,
    DateTime now,
    DateTime today,
    DateTime yesterday,
  ) {
    final d = DateTime(dt.year, dt.month, dt.day);
    if (d == today) return 'Today';
    if (d == yesterday) return 'Yesterday';
    if (dt.year == now.year && dt.month == now.month) {
      return 'Earlier this month';
    }
    final key = dt.year * 12 + dt.month;
    return _monthLabelCache.putIfAbsent(
      key,
      () => '${_monthNames[dt.month]} ${dt.year}',
    );
  }

  static List<TimelineDateGroup> _appendDateGroups(
    List<TimelineDateGroup> existing,
    List<AssetEntity> incoming,
    int startFlatIndex,
  ) {
    if (incoming.isEmpty) return existing;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));

    final groups = List<TimelineDateGroup>.from(existing);
    List<AssetEntity>? activeTailItems;
    var cursor = startFlatIndex;

    for (final a in incoming) {
      final label = _dateLabelFor(a.createDateTime, now, today, yesterday);
      if (groups.isNotEmpty && groups.last.label == label) {
        final last = groups.last;
        // Copy existing tail list at most ONCE per batch instead of per photo (O(batchSize)!)
        activeTailItems ??= List<AssetEntity>.from(last.items);
        activeTailItems.add(a);
      } else {
        if (activeTailItems != null && groups.isNotEmpty) {
          final prev = groups.last;
          groups[groups.length - 1] = TimelineDateGroup(
            label: prev.label,
            items: activeTailItems,
            startFlatIndex: prev.startFlatIndex,
          );
          activeTailItems = null;
        }
        final nextItems = <AssetEntity>[a];
        groups.add(
          TimelineDateGroup(
            label: label,
            items: nextItems,
            startFlatIndex: cursor,
          ),
        );
        activeTailItems = nextItems;
      }
      cursor++;
    }

    if (activeTailItems != null && groups.isNotEmpty) {
      final prev = groups.last;
      groups[groups.length - 1] = TimelineDateGroup(
        label: prev.label,
        items: activeTailItems,
        startFlatIndex: prev.startFlatIndex,
      );
    }
    return groups;
  }

  static (List<AssetEntity>, List<TimelineDateGroup>) _buildSortedAndGrouped(
    List<AssetEntity> assets,
    Map<String, IndexedPhotoRecord> indexedById,
    bool favoritesOnly,
    GallerySortMode sortMode,
  ) {
    final filtered = favoritesOnly
        ? assets
            .where((a) => indexedById[a.id]?.isFavorite ?? false)
            .toList(growable: false)
        : List<AssetEntity>.from(assets, growable: false);

    switch (sortMode) {
      case GallerySortMode.newest:
        filtered.sort(
          (a, b) => (b.createDateSecond ?? 0).compareTo(a.createDateSecond ?? 0),
        );
      case GallerySortMode.oldest:
        filtered.sort(
          (a, b) => (a.createDateSecond ?? 0).compareTo(b.createDateSecond ?? 0),
        );
      case GallerySortMode.name:
        filtered.sort(
          (a, b) => (a.title ?? '')
              .toLowerCase()
              .compareTo((b.title ?? '').toLowerCase()),
        );
      case GallerySortMode.resolution:
        filtered.sort(
          (a, b) => (b.width * b.height).compareTo(a.width * a.height),
        );
    }

    if (filtered.isEmpty) return (filtered, const []);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));

    final groups = <TimelineDateGroup>[];
    String? currentLabel;
    var currentItems = <AssetEntity>[];
    var startIdx = 0;

    for (var i = 0; i < filtered.length; i++) {
      final a = filtered[i];
      final label = _dateLabelFor(a.createDateTime, now, today, yesterday);
      if (label != currentLabel) {
        if (currentLabel != null && currentItems.isNotEmpty) {
          groups.add(
            TimelineDateGroup(
              label: currentLabel,
              items: currentItems,
              startFlatIndex: startIdx,
            ),
          );
          startIdx += currentItems.length;
        }
        currentLabel = label;
        currentItems = [a];
      } else {
        currentItems.add(a);
      }
    }

    if (currentLabel != null && currentItems.isNotEmpty) {
      groups.add(
        TimelineDateGroup(
          label: currentLabel,
          items: currentItems,
          startFlatIndex: startIdx,
        ),
      );
    }

    return (filtered, groups);
  }
}

final galleryProvider = NotifierProvider<GalleryNotifier, GalleryState>(
  GalleryNotifier.new,
);
