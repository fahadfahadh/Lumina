import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../indexing/presentation/bloc/indexing_bloc.dart';
import '../../../indexing/presentation/widgets/indexing_progress_banner.dart';
import '../../data/datasources/photo_manager_datasource.dart';
import '../../data/repositories/gallery_repository.dart';
import '../bloc/gallery_bloc.dart';
import '../widgets/photo_tile.dart';

class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key});

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> {
  late final GalleryBloc _galleryBloc;
  late final IndexingBloc _indexingBloc;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    final datasource = PhotoManagerDatasource();
    _galleryBloc = GalleryBloc(GalleryRepository(datasource))
      ..add(GalleryInitialize());
    _indexingBloc = IndexingBloc(datasource);

    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 400) {
      _galleryBloc.add(GalleryLoadMore());
    }
  }

  @override
  void dispose() {
    _galleryBloc.close();
    _indexingBloc.close();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: _galleryBloc),
        BlocProvider.value(value: _indexingBloc),
      ],
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: BlocBuilder<GalleryBloc, GalleryState>(
          builder: (context, state) {
            return CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              slivers: [
                _buildAppBar(context, state),
                if (state is GalleryLoaded)
                  _buildAlbumChips(context, state)
                else
                  const SliverToBoxAdapter(child: SizedBox(height: 8)),
                _buildBody(context, state),
                const SliverToBoxAdapter(child: SizedBox(height: 100)),
              ],
            );
          },
        ),
        bottomSheet: const IndexingProgressBanner(),
        floatingActionButton: _buildFab(context),
      ),
    );
  }

  Widget _buildAppBar(BuildContext context, GalleryState state) {
    return SliverAppBar(
      expandedHeight: 90,
      floating: true,
      snap: true,
      pinned: false,
      backgroundColor: AppColors.background,
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsets.only(left: 20, bottom: 14),
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ShaderMask(
              shaderCallback: (bounds) =>
                  AppColors.gradientAccent.createShader(bounds),
              child: const Text(
                'Photo AI',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -1,
                ),
              ),
            ),
            if (state is GalleryLoaded) ...[
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accentGlow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${state.photos.length}',
                  style: const TextStyle(
                    color: AppColors.accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.search_rounded, size: 26),
          color: AppColors.textPrimary,
          tooltip: 'Semantic Search',
          onPressed: () => context.pushNamed('search'),
        ),
        IconButton(
          icon: const Icon(Icons.settings_rounded, size: 24),
          color: AppColors.textSecondary,
          tooltip: 'Settings',
          onPressed: () => context.pushNamed('settings'),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _buildAlbumChips(BuildContext context, GalleryLoaded state) {
    return SliverToBoxAdapter(
      child: SizedBox(
        height: 44,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: state.albums.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final album = state.albums[i];
            final selected = album.id == state.currentAlbum.id;
            return ChoiceChip(
              label: Text(album.name),
              selected: selected,
              onSelected: (_) {
                _galleryBloc.add(GalleryAlbumSelected(album));
              },
              selectedColor: AppColors.accent,
              backgroundColor: AppColors.surfaceElevated,
              labelStyle: TextStyle(
                color: selected
                    ? AppColors.textOnAccent
                    : AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
              side: BorderSide(
                color: selected ? AppColors.accent : AppColors.surfaceBorder,
              ),
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, GalleryState state) {
    if (state is GalleryLoading) return _buildShimmerGrid();
    if (state is GalleryPermissionDenied) return _buildPermissionDenied(context);
    if (state is GalleryError) return _buildError(context, state.message);

    if (state is GalleryLoaded) {
      if (state.photos.isEmpty) return _buildEmpty();
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        sliver: SliverGrid(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              if (index == state.photos.length) {
                // Loading more indicator at bottom
                return Center(
                  child: state.loadingMore
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            color: AppColors.accent,
                            strokeWidth: 2,
                          ),
                        )
                      : const SizedBox.shrink(),
                );
              }
              final photo = state.photos[index];
              return PhotoTile(
                photo: photo,
                onTap: () => context.pushNamed(
                  'viewer',
                  pathParameters: {'id': photo.id},
                ),
              );
            },
            childCount: state.photos.length + 1,
          ),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 3,
            mainAxisSpacing: 3,
          ),
        ),
      );
    }
    return const SliverToBoxAdapter(child: SizedBox.shrink());
  }

  Widget _buildShimmerGrid() {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) => Shimmer.fromColors(
            baseColor: AppColors.surface,
            highlightColor: AppColors.surfaceElevated,
            child: Container(
              color: AppColors.surface,
              margin: const EdgeInsets.all(1),
            ),
          ),
          childCount: 24,
        ),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 3,
          mainAxisSpacing: 3,
        ),
      ),
    );
  }

  Widget _buildPermissionDenied(BuildContext context) {
    return SliverFillRemaining(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.photo_library_outlined,
                  size: 72, color: AppColors.textTertiary),
              const SizedBox(height: 20),
              const Text(
                'Gallery Access Required',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Photo AI needs access to your photo library to display and search your images.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                icon: const Icon(Icons.settings_rounded),
                label: const Text('Open Settings'),
                onPressed: () => PhotoManager.openSetting(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context, String message) {
    return SliverFillRemaining(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded,
                size: 56, color: AppColors.error),
            const SizedBox(height: 12),
            Text(message,
                style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => _galleryBloc.add(GalleryInitialize()),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return const SliverFillRemaining(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.image_not_supported_outlined,
                size: 64, color: AppColors.textTertiary),
            SizedBox(height: 16),
            Text('No photos found',
                style: TextStyle(
                    color: AppColors.textSecondary, fontSize: 16)),
          ],
        ),
      ),
    );
  }

  Widget _buildFab(BuildContext context) {
    return BlocBuilder<IndexingBloc, IndexingState>(
      bloc: _indexingBloc,
      builder: (context, state) {
        final isRunning = state is IndexingRunning;
        return FloatingActionButton(
          heroTag: 'gallery_fab',
          tooltip: isRunning ? 'Indexing…' : 'Index Library',
          onPressed: isRunning
              ? null
              : () => _indexingBloc.add(IndexingStart()),
          child: isRunning
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.5,
                  ),
                )
              : const Icon(Icons.auto_awesome_rounded),
        );
      },
    );
  }
}
