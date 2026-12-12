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

  /// Fetches all image-only albums sorted by asset count (All Photos first).
  Future<List<DeviceAlbum>> loadAlbums() async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      hasAll: true,
      filterOption: FilterOptionGroup(
        containsPathModified: true,
        orders: [
          const OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      ),
    );

    final albums = <DeviceAlbum>[];
    for (final p in paths) {
      final count = await p.assetCountAsync;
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
    PhotoManager.addChangeCallback((_) => onChanged());
    PhotoManager.startChangeNotify();
  }

  void stopChangeListener() {
    PhotoManager.stopChangeNotify();
  }
}
