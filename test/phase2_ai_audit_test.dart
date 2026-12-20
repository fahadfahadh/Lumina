import 'package:flutter_test/flutter_test.dart';
import 'package:lumina_gallery/core/performance/ui_interaction_gate.dart';
import 'package:lumina_gallery/data/ai/face_onnx_engine.dart';
import 'package:lumina_gallery/data/lancedb/lancedb_repository.dart';

void main() {
  group('FaceOnnxEngine YuNet decode & NMS', () {
    test('decodes stride-32 detection and clamps within inputW x inputH', () {
      const inputW = 640;
      const inputH = 640;
      const cols = inputW ~/ 32; // 20
      const rows = inputH ~/ 32; // 20
      const count = rows * cols; // 400

      final cls = List<double>.filled(count, 0.0);
      final obj = List<double>.filled(count, 0.0);
      final bbox = List<double>.filled(count * 4, 0.0);

      // Strong detection centered near grid cell (r=5, c=10)
      const targetIdx = 5 * cols + 10;
      cls[targetIdx] = 0.90;
      obj[targetIdx] = 0.90;
      bbox[targetIdx * 4 + 0] = 0.5; // cx offset
      bbox[targetIdx * 4 + 1] = 0.5; // cy offset
      bbox[targetIdx * 4 + 2] = 1.1; // exp(1.1)*32 ~= 96.1
      bbox[targetIdx * 4 + 3] = 1.1;

      final boxes = FaceOnnxEngine.decodeYunetOutputs(
        {'cls_32': cls, 'obj_32': obj, 'bbox_32': bbox},
        scoreThreshold: 0.65,
        inputW: inputW,
        inputH: inputH,
      );

      expect(boxes.length, 1);
      final b = boxes.first;
      expect(b.score, closeTo(0.90, 1e-4));
      expect(b.x1, greaterThanOrEqualTo(0.0));
      expect(b.y1, greaterThanOrEqualTo(0.0));
      expect(b.x2, lessThanOrEqualTo(inputW.toDouble()));
      expect(b.y2, lessThanOrEqualTo(inputH.toDouble()));
      expect(b.width, greaterThan(80.0));
      expect(b.height, greaterThan(80.0));
    });

    test('NMS suppresses overlapping lower-score box and keeps distinct face', () {
      const a = FaceBox(100, 100, 200, 200, 0.95);
      const b = FaceBox(110, 105, 205, 205, 0.80); // high IoU with a
      const c = FaceBox(400, 100, 500, 200, 0.72); // separate face

      final kept = FaceOnnxEngine.applyNms([b, c, a], iouThreshold: 0.30);
      expect(kept.length, 2);
      expect(kept[0].score, 0.95);
      expect(kept[1].score, 0.72);
    });
  });

  group('Phase 2 models round-trip & helpers', () {
    test('PhotoInsightRecord serializes and deserializes cleanly', () {
      const original = PhotoInsightRecord(
        mediaId: 'img_42',
        ocrText: 'WiFi: Lumina5G',
        blurScore: 0.78,
        aestheticScore: 0.84,
        dominantColor: 0xFFFF9852,
        colorBucket: 'Warm',
        moodTag: 'Minimalist',
        autoTags: ['Minimalist', 'Warm', 'Travel'],
        isScreenshot: true,
        updatedAt: 1700000000,
      );

      final decoded = PhotoInsightRecord.fromJson(original.toJson());
      expect(decoded.mediaId, original.mediaId);
      expect(decoded.ocrText, original.ocrText);
      expect(decoded.blurScore, closeTo(original.blurScore, 1e-6));
      expect(decoded.aestheticScore, closeTo(original.aestheticScore, 1e-6));
      expect(decoded.dominantColor, original.dominantColor);
      expect(decoded.colorBucket, original.colorBucket);
      expect(decoded.moodTag, original.moodTag);
      expect(decoded.autoTags, original.autoTags);
      expect(decoded.isScreenshot, isTrue);
      expect(decoded.updatedAt, original.updatedAt);
    });

    test('PersonClusterRecord displayName and isNamed handle empty names', () {
      const unnamed = PersonClusterRecord(
        clusterId: 'person_1',
        personName: '   ',
        photoCount: 4,
        coverMediaId: 'm1',
        coverBboxX: 0.1,
        coverBboxY: 0.1,
        coverBboxW: 0.3,
        coverBboxH: 0.3,
        mediaIds: ['m1'],
      );
      expect(unnamed.isNamed, isFalse);
      expect(unnamed.displayName, 'Unnamed');

      const named = PersonClusterRecord(
        clusterId: 'person_2',
        personName: 'Alex',
        photoCount: 7,
        coverMediaId: 'm2',
        coverBboxX: 0.2,
        coverBboxY: 0.2,
        coverBboxW: 0.3,
        coverBboxH: 0.3,
        mediaIds: ['m2'],
      );
      expect(named.isNamed, isTrue);
      expect(named.displayName, 'Alex');
    });
  });

  group('UiInteractionGate', () {
    test('reports busy while scrolling and clears after cooldown', () async {
      final gate = UiInteractionGate.instance;
      gate.setScrolling(true);
      expect(gate.isUserScrolling, isTrue);
      expect(gate.isBusy(cooldown: const Duration(milliseconds: 50)), isTrue);

      gate.setScrolling(false);
      expect(gate.isUserScrolling, isFalse);
      expect(gate.isBusy(cooldown: const Duration(milliseconds: 100)), isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(gate.isBusy(cooldown: const Duration(milliseconds: 100)), isFalse);
    });
  });
}
