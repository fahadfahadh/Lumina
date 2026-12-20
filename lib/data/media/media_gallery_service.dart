import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';

enum GalleryPermissionAccess {
  unknown,
  authorized,
  limited,
  denied,
}

class DeviceAlbum {
  final String id;
  final String name;
  final int assetCount;
  final bool isAll;
  final AssetPathEntity path;

  const DeviceAlbum({
    required this.id,
    required this.name,
    required this.assetCount,
    required this.isAll,
    required this.path,
  });
}

/// Strict images-only MediaStore service via `photo_manager`.
/// Never copies images into app storage; reads directly from device MediaStore.
class MediaGalleryService {
  static const int pageSize = 200;
  Timer? _changeDebounce;
  void Function(dynamic)? _changeCallback;

  static FilterOptionGroup get _defaultFilter => FilterOptionGroup(
        containsPathModified: true,
        orders: [
          const OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      );

  Future<GalleryPermissionAccess> checkPermission() async {
    final state = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.image,
          mediaLocation: true,
        ),
      ),
    );
    return _mapState(state);
  }

  Future<GalleryPermissionAccess> requestPermission() async {
    final state = await PhotoManager.requestPermissionExtend(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.image,
          mediaLocation: true,
        ),
      ),
    );
    return _mapState(state);
  }

  Future<void> openAppSettings() => PhotoManager.openSetting();

  Future<void> presentLimitedPicker() => PhotoManager.presentLimited(
        type: RequestType.image,
      );

  GalleryPermissionAccess _mapState(PermissionState state) {
    if (state == PermissionState.authorized) {
      return GalleryPermissionAccess.authorized;
    }
    if (state == PermissionState.limited) {
      return GalleryPermissionAccess.limited;
    }
    return GalleryPermissionAccess.denied;
  }

  /// Fast single-query lookup for the combined "All Photos" album without counting every folder.
  Future<DeviceAlbum?> loadAllAlbumFast() async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
      filterOption: _defaultFilter,
    );
    if (paths.isEmpty) return null;
    final all = paths.first;
    final count = await all.assetCountAsync;
    return DeviceAlbum(
      id: all.id,
      name: 'All Photos',
      assetCount: count,
      isAll: true,
      path: all,
    );
  }

  /// Fetches all image-only albums with concurrent count queries.
  Future<List<DeviceAlbum>> loadAlbums() async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      hasAll: true,
      filterOption: _defaultFilter,
    );

    final counts = await Future.wait(paths.map((p) => p.assetCountAsync));
    final albums = <DeviceAlbum>[];
    for (var i = 0; i < paths.length; i++) {
      final p = paths[i];
      final count = counts[i];
      if (count <= 0 && !p.isAll) continue;
      albums.add(
        DeviceAlbum(
          id: p.id,
          name: p.isAll ? 'All Photos' : p.name,
          assetCount: count,
          isAll: p.isAll,
          path: p,
        ),
      );
    }
    return albums;
  }

  Future<List<AssetEntity>> loadAlbumRange(
    AssetPathEntity album, {
    required int start,
    required int end,
  }) {
    return album.getAssetListRange(start: start, end: end);
  }

  Future<List<AssetEntity>> loadAlbumPage(
    AssetPathEntity album, {
    required int page,
    int size = pageSize,
  }) {
    return album.getAssetListPaged(page: page, size: size);
  }

  Future<List<AssetEntity>> loadAllImages(AssetPathEntity allAlbum) async {
    final total = await allAlbum.assetCountAsync;
    if (total <= 0) return const [];
    final pages = (total / pageSize).ceil();
    final result = <AssetEntity>[];
    for (var p = 0; p < pages; p++) {
      final batch = await allAlbum.getAssetListPaged(page: p, size: pageSize);
      result.addAll(batch);
    }
    return result;
  }

  Future<void> shareAssets(List<AssetEntity> assets) async {
    final files = <XFile>[];
    for (final asset in assets) {
      final file = await asset.file;
      if (file != null && await file.exists()) {
        files.add(XFile(file.path));
      }
    }
    if (files.isEmpty) return;
    await SharePlus.instance.share(ShareParams(files: files));
  }

  Future<List<String>> deleteAssets(List<String> ids) async {
    if (ids.isEmpty) return const [];
    return PhotoManager.editor.deleteWithIds(ids);
  }

  void startChangeListener(VoidCallback onChanged) {
    stopChangeListener();
    _changeCallback = (_) {
      _changeDebounce?.cancel();
      _changeDebounce = Timer(const Duration(milliseconds: 750), onChanged);
    };
    PhotoManager.addChangeCallback(_changeCallback!);
    PhotoManager.startChangeNotify();
  }

  void stopChangeListener() {
    _changeDebounce?.cancel();
    _changeDebounce = null;
    if (_changeCallback != null) {
      PhotoManager.removeChangeCallback(_changeCallback!);
      _changeCallback = null;
    }
    PhotoManager.stopChangeNotify();
  }
}
