import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import '../data/lancedb/lancedb_repository.dart';
import '../data/media/media_gallery_service.dart';
import 'app_providers.dart';
import 'indexing_controller.dart';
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
    this.lancedbStorageBytes = 0,
    this.error,
  });

  bool get hasAccess =>
      permission == GalleryPermissionAccess.authorized ||
      permission == GalleryPermissionAccess.limited;

  int get indexedCount => indexedById.length;

  int countForSmartFolder(String folderId) {
    var count = 0;
    for (final rec in indexedById.values) {
      if (rec.smartFolderId == folderId && assetById.containsKey(rec.mediaId)) {
        count++;
      }
    }
    return count;
  }

  List<AssetEntity> assetsForSmartFolder(String folderId) {
    final matched = <AssetEntity>[];
    for (final asset in allAssets) {
      final rec = indexedById[asset.id];
      if (rec != null && rec.smartFolderId == folderId) {
        matched.add(asset);
      }
    }
    return matched;
  }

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
      lancedbStorageBytes: lancedbStorageBytes ?? this.lancedbStorageBytes,
      error: error,
    );
  }
}

class GalleryNotifier extends Notifier<GalleryState> {
  static const _promptedPrefKey = 'lumina_has_prompted_permission';
  static const int _initialPageSize = 120;
  static const int _progressivePageSize = 300;
  static final DateFormat _monthFmt = DateFormat('MMMM yyyy');

  bool _listenerAttached = false;
  int _loadGeneration = 0;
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
    state = state.copyWith(isLoading: true, error: null);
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

  Future<void> _initializeAuthorizedLibrary(GalleryPermissionAccess perm) async {
    state = state.copyWith(permission: perm, isLoading: true, error: null);
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) {
      final appDir = await getApplicationDocumentsDirectory();
      await repo.open('${appDir.path}/lumina_lancedb');
    }

    await ref.read(smartFoldersProvider.notifier).loadExistingFoldersFast();
    await _attachMediaListener();
    await reloadLibrary(triggerIndexing: true);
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

      // Instant first-screen render: load only first 120 images first
      final List<AssetEntity> firstBatch = (allAlbum != null && totalCount > 0)
          ? await media.loadAlbumPage(
              allAlbum.path,
              page: 0,
              size: _initialPageSize,
            )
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
        lancedbStorageBytes: snapshot.storageBytes,
      );

      // Progressive background page scan for large galleries
      var fullAssets = List<AssetEntity>.from(firstBatch);
      if (isPartialScan) {
        final collected = <AssetEntity>[];
        final totalPages = (totalCount / _progressivePageSize).ceil();
        for (var p = 0; p < totalPages; p++) {
          if (gen != _loadGeneration) return;
          final batch = await media.loadAlbumPage(
            allAlbum.path,
            page: p,
            size: _progressivePageSize,
          );
          if (batch.isEmpty) break;
          collected.addAll(batch);
          if (collected.length > firstBatch.length) {
            _masterAssets = collected;
            final currentMap = <String, AssetEntity>{
              for (final a in collected) a.id: a,
            };
            if (state.selectedAlbumId == null) {
              final grouped = _buildSortedAndGrouped(
                collected,
                state.indexedById,
                state.favoritesOnly,
                state.sortMode,
              );
              state = state.copyWith(
                scannedCount: collected.length,
                allAssets: collected,
                sortedVisibleAssets: grouped.$1,
                dateGroups: grouped.$2,
                assetById: currentMap,
              );
            } else {
              state = state.copyWith(
                scannedCount: collected.length,
                assetById: currentMap,
              );
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fullAssets = collected;
      }
      if (gen != _loadGeneration) return;

      _masterAssets = fullAssets;
      final fullMap = <String, AssetEntity>{
        for (final a in fullAssets) a.id: a,
      };

      // Prune deleted device photos from LanceDB automatically after full scan
      var finalSnapshot = snapshot;
      if (repo.isOpen && snapshot.byMediaId.isNotEmpty) {
        final deletedIds = snapshot.byMediaId.keys
            .where((id) => !fullMap.containsKey(id))
            .toList(growable: false);
        if (deletedIds.isNotEmpty) {
          await repo.deletePhotos(deletedIds);
          finalSnapshot = await repo.getIndexSnapshot();
        }
      }

      if (state.selectedAlbumId == null) {
        final grouped = _buildSortedAndGrouped(
          fullAssets,
          finalSnapshot.byMediaId,
          state.favoritesOnly,
          state.sortMode,
        );
        state = state.copyWith(
          isScanningLibrary: false,
          scannedCount: fullAssets.length,
          totalLibraryCount: fullAssets.length,
          allAssets: fullAssets,
          sortedVisibleAssets: grouped.$1,
          dateGroups: grouped.$2,
          assetById: fullMap,
          indexedById: finalSnapshot.byMediaId,
          lancedbStorageBytes: finalSnapshot.storageBytes,
        );
      } else {
        state = state.copyWith(
          isScanningLibrary: false,
          scannedCount: fullAssets.length,
          totalLibraryCount: fullAssets.length,
          assetById: fullMap,
          indexedById: finalSnapshot.byMediaId,
          lancedbStorageBytes: finalSnapshot.storageBytes,
        );
      }

      if (triggerIndexing) {
        ref.read(indexingProvider.notifier).startBackgroundPipeline(_masterAssets);
      }
    } catch (e) {
      debugPrint('Lumina reloadLibrary error: $e');
      state = state.copyWith(
        isLoading: false,
        isScanningLibrary: false,
        error: e.toString(),
      );
    }
  }

  Future<void> selectAlbum(String? albumId) async {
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

  Future<void> refreshIndexSnapshot() async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return;
    final snapshot = await repo.getIndexSnapshot();
    if (state.favoritesOnly) {
      final grouped = _buildSortedAndGrouped(
        state.allAssets,
        snapshot.byMediaId,
        true,
        state.sortMode,
      );
      state = state.copyWith(
        indexedById: snapshot.byMediaId,
        lancedbStorageBytes: snapshot.storageBytes,
        sortedVisibleAssets: grouped.$1,
        dateGroups: grouped.$2,
      );
    } else {
      state = state.copyWith(
        indexedById: snapshot.byMediaId,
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
      }
      await reloadLibrary(triggerIndexing: false);
    }
    return deleted;
  }

  List<AssetEntity> get masterAssets => _masterAssets;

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
          (a, b) =>
              (a.title ?? '').toLowerCase().compareTo((b.title ?? '').toLowerCase()),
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
      final dt = a.createDateTime;
      final d = DateTime(dt.year, dt.month, dt.day);
      final String label;
      if (d == today) {
        label = 'Today';
      } else if (d == yesterday) {
        label = 'Yesterday';
      } else if (dt.year == now.year && dt.month == now.month) {
        label = 'Earlier this month';
      } else {
        label = _monthFmt.format(dt);
      }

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
