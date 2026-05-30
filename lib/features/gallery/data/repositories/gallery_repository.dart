import 'package:photo_manager/photo_manager.dart';
import '../../domain/entities/photo_entity.dart';
import '../datasources/photo_manager_datasource.dart';

class GalleryRepository {
  final PhotoManagerDatasource _datasource;

  GalleryRepository(this._datasource);

  Future<bool> requestPermission() => _datasource.requestPermission();

  Future<List<AssetPathEntity>> getAlbums() => _datasource.getAlbums();

  Future<List<PhotoEntity>> getPhotos({
    required AssetPathEntity album,
    required int page,
  }) async {
    final photos = await _datasource.getPhotos(album: album, page: page);
    // Stamp each entity with its album name
    return photos
        .map((p) => PhotoEntity(
              id: p.id,
              path: p.path,
              date: p.date,
              width: p.width,
              height: p.height,
              albumName: album.name,
              thumbnail: p.thumbnail,
            ))
        .toList();
  }

  Future<int> getAssetCount(AssetPathEntity album) =>
      _datasource.getAssetCount(album);

  Future<AssetEntity?> getAssetById(String id) =>
      _datasource.getAssetById(id);

  Future<void> clearCache() => _datasource.clearCache();
}
