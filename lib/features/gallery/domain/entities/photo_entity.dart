import 'dart:typed_data';

/// Domain entity representing a single photo asset from device storage.
class PhotoEntity {
  final String id;         // AssetEntity.id (stable across sessions)
  final String path;       // relative path / display name
  final DateTime date;
  final int width;
  final int height;
  final String? albumName;
  final Uint8List? thumbnail; // 200×200 JPEG bytes, nullable until loaded

  const PhotoEntity({
    required this.id,
    required this.path,
    required this.date,
    required this.width,
    required this.height,
    this.albumName,
    this.thumbnail,
  });

  PhotoEntity copyWith({Uint8List? thumbnail}) {
    return PhotoEntity(
      id: id,
      path: path,
      date: date,
      width: width,
      height: height,
      albumName: albumName,
      thumbnail: thumbnail ?? this.thumbnail,
    );
  }

  double get aspectRatio => width == 0 ? 1.0 : width / height;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is PhotoEntity && other.id == id);

  @override
  int get hashCode => id.hashCode;
}
