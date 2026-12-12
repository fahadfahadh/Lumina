import 'package:flutter/services.dart';

enum WallpaperTarget {
  home('home', 'Home Screen'),
  lock('lock', 'Lock Screen'),
  both('both', 'Home & Lock Screen');

  final String wireValue;
  final String label;
  const WallpaperTarget(this.wireValue, this.label);
}

class WallpaperService {
  static const _channel = MethodChannel('com.lumina.gallery/system');

  Future<bool> setWallpaper({
    required String filePath,
    required WallpaperTarget target,
  }) async {
    final ok = await _channel.invokeMethod<bool>('setWallpaper', {
      'path': filePath,
      'target': target.wireValue,
    });
    return ok ?? false;
  }
}
