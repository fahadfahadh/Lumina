import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/lancedb/lancedb_repository.dart';
import 'app_providers.dart';
import 'gallery_notifier.dart';

class SmartFolderPreset {
  final String folderId;
  final String name;
  final String prompt;
  final String iconName;
  final int colorHex;
  final int sortOrder;

  const SmartFolderPreset({
    required this.folderId,
    required this.name,
    required this.prompt,
    required this.iconName,
    required this.colorHex,
    required this.sortOrder,
  });
}

const List<SmartFolderPreset> defaultSmartFolderPresets = [
  SmartFolderPreset(
    folderId: 'documents',
    name: 'Documents',
    prompt:
        'a photo of a document, printed text page, paper receipt, invoice, book page, handwritten notes, id card, or screenshot of text',
    iconName: 'description',
    colorHex: 0xFFE8C58E,
    sortOrder: 0,
  ),
  SmartFolderPreset(
    folderId: 'group_photos',
    name: 'Group Photos',
    prompt:
        'a group photo of multiple people, friends, family gathering, team posing together',
    iconName: 'groups',
    colorHex: 0xFF9B8CFF,
    sortOrder: 1,
  ),
  SmartFolderPreset(
    folderId: 'single_photo',
    name: 'Single Photo',
    prompt:
        'a single portrait photo of one person, solo selfie, headshot of an individual',
    iconName: 'person',
    colorHex: 0xFFF48FB1,
    sortOrder: 2,
  ),
  SmartFolderPreset(
    folderId: 'scenery',
    name: 'Scenery',
    prompt:
        'a scenic landscape photo of nature, mountains, beach, sunset, forest, sky, outdoor travel view',
    iconName: 'landscape',
    colorHex: 0xFF7AD7F0,
    sortOrder: 3,
  ),
  SmartFolderPreset(
    folderId: 'wallpapers',
    name: 'Wallpapers',
    prompt:
        'an aesthetic artistic wallpaper background, abstract art, vibrant high contrast visual graphic illustration',
    iconName: 'auto_awesome',
    colorHex: 0xFF3FD99B,
    sortOrder: 4,
  ),
];

class SmartFoldersState {
  final List<SmartFolderRecord> folders;
  final Map<String, SmartFolderRecord> byId;
  final bool isLoading;
  final bool isFormatting;
  final String? lastFormatSummary;
  final String? error;

  const SmartFoldersState({
    this.folders = const [],
    this.byId = const {},
    this.isLoading = false,
    this.isFormatting = false,
    this.lastFormatSummary,
    this.error,
  });

  SmartFolderRecord? findById(String id) => byId[id];

  static Map<String, SmartFolderRecord> buildIndex(
    List<SmartFolderRecord> folders,
  ) =>
      {for (final f in folders) f.folderId: f};

  SmartFoldersState copyWith({
    List<SmartFolderRecord>? folders,
    Map<String, SmartFolderRecord>? byId,
    bool? isLoading,
    bool? isFormatting,
    String? lastFormatSummary,
    String? error,
  }) {
    final nextFolders = folders ?? this.folders;
    return SmartFoldersState(
      folders: nextFolders,
      byId: byId ?? (folders != null ? buildIndex(nextFolders) : this.byId),
      isLoading: isLoading ?? this.isLoading,
      isFormatting: isFormatting ?? this.isFormatting,
      lastFormatSummary: lastFormatSummary ?? this.lastFormatSummary,
      error: error,
    );
  }
}

class SmartFoldersNotifier extends Notifier<SmartFoldersState> {
  Future<void>? _initFuture;

  @override
  SmartFoldersState build() => const SmartFoldersState();

  /// Fast startup read from LanceDB without initializing ONNX models.
  Future<void> loadExistingFoldersFast() async {
    try {
      final repo = ref.read(lanceDbRepoProvider);
      if (!repo.isOpen) return;
      final existing = await repo.listSmartFolders();
      if (existing.isNotEmpty) {
        state = state.copyWith(folders: existing, isLoading: false);
      }
    } catch (_) {}
  }

  Future<void> ensureInitialized() {
    _initFuture ??= _initInternal();
    return _initFuture!;
  }

  Future<void> _initInternal() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final repo = ref.read(lanceDbRepoProvider);
      final existing = await repo.listSmartFolders();
      final existingIds = existing.map((f) => f.folderId).toSet();

      final missing = defaultSmartFolderPresets
          .where((p) => !existingIds.contains(p.folderId))
          .toList(growable: false);

      if (missing.isNotEmpty) {
        final clip = ref.read(clipEngineProvider);
        final toSeed = <SmartFolderRecord>[];
        for (final preset in missing) {
          final vec = await clip.encodeText(preset.prompt);
          toSeed.add(
            SmartFolderRecord(
              folderId: preset.folderId,
              name: preset.name,
              prompt: preset.prompt,
              iconName: preset.iconName,
              colorHex: preset.colorHex,
              isSystem: true,
              sortOrder: preset.sortOrder,
              vector: vec,
            ),
          );
        }
        await repo.upsertSmartFolders(toSeed);
      }

      final folders = await repo.listSmartFolders();
      state = state.copyWith(folders: folders, isLoading: false);
    } catch (e) {
      _initFuture = null;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Classifies a normalized 512-D image vector against active smart folders in memory.
  (String folderId, double score) classifyVector(Float32List imageVec) {
    final folders = state.folders;
    if (folders.isEmpty) return ('scenery', 0.0);

    var bestId = folders.first.folderId;
    var bestScore = -1.0;

    for (final folder in folders) {
      final fVec = folder.vector;
      var dot = 0.0;
      final len = imageVec.length < fVec.length ? imageVec.length : fVec.length;
      for (var i = 0; i < len; i++) {
        dot += imageVec[i] * fVec[i];
      }
      if (dot > bestScore) {
        bestScore = dot;
        bestId = folder.folderId;
      }
    }
    return (bestId, bestScore);
  }

  Future<SmartFolderRecord> createCustomFolder({
    required String name,
    String? customHint,
    required String iconName,
    required int colorHex,
  }) async {
    await ensureInitialized();
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Folder name cannot be empty');
    }

    final trimmedHint = customHint?.trim() ?? '';
    final prompt = trimmedHint.isNotEmpty
        ? 'a photo of $trimmedName, $trimmedHint'
        : 'a photo of $trimmedName, visual scene of $trimmedName';

    final slugBase = trimmedName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final folderId =
        'custom_${slugBase.isEmpty ? 'folder' : slugBase}_${DateTime.now().millisecondsSinceEpoch}';

    final clip = ref.read(clipEngineProvider);
    final vec = await clip.encodeText(prompt);

    final nextOrder = state.folders.isEmpty
        ? 0
        : state.folders.map((f) => f.sortOrder).reduce((a, b) => a > b ? a : b) + 1;

    final record = SmartFolderRecord(
      folderId: folderId,
      name: trimmedName,
      prompt: prompt,
      iconName: iconName,
      colorHex: colorHex,
      isSystem: false,
      sortOrder: nextOrder,
      vector: vec,
    );

    final repo = ref.read(lanceDbRepoProvider);
    await repo.upsertSmartFolders([record]);
    final updatedFolders = await repo.listSmartFolders();
    state = state.copyWith(folders: updatedFolders);

    await autoFormatAllPhotos();
    return record;
  }

  Future<void> deleteCustomFolder(String folderId) async {
    final target = state.findById(folderId);
    if (target == null || target.isSystem) return;

    final repo = ref.read(lanceDbRepoProvider);
    await repo.deleteSmartFolder(
      folderId: folderId,
      fallbackFolderId: 'scenery',
    );
    final updatedFolders = await repo.listSmartFolders();
    state = state.copyWith(folders: updatedFolders);
    await autoFormatAllPhotos();
  }

  /// Rearranges all non-manual photos virtually in LanceDB using stored 512-D embeddings.
  Future<ReclassifyResult> autoFormatAllPhotos() async {
    state = state.copyWith(isFormatting: true, error: null);
    try {
      final repo = ref.read(lanceDbRepoProvider);
      final result = await repo.reclassifyAllPhotos();
      await ref.read(galleryProvider.notifier).refreshIndexSnapshot();
      state = state.copyWith(
        isFormatting: false,
        lastFormatSummary:
            'Arranged ${result.reclassified} of ${result.totalNonManual} AI-managed photos',
      );
      return result;
    } catch (e) {
      state = state.copyWith(isFormatting: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> movePhotosToFolder(
    List<String> mediaIds,
    String folderId, {
    bool isManual = true,
  }) async {
    if (mediaIds.isEmpty) return;
    final repo = ref.read(lanceDbRepoProvider);
    await repo.setPhotoFolder(
      mediaIds: mediaIds,
      folderId: folderId,
      isManual: isManual,
    );
    ref.read(galleryProvider.notifier).updatePhotoFoldersInMemory(
          mediaIds,
          folderId,
          isManual: isManual,
        );
  }
}

final smartFoldersProvider =
    NotifierProvider<SmartFoldersNotifier, SmartFoldersState>(
  SmartFoldersNotifier.new,
);
