import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lumina_gallery/data/clip/clip_image_preprocessor.dart';
import 'package:lumina_gallery/data/lancedb/lancedb_repository.dart';

Float32List _unitAxis(int axis) {
  final v = Float32List(LanceDbRepository.embeddingDim);
  v[axis] = 1.0;
  return v;
}

void main() {
  test('LanceDbRepository full zero-copy vector & smart-folder lifecycle', () async {
    final tempDir = Directory.systemTemp.createTempSync('lumina_dart_ldb_');
    final repo = LanceDbRepository();

    try {
      await repo.open(tempDir.path);
      expect(repo.isOpen, isTrue);

      // 1. Seed 2 smart folders
      await repo.upsertSmartFolders([
        SmartFolderRecord(
          folderId: 'documents',
          name: 'Documents',
          prompt: 'a photo of a document',
          iconName: 'description',
          colorHex: 0xFFE8C58E,
          isSystem: true,
          sortOrder: 0,
          vector: _unitAxis(0),
        ),
        SmartFolderRecord(
          folderId: 'scenery',
          name: 'Scenery',
          prompt: 'a photo of nature',
          iconName: 'landscape',
          colorHex: 0xFF7AD7F0,
          isSystem: true,
          sortOrder: 1,
          vector: _unitAxis(1),
        ),
      ]);

      // 2. Upsert 3 photos (m1 on axis 0, m2 on axis 5, m3 on axis 5 manual locked)
      await repo.upsertPhotos([
        PhotoUpsertEntry(
          mediaId: 'm1',
          title: 'invoice.jpg',
          albumName: 'Documents',
          width: 1200,
          height: 1600,
          createdAt: 1000,
          modifiedAt: 1000,
          smartFolderId: 'documents',
          smartScore: 1.0,
          isManualFolder: false,
          isFavorite: false,
          vector: _unitAxis(0),
        ),
        PhotoUpsertEntry(
          mediaId: 'm2',
          title: 'cat.jpg',
          albumName: 'Camera',
          width: 1080,
          height: 1080,
          createdAt: 2000,
          modifiedAt: 2000,
          smartFolderId: 'scenery',
          smartScore: 0.12,
          isManualFolder: false,
          isFavorite: true,
          vector: _unitAxis(5),
        ),
        PhotoUpsertEntry(
          mediaId: 'm3',
          title: 'pinned_cat.jpg',
          albumName: 'Camera',
          width: 1080,
          height: 1080,
          createdAt: 3000,
          modifiedAt: 3000,
          smartFolderId: 'documents',
          smartScore: 0.95,
          isManualFolder: true,
          isFavorite: false,
          vector: _unitAxis(5),
        ),
      ]);

      // 3. Cosine search
      final hits = await repo.vectorSearch(queryVector: _unitAxis(0), limit: 3);
      expect(hits, isNotEmpty);
      expect(hits.first.mediaId, 'm1');
      expect(hits.first.similarity, greaterThan(0.99));

      // 4. Add custom smart folder on axis 5 & reclassify
      await repo.upsertSmartFolders([
        SmartFolderRecord(
          folderId: 'pets',
          name: 'Pets',
          prompt: 'a photo of a cat',
          iconName: 'pets',
          colorHex: 0xFFF48FB1,
          isSystem: false,
          sortOrder: 2,
          vector: _unitAxis(5),
        ),
      ]);

      final reclass = await repo.reclassifyAllPhotos();
      expect(reclass.reclassified, 1);

      final snap = await repo.getIndexSnapshot();
      expect(snap.byMediaId['m2']?.smartFolderId, 'pets');
      expect(snap.byMediaId['m3']?.smartFolderId, 'documents'); // manual lock kept

      // 5. Find similar photos to m2 -> should return m3 (also axis 5)
      final similar = await repo.findSimilarToMedia(mediaId: 'm2', limit: 5);
      expect(similar.first.mediaId, 'm3');
      expect(similar.first.similarity, greaterThan(0.99));

      // 6. Toggle favorite & compact
      await repo.setFavorite(mediaId: 'm1', isFavorite: true);
      final snapAfterFav = await repo.getIndexSnapshot();
      expect(snapAfterFav.byMediaId['m1']?.isFavorite, isTrue);

      final compactedBytes = await repo.compact();
      expect(compactedBytes, greaterThan(0));

      // 7. Native Rust CLIP batch preprocessing over persistent worker isolate
      final sample = img.Image(width: 32, height: 48);
      img.fill(sample, color: img.ColorRgb8(255, 0, 128));
      final validPng = Uint8List.fromList(img.encodePng(sample));
      final corruptBytes = Uint8List.fromList('not an image'.codeUnits);

      final pre = await repo.preprocessClipBatch([validPng, corruptBytes]);
      expect(pre.validIndices, [0]);
      const planeLen = clipImageSize * clipImageSize;
      expect(pre.packedTensors.length, 3 * planeLen);

      final expectedR = (1.0 - clipMean[0]) / clipStd[0];
      final expectedG = (0.0 - clipMean[1]) / clipStd[1];
      final expectedB = (128.0 / 255.0 - clipMean[2]) / clipStd[2];
      expect(pre.packedTensors[0], closeTo(expectedR, 1e-4));
      expect(pre.packedTensors[planeLen], closeTo(expectedG, 1e-4));
      expect(pre.packedTensors[2 * planeLen], closeTo(expectedB, 1e-4));

      // 8. Phase 2: analyzeClipBatch + insights + OCR search + duplicates + faces
      final analyzed = await repo.analyzeClipBatch([validPng, corruptBytes]);
      expect(analyzed.validIndices, [0]);
      expect(analyzed.metricsByInputIndex[0], isNotNull);
      expect(analyzed.metricsByInputIndex[1], isNull);

      await repo.upsertPhotoInsights([
        PhotoInsightRecord(
          mediaId: 'm1',
          ocrText: 'WiFi Password Lumina2026 Total 450',
          blurScore: 0.88,
          aestheticScore: 0.72,
          dominantColor: 0xFFE8C58E,
          colorBucket: 'Warm',
          moodTag: 'Minimalist',
          autoTags: const ['Minimalist'],
          isScreenshot: true,
          updatedAt: 1000,
        ),
      ]);
      final ocrHits = await repo.searchOcr('wifi 450');
      expect(ocrHits.length, 1);
      expect(ocrHits.first.mediaId, 'm1');

      final dupes = await repo.findDuplicates(threshold: 0.95);
      expect(dupes.length, 1);
      expect(dupes.first.mediaIds.toSet(), {'m2', 'm3'});

      Float32List faceAxis(int axis) {
        final v = Float32List(LanceDbRepository.faceEmbeddingDim);
        v[axis] = 1.0;
        return v;
      }

      await repo.upsertFaces([
        FaceDetectionRecord(
          faceId: 'f1',
          mediaId: 'm1',
          bboxX: 0.1,
          bboxY: 0.1,
          bboxW: 0.3,
          bboxH: 0.3,
          confidence: 0.95,
          vector: faceAxis(0),
        ),
        FaceDetectionRecord(
          faceId: 'f2',
          mediaId: 'm2',
          bboxX: 0.2,
          bboxY: 0.2,
          bboxW: 0.3,
          bboxH: 0.3,
          confidence: 0.91,
          vector: faceAxis(0),
        ),
        FaceDetectionRecord(
          faceId: 'f3',
          mediaId: 'm3',
          bboxX: 0.2,
          bboxY: 0.2,
          bboxW: 0.3,
          bboxH: 0.3,
          confidence: 0.92,
          vector: faceAxis(4),
        ),
      ]);
      final cl = await repo.clusterFaces(threshold: 0.45);
      expect(cl.clusters, 2);
      final ppl = await repo.listPeople();
      expect(ppl.length, 2);
      await repo.renamePerson(clusterId: ppl[0].clusterId, newName: 'Alex');
      await repo.mergePeople(
        sourceClusterId: ppl[1].clusterId,
        targetClusterId: ppl[0].clusterId,
      );
      final pplAfter = await repo.listPeople();
      expect(pplAfter.length, 1);
      expect(pplAfter.first.personName, 'Alex');
      expect(pplAfter.first.photoCount, 3);
    } finally {
      await repo.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  });
}
