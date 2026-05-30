import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../data/repositories/gallery_repository.dart';
import '../../domain/entities/photo_entity.dart';

// ── Events ────────────────────────────────────────────────────────────────

abstract class GalleryEvent extends Equatable {
  @override
  List<Object?> get props => [];
}

class GalleryInitialize extends GalleryEvent {}

class GalleryLoadMore extends GalleryEvent {}

class GalleryAlbumSelected extends GalleryEvent {
  final AssetPathEntity album;
  GalleryAlbumSelected(this.album);
  @override
  List<Object?> get props => [album.id];
}

// ── States ────────────────────────────────────────────────────────────────

abstract class GalleryState extends Equatable {
  @override
  List<Object?> get props => [];
}

class GalleryInitial extends GalleryState {}

class GalleryPermissionDenied extends GalleryState {}

class GalleryLoading extends GalleryState {}

class GalleryLoaded extends GalleryState {
  final List<PhotoEntity> photos;
  final List<AssetPathEntity> albums;
  final AssetPathEntity currentAlbum;
  final bool hasMore;
  final bool loadingMore;

  GalleryLoaded({
    required this.photos,
    required this.albums,
    required this.currentAlbum,
    required this.hasMore,
    this.loadingMore = false,
  });

  GalleryLoaded copyWith({
    List<PhotoEntity>? photos,
    bool? hasMore,
    bool? loadingMore,
    AssetPathEntity? currentAlbum,
    List<AssetPathEntity>? albums,
  }) {
    return GalleryLoaded(
      photos: photos ?? this.photos,
      albums: albums ?? this.albums,
      currentAlbum: currentAlbum ?? this.currentAlbum,
      hasMore: hasMore ?? this.hasMore,
      loadingMore: loadingMore ?? this.loadingMore,
    );
  }

  @override
  List<Object?> get props => [photos, hasMore, loadingMore, currentAlbum.id];
}

class GalleryError extends GalleryState {
  final String message;
  GalleryError(this.message);
  @override
  List<Object?> get props => [message];
}

// ── BLoC ──────────────────────────────────────────────────────────────────

class GalleryBloc extends Bloc<GalleryEvent, GalleryState> {
  final GalleryRepository _repository;
  int _currentPage = 0;

  GalleryBloc(this._repository) : super(GalleryInitial()) {
    on<GalleryInitialize>(_onInitialize);
    on<GalleryLoadMore>(_onLoadMore);
    on<GalleryAlbumSelected>(_onAlbumSelected);
  }

  Future<void> _onInitialize(
      GalleryInitialize event, Emitter<GalleryState> emit) async {
    emit(GalleryLoading());
    try {
      final hasPermission = await _repository.requestPermission();
      if (!hasPermission) {
        emit(GalleryPermissionDenied());
        return;
      }

      final albums = await _repository.getAlbums();
      if (albums.isEmpty) {
        emit(GalleryLoaded(
          photos: [],
          albums: albums,
          currentAlbum: albums.first,
          hasMore: false,
        ));
        return;
      }

      _currentPage = 0;
      final firstAlbum = albums.first;
      final photos =
          await _repository.getPhotos(album: firstAlbum, page: _currentPage);
      final total = await _repository.getAssetCount(firstAlbum);

      emit(GalleryLoaded(
        photos: photos,
        albums: albums,
        currentAlbum: firstAlbum,
        hasMore: photos.length < total,
      ));
    } catch (e) {
      emit(GalleryError('Failed to load gallery: $e'));
    }
  }

  Future<void> _onLoadMore(
      GalleryLoadMore event, Emitter<GalleryState> emit) async {
    final current = state;
    if (current is! GalleryLoaded || current.loadingMore || !current.hasMore) {
      return;
    }

    emit(current.copyWith(loadingMore: true));
    _currentPage++;

    try {
      final more = await _repository.getPhotos(
        album: current.currentAlbum,
        page: _currentPage,
      );
      final total = await _repository.getAssetCount(current.currentAlbum);
      final allPhotos = [...current.photos, ...more];

      emit(current.copyWith(
        photos: allPhotos,
        hasMore: allPhotos.length < total,
        loadingMore: false,
      ));
    } catch (e) {
      emit(GalleryError('Failed to load more: $e'));
    }
  }

  Future<void> _onAlbumSelected(
      GalleryAlbumSelected event, Emitter<GalleryState> emit) async {
    final current = state;
    final albums = current is GalleryLoaded ? current.albums : <AssetPathEntity>[];
    emit(GalleryLoading());
    _currentPage = 0;
    try {
      final photos =
          await _repository.getPhotos(album: event.album, page: 0);
      final total = await _repository.getAssetCount(event.album);

      emit(GalleryLoaded(
        photos: photos,
        albums: albums,
        currentAlbum: event.album,
        hasMore: photos.length < total,
      ));
    } catch (e) {
      emit(GalleryError('Failed to switch album: $e'));
    }
  }
}
