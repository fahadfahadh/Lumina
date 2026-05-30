import '../../../../objectbox/indexed_photo.dart';
import '../../../../main.dart';
import '../../../indexing/data/datasources/tflite_embedding_datasource.dart';

// ignore: depend_on_referenced_packages
import '../../../../objectbox.g.dart';

/// Performs hybrid semantic + keyword nearest-neighbor vector search.
///
/// ## Search Strategy (layered for maximum accuracy):
///
/// 1. **Vector search** — HNSW nearest-neighbor on 512-D CLIP embeddings.
///    Handles: "red balls", "sunset", "person", "dog", "document", etc.
///
/// 2. **Keyword boosting** — Results from keyword search on filePath, fileName,
///    albumName, and ocrText get a score boost and float to the top.
///    Handles: filenames like "IMG_1234", person names in OCR, album names.
///
/// 3. **Pure keyword fallback** — If models are not loaded (during first-run
///    or error), falls back to keyword-only search.
class ObjectBoxSearchDatasource {
  final TfliteEmbeddingDatasource _embedding;
  final int maxResults;

  /// Score boost added to photos that also match keyword search.
  /// Higher = keyword matches rank above pure semantic matches.
  static const double _keywordBoost = 0.15;

  ObjectBoxSearchDatasource(this._embedding, {this.maxResults = 50});

  /// Embeds [query] with real CLIP BPE + runs vector HNSW search,
  /// then merges with keyword search for maximum accuracy.
  Future<List<IndexedPhoto>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];

    // Get keyword matching IDs first (fast, O(n) scan)
    final keywordIds = _keywordMatchIds(trimmed);

    // Try semantic vector search
    List<double>? queryVec;
    try {
      queryVec = await _embedding.embedText(trimmed);
    } catch (_) {
      // fall through to keyword-only
    }

    if (queryVec == null || _isZeroVector(queryVec)) {
      // Models not loaded — keyword-only fallback
      return _keywordOnlySearch(trimmed);
    }

    // HNSW nearest-neighbor query
    final box = globalStore.photoBox;
    final vectorResults = box
        .query(
          IndexedPhoto_.embedding.nearestNeighborsF32(queryVec, maxResults),
        )
        .build()
        .find();

    // Hybrid merge: boost photos that appear in keyword results
    final scored = <_ScoredPhoto>[];
    for (int i = 0; i < vectorResults.length; i++) {
      final photo = vectorResults[i];
      // Vector rank score: best = 1.0, worst approaches 0
      final rankScore = 1.0 - (i / vectorResults.length);
      final boost = keywordIds.contains(photo.id) ? _keywordBoost : 0.0;
      scored.add(_ScoredPhoto(photo, rankScore + boost));
    }

    // Add keyword-only hits that the vector search missed
    for (final id in keywordIds) {
      if (!scored.any((s) => s.photo.id == id)) {
        final photo = box.get(id);
        if (photo != null) {
          scored.add(_ScoredPhoto(photo, _keywordBoost));
        }
      }
    }

    // Sort by combined score descending
    scored.sort((a, b) => b.score.compareTo(a.score));

    return scored.take(maxResults).map((s) => s.photo).toList();
  }

  // ── Keyword Search Helpers ─────────────────────────────────────────────

  /// Returns a Set of ObjectBox IDs that match the query as a keyword.
  Set<int> _keywordMatchIds(String query) {
    final lower = query.toLowerCase();
    final box = globalStore.photoBox;

    final condition = IndexedPhoto_.ocrText.contains(lower, caseSensitive: false)
        .or(IndexedPhoto_.filePath.contains(lower, caseSensitive: false))
        .or(IndexedPhoto_.fileName.contains(lower, caseSensitive: false))
        .or(IndexedPhoto_.albumName.contains(lower, caseSensitive: false));

    return box
        .query(condition)
        .build()
        .find()
        .map((p) => p.id)
        .toSet();
  }

  /// Full keyword-only search (used when ML models are unavailable).
  List<IndexedPhoto> _keywordOnlySearch(String query) {
    final lower = query.toLowerCase();
    final box = globalStore.photoBox;

    return box
        .query(
          IndexedPhoto_.ocrText.contains(lower, caseSensitive: false)
              .or(IndexedPhoto_.filePath.contains(lower, caseSensitive: false))
              .or(IndexedPhoto_.fileName.contains(lower, caseSensitive: false))
              .or(IndexedPhoto_.albumName.contains(lower, caseSensitive: false)),
        )
        .build()
        .find();
  }

  /// Returns true if the vector is all zeros (i.e., model failed to embed).
  bool _isZeroVector(List<double> v) {
    double sum = 0;
    for (final x in v) sum += x.abs();
    return sum < 1e-6;
  }
}

class _ScoredPhoto {
  final IndexedPhoto photo;
  final double score;
  _ScoredPhoto(this.photo, this.score);
}
