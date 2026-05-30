import 'package:photo_manager/photo_manager.dart';
import '../../domain/entities/photo_entity.dart';

/// Wraps photo_manager to provide paginated photo access.
class PhotoManagerDatasource {
  static const int _pageSize = 60;

  /// Requests permission and returns true if granted.
  Future<bool> requestPermission() async {
    final result = await PhotoManager.requestPermissionExtend();
    return result.isAuth;
  }

  /// Returns all [AssetPathEntity] albums sorted by modification date.
  Future<List<AssetPathEntity>> getAlbums() async {
    return PhotoManager.getAssetPathList(
      type: RequestType.image,
      filterOption: FilterOptionGroup(
        orders: [
          const OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      ),
    );
  }

  /// Fetches a page of [PhotoEntity] from [album].
  Future<List<PhotoEntity>> getPhotos({
    required AssetPathEntity album,
    required int page,
  }) async {
    final assets = await album.getAssetListPaged(
      page: page,
      size: _pageSize,
    );
    return Future.wait(assets.map(_assetToEntity));
  }

  Future<PhotoEntity> _assetToEntity(AssetEntity asset) async {
    // Fetch 200x200 thumbnail — non-blocking, cached by photo_manager
    final thumb = await asset.thumbnailDataWithSize(
      const ThumbnailSize(200, 200),
      quality: 85,
    );
    return PhotoEntity(
      id: asset.id,
      path: asset.relativePath ?? asset.title ?? asset.id,
      date: asset.createDateTime,
      width: asset.width,
      height: asset.height,
      albumName: null, // filled in by repository from album name
      thumbnail: thumb,
    );
  }

  /// Fetches a single full-resolution [AssetEntity] by id.
  Future<AssetEntity?> getAssetById(String id) =>
      AssetEntity.fromId(id);

  /// Clears photo_manager's on-disk file cache.
  Future<void> clearCache() async {
    await PhotoManager.clearFileCache();
  }

  /// Returns total asset count for [album].
  Future<int> getAssetCount(AssetPathEntity album) => album.assetCountAsync;
}
