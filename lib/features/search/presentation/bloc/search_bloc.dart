import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/datasources/objectbox_search_datasource.dart';
import '../../../../objectbox/indexed_photo.dart';

// ── Events ────────────────────────────────────────────────────────────────

abstract class SearchEvent extends Equatable {
  @override List<Object?> get props => [];
}

class SearchQueryChanged extends SearchEvent {
  final String query;
  SearchQueryChanged(this.query);
  @override List<Object?> get props => [query];
}

class SearchCleared extends SearchEvent {}

// ── States ────────────────────────────────────────────────────────────────

abstract class SearchState extends Equatable {
  @override List<Object?> get props => [];
}

class SearchInitial extends SearchState {}
class SearchLoading extends SearchState {}
class SearchResults extends SearchState {
  final List<IndexedPhoto> photos;
  final String query;
  SearchResults({required this.photos, required this.query});
  @override List<Object?> get props => [photos, query];
}
class SearchEmpty extends SearchState {
  final String query;
  SearchEmpty(this.query);
  @override List<Object?> get props => [query];
}
class SearchError extends SearchState {
  final String message;
  SearchError(this.message);
  @override List<Object?> get props => [message];
}

// ── BLoC ──────────────────────────────────────────────────────────────────

class SearchBloc extends Bloc<SearchEvent, SearchState> {
  final ObjectBoxSearchDatasource _datasource;

  SearchBloc(this._datasource) : super(SearchInitial()) {
    on<SearchQueryChanged>(
      _onQueryChanged,
      transformer: _debounce(const Duration(milliseconds: 350)),
    );
    on<SearchCleared>((_, emit) => emit(SearchInitial()));
  }

  Future<void> _onQueryChanged(
      SearchQueryChanged event, Emitter<SearchState> emit) async {
    final q = event.query.trim();
    if (q.isEmpty) {
      emit(SearchInitial());
      return;
    }

    emit(SearchLoading());
    try {
      final results = await _datasource.search(q);
      if (results.isEmpty) {
        emit(SearchEmpty(q));
      } else {
        emit(SearchResults(photos: results, query: q));
      }
    } catch (e) {
      emit(SearchError('Search failed: $e'));
    }
  }

  /// Returns a debounce transformer for event streams.
  EventTransformer<SearchQueryChanged> _debounce(Duration duration) {
    return (events, mapper) => events
        .distinct((a, b) => a.query == b.query)
        .asyncExpand((event) async* {
          await Future.delayed(duration);
          yield event;
        })
        .asyncExpand(mapper);
  }
}
