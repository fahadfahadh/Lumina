import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../core/performance/ui_interaction_gate.dart';
import '../data/lancedb/lancedb_repository.dart';
import 'app_providers.dart';
import 'gallery_notifier.dart';
import 'insights_notifier.dart';

class PeopleState {
  final List<PersonClusterRecord> people;
  final bool isScanning;
  final int scanned;
  final int total;
  final String? error;

  const PeopleState({
    this.people = const [],
    this.isScanning = false,
    this.scanned = 0,
    this.total = 0,
    this.error,
  });

  PeopleState copyWith({
    List<PersonClusterRecord>? people,
    bool? isScanning,
    int? scanned,
    int? total,
    String? error,
  }) {
    return PeopleState(
      people: people ?? this.people,
      isScanning: isScanning ?? this.isScanning,
      scanned: scanned ?? this.scanned,
      total: total ?? this.total,
      error: error,
    );
  }
}

class PeopleNotifier extends Notifier<PeopleState> {
  final Set<String> _scannedMediaIds = {};
  bool _running = false;

  @override
  PeopleState build() => const PeopleState();

  Future<void> loadPeople() async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return;
    try {
      final list = await repo.listPeople();
      for (final p in list) {
        _scannedMediaIds.addAll(p.mediaIds);
      }
      state = state.copyWith(people: list, error: null);
    } catch (e) {
      debugPrint('Lumina loadPeople error: $e');
    }
  }

  /// Scans library (prioritizing portraits/group photos) with YuNet + SFace INT8.
  Future<void> scanLibraryForFaces({
    bool onlyUnscanned = true,
    bool scanAllPhotos = false,
  }) async {
    if (_running) return;
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return;

    final gallery = ref.read(galleryProvider);
    final insights = ref.read(insightsProvider);
    final candidates = <AssetEntity>[];

    for (final asset in gallery.allAssets) {
      if (onlyUnscanned && _scannedMediaIds.contains(asset.id)) continue;
      final rec = gallery.indexedById[asset.id];
      final ins = insights.forMedia(asset.id);
      if (scanAllPhotos ||
          rec?.smartFolderId == 'single_photo' ||
          rec?.smartFolderId == 'group_photos' ||
          (ins != null && !ins.isScreenshot)) {
        candidates.add(asset);
      }
    }

    if (candidates.isEmpty) {
      await loadPeople();
      return;
    }

    _running = true;
    state = state.copyWith(
      isScanning: true,
      scanned: 0,
      total: candidates.length,
      error: null,
    );

    try {
      final faceEngine = ref.read(faceEngineProvider);
      await faceEngine.ensureInitialized();

      final pendingFaces = <FaceDetectionRecord>[];
      var processed = 0;

      for (final asset in candidates) {
        await UiInteractionGate.instance.yieldIfBusy();
        try {
          final bytes = await asset.thumbnailDataWithSize(
            const ThumbnailSize.square(480),
            format: ThumbnailFormat.jpeg,
            quality: 86,
          );
          if (bytes != null && bytes.isNotEmpty) {
            final detected = await faceEngine.detectAndEmbedFaces(bytes);
            for (var i = 0; i < detected.length; i++) {
              final f = detected[i];
              pendingFaces.add(
                FaceDetectionRecord(
                  faceId: '${asset.id}_$i',
                  mediaId: asset.id,
                  bboxX: f.bboxX,
                  bboxY: f.bboxY,
                  bboxW: f.bboxW,
                  bboxH: f.bboxH,
                  confidence: f.confidence,
                  vector: f.embedding128,
                ),
              );
            }
          }
          _scannedMediaIds.add(asset.id);
        } catch (e) {
          debugPrint('Face scan skipped for ${asset.id}: $e');
        }

        processed++;
        if (pendingFaces.length >= 24) {
          await repo.upsertFaces(pendingFaces);
          pendingFaces.clear();
        }
        if (processed % 6 == 0 || processed == candidates.length) {
          state = state.copyWith(scanned: processed);
        }
        await Future<void>.delayed(const Duration(milliseconds: 12));
      }

      if (pendingFaces.isNotEmpty) {
        await repo.upsertFaces(pendingFaces);
        pendingFaces.clear();
      }

      await repo.clusterFaces(threshold: 0.42);
      final updatedPeople = await repo.listPeople();
      state = state.copyWith(
        people: updatedPeople,
        isScanning: false,
        scanned: candidates.length,
        total: candidates.length,
      );
    } catch (e) {
      state = state.copyWith(isScanning: false, error: e.toString());
    } finally {
      _running = false;
    }
  }

  Future<void> renamePerson(String clusterId, String newName) async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return;
    await repo.renamePerson(clusterId: clusterId, newName: newName.trim());
    await loadPeople();
  }

  Future<void> mergePeople(String sourceId, String targetId) async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen || sourceId == targetId) return;
    await repo.mergePeople(
      sourceClusterId: sourceId,
      targetClusterId: targetId,
    );
    await loadPeople();
  }
}

final peopleProvider = NotifierProvider<PeopleNotifier, PeopleState>(
  PeopleNotifier.new,
);
