import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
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
    } finally {
      await repo.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  });
}
