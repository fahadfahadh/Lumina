import 'dart:convert';
import 'dart:typed_data';
import 'package:exif/exif.dart';

/// Extracts EXIF metadata from raw image bytes.
class ExifDatasource {
  /// Reads EXIF tags from [imageBytes] and returns a JSON-serialisable map.
  Future<Map<String, String>> extractExif(Uint8List imageBytes) async {
    try {
      final tags = await readExifFromBytes(imageBytes);
      final result = <String, String>{};

      for (final entry in tags.entries) {
        final val = entry.value.printable;
        if (val.isNotEmpty && val != 'None') {
          result[entry.key] = val;
        }
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  /// Serialises EXIF map to a compact JSON string for DB storage.
  String toJson(Map<String, String> tags) => jsonEncode(tags);

  /// Parses stored JSON back to a map for display.
  Map<String, dynamic> fromJson(String? json) {
    if (json == null || json.isEmpty) return {};
    try {
      return jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Extracts a human-readable subset for the EXIF info sheet.
  Map<String, String> toDisplayMap(Map<String, dynamic> raw) {
    final display = <String, String>{};
    final interesting = {
      'Image DateTime': 'Date Taken',
      'EXIF DateTimeOriginal': 'Date Original',
      'Image Make': 'Camera Brand',
      'Image Model': 'Camera Model',
      'EXIF ExposureTime': 'Exposure',
      'EXIF FNumber': 'Aperture',
      'EXIF ISOSpeedRatings': 'ISO',
      'EXIF FocalLength': 'Focal Length',
      'GPS GPSLatitude': 'Latitude',
      'GPS GPSLongitude': 'Longitude',
      'Image ImageWidth': 'Width',
      'Image ImageLength': 'Height',
    };
    for (final kv in interesting.entries) {
      if (raw.containsKey(kv.key)) {
        display[kv.value] = raw[kv.key].toString();
      }
    }
    return display;
  }
}
