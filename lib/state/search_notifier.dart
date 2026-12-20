import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'app_providers.dart';
import 'gallery_notifier.dart';
import 'insights_notifier.dart';
import 'people_notifier.dart';

enum DateRangeFilter {
  any('Any time'),
  last7Days('7d'),
  last30Days('30d'),
  thisYear('This year');

  final String label;
  const DateRangeFilter(this.label);
}

class SearchResultItem {
  final AssetEntity asset;
  final double similarity;
  final String smartFolderId;
  final String? ocrSnippet;
  final bool isOcrMatch;

  const SearchResultItem({
    required this.asset,
    required this.similarity,
    required this.smartFolderId,
    this.ocrSnippet,
    this.isOcrMatch = false,
  });
}

class SemanticSearchState {
  final String query;
  final String? folderFilterId;
  final DateRangeFilter dateFilter;
  final String? colorBucketFilter;
  final String? moodOrTagFilter;
  final String? personClusterFilter;
  final AssetEntity? visualQueryAsset;
  final bool isSearching;
  final List<SearchResultItem> results;
  final String? error;

  const SemanticSearchState({
    this.query = '',
    this.folderFilterId,
    this.dateFilter = DateRangeFilter.any,
    this.colorBucketFilter,
    this.moodOrTagFilter,
    this.personClusterFilter,
    this.visualQueryAsset,
    this.isSearching = false,
    this.results = const [],
    this.error,
  });

  bool get hasAnyActiveCriteria =>
      query.trim().isNotEmpty ||
      folderFilterId != null ||
      dateFilter != DateRangeFilter.any ||
      colorBucketFilter != null ||
      moodOrTagFilter != null ||
      personClusterFilter != null ||
      visualQueryAsset != null;

  SemanticSearchState copyWith({
    String? query,
    String? folderFilterId,
    bool clearFolderFilter = false,
    DateRangeFilter? dateFilter,
    String? colorBucketFilter,
    bool clearColorFilter = false,
    String? moodOrTagFilter,
    bool clearMoodFilter = false,
    String? personClusterFilter,
    bool clearPersonFilter = false,
    AssetEntity? visualQueryAsset,
    bool clearVisualQuery = false,
    bool? isSearching,
    List<SearchResultItem>? results,
    String? error,
  }) {
    return SemanticSearchState(
      query: query ?? this.query,
      folderFilterId:
          clearFolderFilter ? null : (folderFilterId ?? this.folderFilterId),
      dateFilter: dateFilter ?? this.dateFilter,
      colorBucketFilter:
          clearColorFilter ? null : (colorBucketFilter ?? this.colorBucketFilter),
      moodOrTagFilter:
          clearMoodFilter ? null : (moodOrTagFilter ?? this.moodOrTagFilter),
      personClusterFilter: clearPersonFilter
          ? null
          : (personClusterFilter ?? this.personClusterFilter),
      visualQueryAsset:
          clearVisualQuery ? null : (visualQueryAsset ?? this.visualQueryAsset),
      isSearching: isSearching ?? this.isSearching,
      results: results ?? this.results,
      error: error,
    );
  }
}

class SemanticSearchNotifier extends Notifier<SemanticSearchState> {
  static const double _minCosineSimilarity = 0.16;
  Timer? _debounce;
  int _seq = 0;

  @override
  SemanticSearchState build() {
    ref.onDispose(() => _debounce?.cancel());
    return const SemanticSearchState();
  }

  void setQuery(String query) {
    state = state.copyWith(
      query: query,
      clearVisualQuery: true,
      error: null,
    );
    _debounce?.cancel();

    final trimmed = query.trim();
    if (trimmed.isEmpty && !state.hasAnyActiveCriteria) {
      _seq++;
      state = state.copyWith(isSearching: false, results: const []);
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 180), () {
      _executeSearch(trimmed);
    });
  }

  void setFolderFilter(String? folderId) {
    state = state.copyWith(
      folderFilterId: folderId,
      clearFolderFilter: folderId == null,
    );
    _rerun();
  }

  void setDateFilter(DateRangeFilter filter) {
    state = state.copyWith(dateFilter: filter);
    _rerun();
  }

  void setColorFilter(String? bucket) {
    state = state.copyWith(
      colorBucketFilter: bucket,
      clearColorFilter: bucket == null,
    );
    _rerun();
  }

  void setMoodFilter(String? mood) {
    state = state.copyWith(
      moodOrTagFilter: mood,
      clearMoodFilter: mood == null,
    );
    _rerun();
  }

  void setPersonFilter(String? clusterId) {
    state = state.copyWith(
      personClusterFilter: clusterId,
      clearPersonFilter: clusterId == null,
    );
    _rerun();
  }

  void clearVisualQuery() {
    state = state.copyWith(clearVisualQuery: true);
    _rerun();
  }

  void clearAllFilters() {
    _debounce?.cancel();
    _seq++;
    state = const SemanticSearchState();
  }

  Future<void> runImmediate(String query) async {
    _debounce?.cancel();
    state = state.copyWith(
      query: query,
      clearVisualQuery: true,
      error: null,
    );
    await _executeSearch(query.trim());
  }

  Future<void> searchByPhoto(AssetEntity asset) async {
    _debounce?.cancel();
    final token = ++_seq;
    state = state.copyWith(
      query: '',
      visualQueryAsset: asset,
      isSearching: true,
      error: null,
    );

    try {
      final repo = ref.read(lanceDbRepoProvider);
      if (!repo.isOpen) {
        state = state.copyWith(isSearching: false, results: const []);
        return;
      }

      final gallery = ref.read(galleryProvider);
      List<SearchResultItem> items;

      if (gallery.indexedById.containsKey(asset.id)) {
        final hits = await repo.findSimilarToMedia(mediaId: asset.id, limit: 60);
        if (token != _seq) return;
        items = hits
            .where((h) => gallery.assetById.containsKey(h.mediaId))
            .map(
              (h) => SearchResultItem(
                asset: gallery.assetById[h.mediaId]!,
                similarity: h.similarity,
                smartFolderId: h.smartFolderId,
              ),
            )
            .toList(growable: false);
      } else {
        final bytes = await asset.thumbnailDataWithSize(
          const ThumbnailSize.square(256),
          format: ThumbnailFormat.jpeg,
          quality: 82,
        );
        if (bytes == null || bytes.isEmpty || token != _seq) {
          state = state.copyWith(isSearching: false, results: const []);
          return;
        }
        final clip = ref.read(clipEngineProvider);
        final vec = await clip.encodeImageBytes(bytes);
        if (vec == null || token != _seq) {
          state = state.copyWith(isSearching: false, results: const []);
          return;
        }
        final hits = await repo.vectorSearch(queryVector: vec, limit: 60);
        if (token != _seq) return;
        items = hits
            .where((h) => gallery.assetById.containsKey(h.mediaId))
            .map(
              (h) => SearchResultItem(
                asset: gallery.assetById[h.mediaId]!,
                similarity: h.similarity,
                smartFolderId: h.smartFolderId,
              ),
            )
            .toList(growable: false);
      }

      final filtered = _applyClientFilters(items);
      state = state.copyWith(isSearching: false, results: filtered);
    } catch (e) {
      if (token != _seq) return;
      state = state.copyWith(isSearching: false, error: e.toString());
    }
  }

  void _rerun() {
    if (state.visualQueryAsset != null) {
      searchByPhoto(state.visualQueryAsset!);
      return;
    }
    if (!state.hasAnyActiveCriteria) {
      _seq++;
      state = state.copyWith(isSearching: false, results: const []);
      return;
    }
    _executeSearch(state.query.trim());
  }

  bool _passesFilters(AssetEntity asset, String smartFolderId) {
    final s = state;
    if (s.folderFilterId != null && smartFolderId != s.folderFilterId) {
      return false;
    }
    if (s.dateFilter != DateRangeFilter.any) {
      final now = DateTime.now();
      final cutoff = switch (s.dateFilter) {
        DateRangeFilter.last7Days => now.subtract(const Duration(days: 7)),
        DateRangeFilter.last30Days => now.subtract(const Duration(days: 30)),
        DateRangeFilter.thisYear => DateTime(now.year, 1, 1),
        DateRangeFilter.any => DateTime.fromMillisecondsSinceEpoch(0),
      };
      if (asset.createDateTime.isBefore(cutoff)) return false;
    }
    if (s.colorBucketFilter != null || s.moodOrTagFilter != null) {
      final ins = ref.read(insightsProvider).forMedia(asset.id);
      if (ins == null) return false;
      if (s.colorBucketFilter != null &&
          ins.colorBucket != s.colorBucketFilter) {
        return false;
      }
      if (s.moodOrTagFilter != null &&
          ins.moodTag != s.moodOrTagFilter &&
          !ins.autoTags.contains(s.moodOrTagFilter)) {
        return false;
      }
    }
    if (s.personClusterFilter != null) {
      final people = ref.read(peopleProvider).people;
      final person = people
          .where((p) => p.clusterId == s.personClusterFilter)
          .firstOrNull;
      if (person == null || !person.mediaIds.contains(asset.id)) {
        return false;
      }
    }
    return true;
  }

  List<SearchResultItem> _applyClientFilters(List<SearchResultItem> input) {
    return input
        .where((item) => _passesFilters(item.asset, item.smartFolderId))
        .toList(growable: false);
  }

  Future<void> _executeSearch(String query) async {
    final token = ++_seq;
    if (query.isEmpty && !state.hasAnyActiveCriteria) {
      state = state.copyWith(isSearching: false, results: const []);
      return;
    }

    state = state.copyWith(isSearching: true, error: null);

    try {
      final gallery = ref.read(galleryProvider);
      final assetById = gallery.assetById;
      final indexedById = gallery.indexedById;

      // Pure filter browse mode (no text query)
      if (query.isEmpty) {
        final items = <SearchResultItem>[];
        for (final asset in gallery.allAssets) {
          final folderId = indexedById[asset.id]?.smartFolderId ?? '';
          if (!_passesFilters(asset, folderId)) continue;
          final score =
              ref.read(insightsProvider).forMedia(asset.id)?.aestheticScore ??
                  0.85;
          items.add(
            SearchResultItem(
              asset: asset,
              similarity: score,
              smartFolderId: folderId,
            ),
          );
        }
        if (token != _seq) return;
        state = state.copyWith(isSearching: false, results: items);
        return;
      }

      final clip = ref.read(clipEngineProvider);
      final repo = ref.read(lanceDbRepoProvider);
      if (!repo.isOpen) {
        state = state.copyWith(isSearching: false, results: const []);
        return;
      }

      // Extract positive query string for OCR matching (strip -exclusions)
      final ocrQuery = query
          .split(RegExp(r'\s+'))
          .where((t) => !t.startsWith('-'))
          .join(' ')
          .trim();

      final ocrFuture = ocrQuery.length >= 2
          ? repo.searchOcr(ocrQuery, limit: 60)
          : Future.value(const []);

      final qVec = await clip.encodeCompositeQuery(query);
      if (token != _seq) return;

      final folderFilter = state.folderFilterId;
      final filterSql = folderFilter != null
          ? "smart_folder_id = '${folderFilter.replaceAll("'", "''")}'"
          : null;

      final vectorFuture = repo.vectorSearch(
        queryVector: qVec,
        limit: 120,
        filterSql: filterSql,
      );

      final hits = await vectorFuture;
      final ocrHits = await ocrFuture;
      if (token != _seq) return;

      final merged = <SearchResultItem>[];
      final seenIds = <String>{};

      // Exact OCR document/receipt matches come first!
      for (final ocr in ocrHits) {
        final asset = assetById[ocr.mediaId];
        if (asset == null) continue;
        final folderId = indexedById[ocr.mediaId]?.smartFolderId ?? 'documents';
        if (!_passesFilters(asset, folderId)) continue;
        seenIds.add(ocr.mediaId);
        merged.add(
          SearchResultItem(
            asset: asset,
            similarity: 0.99,
            smartFolderId: folderId,
            ocrSnippet: ocr.snippet,
            isOcrMatch: true,
          ),
        );
      }

      // Visual CLIP vector matches follow
      for (final hit in hits) {
        if (seenIds.contains(hit.mediaId)) continue;
        if (hit.similarity < _minCosineSimilarity) continue;
        final asset = assetById[hit.mediaId];
        if (asset == null) continue;
        if (!_passesFilters(asset, hit.smartFolderId)) continue;
        merged.add(
          SearchResultItem(
            asset: asset,
            similarity: hit.similarity,
            smartFolderId: hit.smartFolderId,
          ),
        );
      }

      state = state.copyWith(isSearching: false, results: merged);
    } catch (e) {
      if (token != _seq) return;
      state = state.copyWith(isSearching: false, error: e.toString());
    }
  }

  Future<List<SearchResultItem>> findSimilarPhotos(String mediaId) async {
    final repo = ref.read(lanceDbRepoProvider);
    if (!repo.isOpen) return const [];
    final hits = await repo.findSimilarToMedia(mediaId: mediaId, limit: 24);
    final assetById = ref.read(galleryProvider).assetById;
    final items = <SearchResultItem>[];
    for (final hit in hits) {
      final asset = assetById[hit.mediaId];
      if (asset == null) continue;
      items.add(
        SearchResultItem(
          asset: asset,
          similarity: hit.similarity,
          smartFolderId: hit.smartFolderId,
        ),
      );
    }
    return items;
  }
}

final searchProvider =
    NotifierProvider<SemanticSearchNotifier, SemanticSearchState>(
  SemanticSearchNotifier.new,
);
