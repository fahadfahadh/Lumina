import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'app_providers.dart';
import 'gallery_notifier.dart';

class SearchResultItem {
  final AssetEntity asset;
  final double similarity;
  final String smartFolderId;

  const SearchResultItem({
    required this.asset,
    required this.similarity,
    required this.smartFolderId,
  });
}

class SemanticSearchState {
  final String query;
  final String? folderFilterId;
  final bool isSearching;
  final List<SearchResultItem> results;
  final String? error;

  const SemanticSearchState({
    this.query = '',
    this.folderFilterId,
    this.isSearching = false,
    this.results = const [],
    this.error,
  });

  SemanticSearchState copyWith({
    String? query,
    String? folderFilterId,
    bool clearFolderFilter = false,
    bool? isSearching,
    List<SearchResultItem>? results,
    String? error,
  }) {
    return SemanticSearchState(
      query: query ?? this.query,
      folderFilterId:
          clearFolderFilter ? null : (folderFilterId ?? this.folderFilterId),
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
    state = state.copyWith(query: query, error: null);
    _debounce?.cancel();

    final trimmed = query.trim();
    if (trimmed.isEmpty) {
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
    final trimmed = state.query.trim();
    if (trimmed.isNotEmpty) {
      _executeSearch(trimmed);
    }
  }

  Future<void> runImmediate(String query) async {
    _debounce?.cancel();
    state = state.copyWith(query: query, error: null);
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(isSearching: false, results: const []);
      return;
    }
    await _executeSearch(trimmed);
  }

  Future<void> _executeSearch(String query) async {
    final token = ++_seq;
    state = state.copyWith(isSearching: true, error: null);

    try {
      final clip = ref.read(clipEngineProvider);
      final repo = ref.read(lanceDbRepoProvider);
      if (!repo.isOpen) {
        state = state.copyWith(isSearching: false, results: const []);
        return;
      }

      final qVec = await clip.encodeText(query);
      if (token != _seq) return;

      final folderFilter = state.folderFilterId;
      final filterSql = folderFilter != null
          ? "smart_folder_id = '${folderFilter.replaceAll("'", "''")}'"
          : null;

      final hits = await repo.vectorSearch(
        queryVector: qVec,
        limit: 120,
        filterSql: filterSql,
      );
      if (token != _seq) return;

      final assetById = ref.read(galleryProvider).assetById;
      final items = <SearchResultItem>[];
      for (final hit in hits) {
        if (hit.similarity < _minCosineSimilarity) continue;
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

      state = state.copyWith(isSearching: false, results: items);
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
