import 'package:objectbox/objectbox.dart';

/// ObjectBox entity persisting AI index metadata per photo asset.
@Entity()
class IndexedPhoto {
  @Id()
  int id = 0;

  /// Stable AssetEntity.id from photo_manager.
  @Index()
  String assetId = '';

  String filePath = '';
  String? albumName;

  /// Original filename e.g. "IMG_20231105_120304.jpg"
  /// Stored separately for fast keyword matching by name.
  String? fileName;

  @Property(type: PropertyType.date)
  DateTime date = DateTime.now();

  int widthPx = 0;
  int heightPx = 0;

  /// JSON string of extracted EXIF tags (camera, GPS, orientation, etc.)
  String? exifJson;

  bool hasOcrText = false;
  String? ocrText; // truncated to 500 chars

  /// Embedding schema version.
  /// v0 = invalid (zero vector from old broken code).
  /// v1 = correct MobileCLIP-S0 embedding with OpenCLIP normalization + real BPE.
  int embeddingVersion = 0;

  /// 512-dimensional MobileCLIP image embedding.
  /// Indexed with HNSW for approximate nearest-neighbor search.
  @HnswIndex(dimensions: 512, distanceType: VectorDistanceType.cosine)
  @Property(type: PropertyType.floatVector)
  List<double>? embedding;

  IndexedPhoto();
}
