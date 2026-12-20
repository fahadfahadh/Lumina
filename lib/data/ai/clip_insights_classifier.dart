import 'dart:typed_data';
import '../clip/clip_onnx_engine.dart';
import '../lancedb/lancedb_repository.dart';

class ClipInsightResult {
  final double aestheticScore;
  final String moodTag;
  final List<String> autoTags;
  final bool isScreenshot;
  final bool likelyHasPerson;

  const ClipInsightResult({
    required this.aestheticScore,
    required this.moodTag,
    required this.autoTags,
    required this.isScreenshot,
    required this.likelyHasPerson,
  });
}

/// Zero-extra-model semantic classifier running pure dot products over existing CLIP 512-D embeddings.
class ClipInsightsClassifier {
  final ClipOnnxEngine _clip;
  Future<void>? _initFuture;

  Float32List? _aestheticPos;
  Float32List? _aestheticNeg;
  Float32List? _screenshotAnchor;
  Float32List? _personAnchor;
  final Map<String, Float32List> _moodAnchors = {};

  static const Map<String, String> moodPrompts = {
    'Minimalist': 'a clean minimalist simple aesthetic photo with negative space',
    'Warm': 'a warm golden hour sunset cozy orange glow photograph',
    'Neon Night': 'a vibrant neon night city lights cyberpunk evening photograph',
    'Vintage': 'a retro vintage film grain nostalgic aesthetic photograph',
    'Food': 'a delicious plate of food meal dessert coffee restaurant photo',
    'Pets': 'a cute pet dog cat puppy kitten animal photograph',
    'Travel': 'a travel vacation landmark mountain beach adventure photo',
    'Architecture': 'modern architecture building skyline bridge interior design photo',
    'Nature': 'lush green nature trees flowers forest river lake landscape',
    'Night': 'a dark night sky stars moon night photography scene',
  };

  ClipInsightsClassifier(this._clip);

  Future<void> ensureInitialized() {
    _initFuture ??= _init();
    return _initFuture!;
  }

  Future<void> _init() async {
    try {
      _aestheticPos = await _clip.encodeText(
        'an award winning crisp sharp beautifully composed professional photograph',
      );
      _aestheticNeg = await _clip.encodeText(
        'a blurry out of focus noisy dark messy low quality bad photo',
      );
      _screenshotAnchor = await _clip.encodeText(
        'a phone screenshot app interface text chat receipt invoice document page',
      );
      _personAnchor = await _clip.encodeText(
        'a clear photo of a human face portrait selfie person people smiling',
      );

      for (final entry in moodPrompts.entries) {
        _moodAnchors[entry.key] = await _clip.encodeText(entry.value);
      }
    } catch (_) {
      _initFuture = null;
      rethrow;
    }
  }

  static double _dot(Float32List a, Float32List b) {
    var s = 0.0;
    final len = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      s += a[i] * b[i];
    }
    return s;
  }

  ClipInsightResult classify({
    required Float32List imageVec,
    required ImageVisualMetrics? metrics,
    String? smartFolderId,
  }) {
    final posSim = _aestheticPos != null ? _dot(imageVec, _aestheticPos!) : 0.2;
    final negSim = _aestheticNeg != null ? _dot(imageVec, _aestheticNeg!) : 0.2;
    final clipAesthetic = ((posSim - negSim + 0.14) / 0.28).clamp(0.0, 1.0);

    final blurScore = metrics?.blurScore ?? 0.55;
    final brightness = metrics?.brightness ?? 0.5;
    final exposureScore = (1.0 - ((brightness - 0.5).abs() * 1.9)).clamp(0.0, 1.0);
    final combinedAesthetic =
        (clipAesthetic * 0.45 + blurScore * 0.40 + exposureScore * 0.15)
            .clamp(0.0, 1.0);

    final shotSim =
        _screenshotAnchor != null ? _dot(imageVec, _screenshotAnchor!) : 0.0;
    final isScreenshot =
        shotSim > 0.26 || smartFolderId == 'documents';

    final personSim =
        _personAnchor != null ? _dot(imageVec, _personAnchor!) : 0.0;
    final likelyHasPerson = personSim > 0.22 ||
        smartFolderId == 'single_photo' ||
        smartFolderId == 'group_photos';

    final scoredMoods = <(String, double)>[];
    for (final entry in _moodAnchors.entries) {
      scoredMoods.add((entry.key, _dot(imageVec, entry.value)));
    }
    scoredMoods.sort((a, b) => b.$2.compareTo(a.$2));

    final moodTag = scoredMoods.isNotEmpty ? scoredMoods.first.$1 : 'Nature';
    final autoTags = scoredMoods
        .where((e) => e.$2 >= 0.19)
        .take(3)
        .map((e) => e.$1)
        .toList(growable: false);

    return ClipInsightResult(
      aestheticScore: combinedAesthetic,
      moodTag: moodTag,
      autoTags: autoTags.isEmpty ? [moodTag] : autoTags,
      isScreenshot: isScreenshot,
      likelyHasPerson: likelyHasPerson,
    );
  }
}
