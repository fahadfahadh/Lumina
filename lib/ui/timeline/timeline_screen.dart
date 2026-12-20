import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/performance/ui_interaction_gate.dart';
import '../../core/theme/lumina_theme.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../data/lancedb/lancedb_repository.dart';
import '../../state/app_providers.dart';
import '../../state/gallery_notifier.dart';
import '../../state/insights_notifier.dart';
import '../../state/smart_folders_notifier.dart';
import '../folders/move_to_folder_sheet.dart';
import '../memories/memory_story_screen.dart';
import '../viewer/photo_viewer_screen.dart';

class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({super.key});

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  final ScrollController _scrollController = ScrollController();
  final Set<String> _selectedIds = {};
  double _pinchBaseScale = 1.0;
  int _pinchStartCols = 3;

  bool get _isSelecting => _selectedIds.isNotEmpty;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleSelect(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final gallery = ref.watch(galleryProvider);
    final foldersState = ref.watch(smartFoldersProvider);
    final cols = ref.watch(gridColumnsProvider);
    final assets = gallery.sortedVisibleAssets;
    final groups = gallery.dateGroups;
    // Watch insights map so Memories carousel appears/updates reactively
    ref.watch(insightsProvider.select((s) => s.byId));
    final memories = ref.read(insightsProvider.notifier).buildMemories(gallery);

    return Stack(
      children: [
        GestureDetector(
          onScaleStart: (_) {
            _pinchBaseScale = 1.0;
            _pinchStartCols = cols;
          },
          onScaleUpdate: (details) {
            if (details.pointerCount < 2) return;
            _pinchBaseScale = details.scale;
            if (_pinchBaseScale > 1.25 && _pinchStartCols > 2) {
              ref.read(gridColumnsProvider.notifier).setColumns(_pinchStartCols - 1);
            } else if (_pinchBaseScale < 0.78 && _pinchStartCols < 5) {
              ref.read(gridColumnsProvider.notifier).setColumns(_pinchStartCols + 1);
            }
          },
          child: RefreshIndicator(
            color: p.gold,
            backgroundColor: p.surfaceElevated,
            onRefresh: () =>
                ref.read(galleryProvider.notifier).reloadLibrary(triggerIndexing: true),
            child: Scrollbar(
              controller: _scrollController,
              interactive: true,
              thickness: 6,
              radius: const Radius.circular(8),
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification is ScrollStartNotification) {
                    UiInteractionGate.instance.setScrolling(true);
                  } else if (notification is ScrollUpdateNotification) {
                    UiInteractionGate.instance.notifyInteraction();
                  } else if (notification is ScrollEndNotification) {
                    UiInteractionGate.instance.setScrolling(false);
                  }
                  return false;
                },
                child: CustomScrollView(
                controller: _scrollController,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 14, 6),
                      child: Row(
                        children: [
                          if (_isSelecting) ...[
                            IconButton(
                              onPressed: () => setState(() => _selectedIds.clear()),
                              icon: const Icon(Icons.close_rounded),
                            ),
                            Text(
                              '${_selectedIds.length} selected',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  if (_selectedIds.length == assets.length) {
                                    _selectedIds.clear();
                                  } else {
                                    _selectedIds.addAll(assets.map((e) => e.id));
                                  }
                                });
                              },
                              child: Text(
                                _selectedIds.length == assets.length
                                    ? 'Clear'
                                    : 'Select All',
                                style: TextStyle(color: p.gold),
                              ),
                            ),
                          ] else ...[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Lumina',
                                    style: Theme.of(context).textTheme.headlineMedium,
                                  ),
                                  Text(
                                    gallery.isScanningLibrary
                                        ? 'Scanning ${gallery.scannedCount}/${gallery.totalLibraryCount} photos…'
                                        : '${assets.length} photos • ${gallery.indexedCount} AI indexed',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Grid Density ($cols cols)',
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                final next = cols >= 5 ? 2 : cols + 1;
                                ref
                                    .read(gridColumnsProvider.notifier)
                                    .setColumns(next);
                              },
                              icon: Icon(
                                cols <= 2
                                    ? Icons.grid_view_rounded
                                    : Icons.apps_rounded,
                                color: p.inkPrimary,
                              ),
                            ),
                            PopupMenuButton<GallerySortMode>(
                              icon: Icon(Icons.sort_rounded, color: p.inkPrimary),
                              color: p.surfaceElevated,
                              onSelected: (mode) => ref
                                  .read(galleryProvider.notifier)
                                  .setSortMode(mode),
                              itemBuilder: (_) => GallerySortMode.values
                                  .map(
                                    (m) => PopupMenuItem(
                                      value: m,
                                      child: Row(
                                        children: [
                                          if (gallery.sortMode == m)
                                            Icon(Icons.check_rounded,
                                                size: 16, color: p.gold)
                                          else
                                            const SizedBox(width: 16),
                                          const SizedBox(width: 8),
                                          Text(m.label),
                                        ],
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // Device Album + Favorites chip strip
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 44,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        scrollDirection: Axis.horizontal,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              selected: gallery.favoritesOnly,
                              showCheckmark: false,
                              avatar: Icon(
                                gallery.favoritesOnly
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 16,
                                color: gallery.favoritesOnly
                                    ? const Color(0xFF0A0B10)
                                    : p.danger,
                              ),
                              label: const Text('Favorites'),
                              selectedColor: p.gold,
                              backgroundColor: p.surface,
                              side: BorderSide(color: p.glassBorder),
                              labelStyle: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: gallery.favoritesOnly
                                    ? const Color(0xFF0A0B10)
                                    : p.inkPrimary,
                              ),
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                ref
                                    .read(galleryProvider.notifier)
                                    .toggleFavoritesOnly();
                              },
                            ),
                          ),
                          ...gallery.albums.map((album) {
                            final isSelected = album.isAll
                                ? gallery.selectedAlbumId == null
                                : gallery.selectedAlbumId == album.id;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                selected: isSelected,
                                showCheckmark: false,
                                label: Text('${album.name} (${album.assetCount})'),
                                selectedColor: p.surfaceElevated,
                                backgroundColor: p.surface,
                                side: BorderSide(
                                  color: isSelected ? p.gold : p.glassBorder,
                                ),
                                labelStyle: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isSelected ? p.gold : p.inkSecondary,
                                ),
                                onSelected: (_) {
                                  HapticFeedback.selectionClick();
                                  ref
                                      .read(galleryProvider.notifier)
                                      .selectAlbum(album.isAll ? null : album.id);
                                },
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  if (memories.isNotEmpty &&
                      gallery.selectedAlbumId == null &&
                      !gallery.favoritesOnly &&
                      !_isSelecting)
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 112,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                          scrollDirection: Axis.horizontal,
                          itemCount: memories.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 10),
                          itemBuilder: (context, idx) {
                            final mem = memories[idx];
                            final accent = Color(mem.accentHex);
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        MemoryStoryScreen(memory: mem),
                                  ),
                                );
                              },
                              child: Container(
                                width: 146,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(17),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      MediaThumbnail(
                                        asset: mem.coverAsset,
                                        sizePx: 260,
                                      ),
                                      const DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Color(0x11000000),
                                              Color(0xCC0A0B10),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 7,
                                        left: 8,
                                        child: Icon(
                                          Icons.auto_awesome_rounded,
                                          size: 14,
                                          color: accent,
                                        ),
                                      ),
                                      Positioned(
                                        left: 10,
                                        right: 8,
                                        bottom: 8,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              mem.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              '${mem.assets.length} highlights',
                                              style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  if (gallery.isLoading && assets.isEmpty)
                    const SliverFillRemaining(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (assets.isEmpty)
                    SliverFillRemaining(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.photo_outlined,
                                  size: 56, color: p.inkMuted),
                              const SizedBox(height: 12),
                              Text(
                                gallery.favoritesOnly
                                    ? 'No favorite photos yet'
                                    : 'No images found in this view',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Tap any heart icon inside the viewer or switch albums above.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else ...[
                    for (final group in groups) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                          child: Row(
                            children: [
                              Text(
                                group.label,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontSize: 14.5),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${group.items.length}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        sliver: SliverGrid(
                          delegate: SliverChildBuilderDelegate(
                            (context, idx) {
                              final asset = group.items[idx];
                              final flatIdx = group.startFlatIndex + idx;
                              final rec = gallery.indexedById[asset.id];
                              final folder = rec != null
                                  ? foldersState.findById(rec.smartFolderId)
                                  : null;
                              final selected = _selectedIds.contains(asset.id);

                              return GestureDetector(
                                onLongPress: () => _toggleSelect(asset.id),
                                onTap: () {
                                  if (_isSelecting) {
                                    _toggleSelect(asset.id);
                                    return;
                                  }
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => PhotoViewerScreen(
                                        assets: assets,
                                        initialIndex: flatIdx,
                                        heroTagPrefix: 'timeline',
                                      ),
                                    ),
                                  );
                                },
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Hero(
                                      tag: 'timeline_${asset.id}',
                                      child: MediaThumbnail(
                                        asset: asset,
                                        sizePx: cols <= 2 ? 420 : 260,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                    ),
                                    if (rec?.isFavorite ?? false)
                                      Positioned(
                                        top: 5,
                                        right: 5,
                                        child: Container(
                                          padding: const EdgeInsets.all(3),
                                          decoration: const BoxDecoration(
                                            color: Color(0x88000000),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Icons.favorite_rounded,
                                            size: 12,
                                            color: p.danger,
                                          ),
                                        ),
                                      ),
                                    if (folder != null)
                                      Positioned(
                                        bottom: 5,
                                        right: 5,
                                        child: Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: Color(folder.colorHex),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: const Color(0xAA000000),
                                              width: 1,
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (selected)
                                      Container(
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(5),
                                          color: p.gold.withValues(alpha: 0.25),
                                          border: Border.all(
                                            color: p.gold,
                                            width: 2.5,
                                          ),
                                        ),
                                        alignment: Alignment.topLeft,
                                        padding: const EdgeInsets.all(5),
                                        child: Icon(
                                          Icons.check_circle_rounded,
                                          color: p.gold,
                                          size: 20,
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                            childCount: group.items.length,
                            addAutomaticKeepAlives: false,
                          ),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: cols,
                            crossAxisSpacing: 3,
                            mainAxisSpacing: 3,
                          ),
                        ),
                      ),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: 125)),
                  ],
                ],
              ),
              ),
            ),
          ),
        ),
        if (_isSelecting)
          Positioned(
            left: 16,
            right: 16,
            bottom: 92,
            child: LuminaGlass(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _TimelineSelectionBtn(
                    icon: Icons.folder_copy_outlined,
                    label: 'Smart Folder',
                    onTap: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final ids = _selectedIds.toList(growable: false);
                      final moved = await showModalBottomSheet<SmartFolderRecord>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => MoveToFolderSheet(mediaIds: ids),
                      );
                      if (moved != null && mounted) {
                        setState(() => _selectedIds.clear());
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Moved ${ids.length} photos to "${moved.name}"',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  _TimelineSelectionBtn(
                    icon: Icons.favorite_outline_rounded,
                    label: 'Favorite',
                    onTap: () async {
                      final ids = _selectedIds.toList(growable: false);
                      for (final id in ids) {
                        await ref
                            .read(galleryProvider.notifier)
                            .toggleFavorite(id);
                      }
                      if (mounted) setState(() => _selectedIds.clear());
                    },
                  ),
                  _TimelineSelectionBtn(
                    icon: Icons.share_outlined,
                    label: 'Share',
                    onTap: () async {
                      final chosen = assets
                          .where((a) => _selectedIds.contains(a.id))
                          .toList();
                      await ref
                          .read(mediaGalleryServiceProvider)
                          .shareAssets(chosen);
                    },
                  ),
                  _TimelineSelectionBtn(
                    icon: Icons.delete_outline_rounded,
                    label: 'Delete',
                    color: p.danger,
                    onTap: () async {
                      final ids = _selectedIds.toList(growable: false);
                      await ref
                          .read(galleryProvider.notifier)
                          .deleteAssets(ids);
                      if (mounted) setState(() => _selectedIds.clear());
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _TimelineSelectionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const _TimelineSelectionBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final c = color ?? p.inkPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: c),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: c, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
