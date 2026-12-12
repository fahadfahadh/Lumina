import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';

/// Strict memory-only LRU thumbnail byte cache.
/// Never copies images to disk; keeps peak thumbnail RAM under ~10 MB.
class ThumbnailMemoryCache {
  ThumbnailMemoryCache._();
  static final ThumbnailMemoryCache instance = ThumbnailMemoryCache._();

  static const int _maxEntries = 240;
  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  final Map<String, Future<Uint8List?>> _inFlight = {};

  /// Caps Flutter's decoded image cache to prevent memory spikes during fast scrolling.
  static void configureImageCache() {
    PaintingBinding.instance.imageCache.maximumSize = 180;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 60 * 1024 * 1024;
  }

  String _key(String id, int size) => '$id@$size';

  Uint8List? getCached(String id, int size) {
    final key = _key(id, size);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit; // refresh LRU position
    }
    return hit;
  }

  Future<Uint8List?> loadThumbnail(AssetEntity asset, {int size = 280}) {
    final key = _key(asset.id, size);
    final cached = getCached(asset.id, size);
    if (cached != null) return Future.value(cached);

    final pending = _inFlight[key];
    if (pending != null) return pending;

    final future = asset
        .thumbnailDataWithSize(
          ThumbnailSize.square(size),
          format: ThumbnailFormat.jpeg,
          quality: 82,
        )
        .then((bytes) {
      if (bytes != null && bytes.isNotEmpty) {
        _put(key, bytes);
      }
      return bytes;
    }).catchError((_) {
      return null;
    }).whenComplete(() {
      _inFlight.remove(key);
    });

    _inFlight[key] = future;
    return future;
  }

  void _put(String key, Uint8List bytes) {
    _cache.remove(key);
    _cache[key] = bytes;
    while (_cache.length > _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  void clear() {
    _cache.clear();
    _inFlight.clear();
  }
}
