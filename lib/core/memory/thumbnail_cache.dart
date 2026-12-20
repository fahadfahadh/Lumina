import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';

/// Cancellation token attached to a queued thumbnail decode.
/// When a grid tile scrolls off-screen, cancelling avoids wasted MediaStore work.
class ThumbnailLoadToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}

class _QueuedThumbnailTask {
  final String key;
  final AssetEntity asset;
  final int size;
  final ThumbnailLoadToken? token;
  final Completer<Uint8List?> completer;

  _QueuedThumbnailTask({
    required this.key,
    required this.asset,
    required this.size,
    required this.token,
    required this.completer,
  });
}

/// Strict memory-only LRU thumbnail byte cache with a LIFO prioritized concurrency queue.
/// Never copies images to disk; cancels off-screen requests during fast flings.
class ThumbnailMemoryCache {
  ThumbnailMemoryCache._();
  static final ThumbnailMemoryCache instance = ThumbnailMemoryCache._();

  static const int _maxEntries = 260;
  static const int _maxConcurrent = 6;

  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  final Map<String, Future<Uint8List?>> _inFlight = {};
  final List<_QueuedThumbnailTask> _queue = [];
  int _activeCount = 0;

  /// Caps Flutter's decoded image cache to prevent memory spikes during fast scrolling.
  static void configureImageCache() {
    PaintingBinding.instance.imageCache.maximumSize = 200;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 64 * 1024 * 1024;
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

  Future<Uint8List?> loadThumbnail(
    AssetEntity asset, {
    int size = 280,
    ThumbnailLoadToken? token,
  }) {
    final key = _key(asset.id, size);
    final cached = getCached(asset.id, size);
    if (cached != null) return Future.value(cached);

    final pending = _inFlight[key];
    if (pending != null) return pending;

    final completer = Completer<Uint8List?>();
    final future = completer.future;
    _inFlight[key] = future;

    _queue.add(
      _QueuedThumbnailTask(
        key: key,
        asset: asset,
        size: size,
        token: token,
        completer: completer,
      ),
    );
    _pumpQueue();
    return future;
  }

  void _pumpQueue() {
    while (_activeCount < _maxConcurrent && _queue.isNotEmpty) {
      // LIFO: newest visible tiles after a fling decode first!
      final task = _queue.removeLast();
      if (task.token?.isCancelled ?? false) {
        _inFlight.remove(task.key);
        if (!task.completer.isCompleted) {
          task.completer.complete(null);
        }
        continue;
      }

      _activeCount++;
      task.asset
          .thumbnailDataWithSize(
            ThumbnailSize.square(task.size),
            format: ThumbnailFormat.jpeg,
            quality: 82,
          )
          .then((bytes) {
        if (bytes != null && bytes.isNotEmpty) {
          _put(task.key, bytes);
        }
        if (!task.completer.isCompleted) {
          task.completer.complete(bytes);
        }
      }).catchError((_) {
        if (!task.completer.isCompleted) {
          task.completer.complete(null);
        }
      }).whenComplete(() {
        _activeCount--;
        _inFlight.remove(task.key);
        _pumpQueue();
      });
    }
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
    for (final task in _queue) {
      if (!task.completer.isCompleted) {
        task.completer.complete(null);
      }
    }
    _queue.clear();
  }
}
