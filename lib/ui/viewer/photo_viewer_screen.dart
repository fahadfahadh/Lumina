import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/theme/lumina_theme.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../data/lancedb/lancedb_repository.dart';
import '../../data/system/wallpaper_service.dart';
import '../../state/app_providers.dart';
import '../../state/gallery_notifier.dart';
import '../../state/insights_notifier.dart';
import '../../state/search_notifier.dart';
import '../folders/move_to_folder_sheet.dart';
import 'exif_inspector_sheet.dart';

class PhotoViewerScreen extends ConsumerStatefulWidget {
  final List<AssetEntity> assets;
  final int initialIndex;
  final String heroTagPrefix;

  const PhotoViewerScreen({
    super.key,
    required this.assets,
    required this.initialIndex,
    this.heroTagPrefix = 'timeline',
  });

  @override
  ConsumerState<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends ConsumerState<PhotoViewerScreen>
    with TickerProviderStateMixin {
  late List<AssetEntity> _assets;
  late int _currentIndex;
  late PageController _pageController;
  final ScrollController _filmstripController = ScrollController();

  bool _hudVisible = true;
  bool _isZoomed = false;
  int _quarterTurns = 0;
  BoxFit _fit = BoxFit.contain;

  // Vertical swipe-down-to-dismiss
  double _dragOffsetY = 0;

  // Ken Burns slideshow
  Timer? _slideshowTimer;
  int _slideshowSeconds = 0; // 0 = off

  @override
  void initState() {
    super.initState();
    _assets = List<AssetEntity>.from(widget.assets);
    _currentIndex = widget.initialIndex.clamp(0, math.max(0, _assets.length - 1));
    _pageController = PageController(initialPage: _currentIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFilmstrip());
  }

  @override
  void dispose() {
    _slideshowTimer?.cancel();
    _pageController.dispose();
    _filmstripController.dispose();
    super.dispose();
  }

  AssetEntity get _currentAsset => _assets[_currentIndex];

  void _syncFilmstrip() {
    if (!_filmstripController.hasClients) return;
    final target = (_currentIndex * 54.0) -
        (MediaQuery.of(context).size.width / 2) +
        27.0;
    final maxScroll = _filmstripController.position.maxScrollExtent;
    _filmstripController.animateTo(
      target.clamp(0.0, maxScroll),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _toggleSlideshow() {
    HapticFeedback.selectionClick();
    if (_slideshowSeconds == 0) {
      _startSlideshow(4);
    } else if (_slideshowSeconds == 4) {
      _startSlideshow(8);
    } else {
      _stopSlideshow();
    }
  }

  void _startSlideshow(int seconds) {
    _slideshowTimer?.cancel();
    setState(() {
      _slideshowSeconds = seconds;
      _hudVisible = false;
    });
    _slideshowTimer = Timer.periodic(Duration(seconds: seconds), (_) {
      if (!mounted || _assets.length <= 1) return;
      final next = (_currentIndex + 1) % _assets.length;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubic,
      );
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Slideshow active (${seconds}s interval)')),
    );
  }

  void _stopSlideshow() {
    _slideshowTimer?.cancel();
    _slideshowTimer = null;
    setState(() {
      _slideshowSeconds = 0;
      _hudVisible = true;
    });
  }

  Future<void> _showOcrSheet() async {
    final p = context.lumina;
    final asset = _currentAsset;
    final ocrFuture = ref
        .read(insightsProvider.notifier)
        .extractAndSaveOcrForAsset(asset);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surfaceElevated,
      builder: (ctx) => FutureBuilder<String>(
        future: ocrFuture,
        builder: (ctx, snap) {
          final isDone = snap.connectionState == ConnectionState.done;
          final text = snap.data?.trim() ?? '';
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.document_scanner_outlined, color: p.cyan),
                      const SizedBox(width: 8),
                      Text(
                        'Live Text (Offline OCR)',
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                      const Spacer(),
                      if (isDone && text.isNotEmpty)
                        TextButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: text));
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(
                                  content: Text('Copied extracted text'),
                                ),
                              );
                            }
                          },
                          icon: Icon(Icons.copy_rounded,
                              size: 16, color: p.gold),
                          label: Text('Copy All',
                              style: TextStyle(color: p.gold)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (!isDone)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (text.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        'No readable text detected in this photo.',
                        style: TextStyle(color: p.inkSecondary),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          text,
                          style: TextStyle(
                            color: p.inkPrimary,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showWallpaperDialog() async {
    final p = context.lumina;
    final file = await _currentAsset.originFile ?? await _currentAsset.file;
    if (file == null || !await file.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not access image file on device')),
      );
      return;
    }

    if (!mounted) return;
    final target = await showModalBottomSheet<WallpaperTarget>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Set as Wallpaper',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              for (final opt in WallpaperTarget.values) ...[
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: p.glassBorder),
                  ),
                  tileColor: p.surfaceElevated,
                  leading: Icon(
                    opt == WallpaperTarget.home
                        ? Icons.home_outlined
                        : opt == WallpaperTarget.lock
                            ? Icons.lock_outline_rounded
                            : Icons.smartphone_rounded,
                    color: p.gold,
                  ),
                  title: Text(opt.label),
                  onTap: () => Navigator.of(ctx).pop(opt),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );

    if (target == null || !mounted) return;
    try {
      final ok = await ref.read(wallpaperServiceProvider).setWallpaper(
            filePath: file.path,
            target: target,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok ? 'Wallpaper updated (${target.label})' : 'Wallpaper update failed',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Wallpaper error: $e')),
      );
    }
  }

  Future<void> _showSimilarPhotos() async {
    final p = context.lumina;
    HapticFeedback.selectionClick();
    final future =
        ref.read(searchProvider.notifier).findSimilarPhotos(_currentAsset.id);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        builder: (ctx, scrollCtrl) => FutureBuilder<List<SearchResultItem>>(
          future: future,
          builder: (ctx, snap) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.inkMuted.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Visually Similar Photos',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Instant CLIP vector nearest-neighbors from LanceDB',
                    style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: snap.connectionState == ConnectionState.waiting
                        ? const Center(child: CircularProgressIndicator())
                        : (snap.data == null || snap.data!.isEmpty)
                            ? Center(
                                child: Text(
                                  'No similar indexed photos yet.',
                                  style: TextStyle(color: p.inkSecondary),
                                ),
                              )
                            : GridView.builder(
                                controller: scrollCtrl,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 6,
                                  crossAxisSpacing: 6,
                                ),
                                itemCount: snap.data!.length,
                                itemBuilder: (_, i) {
                                  final item = snap.data![i];
                                  final simAssets = snap.data!
                                      .map((e) => e.asset)
                                      .toList(growable: false);
                                  final pct = (item.similarity * 100)
                                      .clamp(0, 99)
                                      .round();
                                  return GestureDetector(
                                    onTap: () {
                                      Navigator.of(ctx).pop();
                                      Navigator.of(context).pushReplacement(
                                        MaterialPageRoute(
                                          builder: (_) => PhotoViewerScreen(
                                            assets: simAssets,
                                            initialIndex: i,
                                            heroTagPrefix: 'similar',
                                          ),
                                        ),
                                      );
                                    },
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        MediaThumbnail(
                                          asset: item.asset,
                                          sizePx: 260,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        Positioned(
                                          left: 5,
                                          bottom: 5,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xCC08090C),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              '$pct%',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: p.gold,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _deleteCurrent() async {
    final targetId = _currentAsset.id;
    final deleted =
        await ref.read(galleryProvider.notifier).deleteAssets([targetId]);
    if (!mounted || deleted.isEmpty) return;

    setState(() {
      _assets.removeWhere((a) => deleted.contains(a.id));
      if (_currentIndex >= _assets.length && _assets.isNotEmpty) {
        _currentIndex = _assets.length - 1;
      }
    });

    if (_assets.isEmpty) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final gallery = ref.watch(galleryProvider);
    final rec = gallery.indexedById[_currentAsset.id];
    final isFav = rec?.isFavorite ?? false;
    final dateText =
        DateFormat('MMM d, yyyy • h:mm a').format(_currentAsset.createDateTime);

    final bgOpacity = (1.0 - (_dragOffsetY.abs() / 360.0)).clamp(0.25, 1.0);
    final scale = (1.0 - (_dragOffsetY.abs() / 1200.0)).clamp(0.84, 1.0);

    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: bgOpacity),
      body: GestureDetector(
        onVerticalDragUpdate: _isZoomed
            ? null
            : (d) {
                setState(() => _dragOffsetY += d.delta.dy);
              },
        onVerticalDragEnd: _isZoomed
            ? null
            : (d) {
                if (_dragOffsetY.abs() > 110 ||
                    (d.primaryVelocity ?? 0).abs() > 650) {
                  Navigator.of(context).pop();
                } else {
                  setState(() => _dragOffsetY = 0);
                }
              },
        child: Stack(
          children: [
            Transform.translate(
              offset: Offset(0, _dragOffsetY),
              child: Transform.scale(
                scale: scale,
                child: PageView.builder(
                  controller: _pageController,
                  physics: _isZoomed
                      ? const NeverScrollableScrollPhysics()
                      : const BouncingScrollPhysics(),
                  itemCount: _assets.length,
                  onPageChanged: (idx) {
                    setState(() {
                      _currentIndex = idx;
                      _isZoomed = false;
                      _quarterTurns = 0;
                    });
                    _syncFilmstrip();
                  },
                  itemBuilder: (context, index) {
                    final asset = _assets[index];
                    return _ZoomablePhotoPage(
                      asset: asset,
                      heroTagPrefix: widget.heroTagPrefix,
                      quarterTurns: index == _currentIndex ? _quarterTurns : 0,
                      fit: _fit,
                      kenBurnsActive:
                          _slideshowSeconds > 0 && index == _currentIndex,
                      onTap: () {
                        if (_slideshowSeconds > 0) {
                          _stopSlideshow();
                        } else {
                          setState(() => _hudVisible = !_hudVisible);
                        }
                      },
                      onZoomChanged: (zoomed) {
                        if (zoomed != _isZoomed) {
                          setState(() => _isZoomed = zoomed);
                        }
                      },
                    );
                  },
                ),
              ),
            ),

            // Top frosted HUD bar
            AnimatedPositioned(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              top: _hudVisible ? 0 : -110,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: LuminaGlass(
                    color: const Color(0xAA0C0E14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_rounded,
                              color: Colors.white),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _currentAsset.title ?? 'Image',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                dateText,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Rotate 90°',
                          icon: const Icon(Icons.rotate_right_rounded,
                              color: Colors.white),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
                          },
                        ),
                        IconButton(
                          tooltip: _fit == BoxFit.contain
                              ? 'Fill Screen'
                              : 'Fit Screen',
                          icon: Icon(
                            _fit == BoxFit.contain
                                ? Icons.fit_screen_rounded
                                : Icons.fullscreen_exit_rounded,
                            color: Colors.white,
                          ),
                          onPressed: () {
                            setState(() {
                              _fit = _fit == BoxFit.contain
                                  ? BoxFit.cover
                                  : BoxFit.contain;
                            });
                          },
                        ),
                        IconButton(
                          tooltip: 'Info & EXIF',
                          icon: const Icon(Icons.info_outline_rounded,
                              color: Colors.white),
                          onPressed: () {
                            showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              builder: (_) =>
                                  ExifInspectorSheet(asset: _currentAsset),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Bottom filmstrip + action HUD
            AnimatedPositioned(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              bottom: _hudVisible ? 0 : -170,
              left: 0,
              right: 0,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_assets.length > 1)
                      SizedBox(
                        height: 52,
                        child: ListView.builder(
                          controller: _filmstripController,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          itemCount: _assets.length,
                          itemBuilder: (context, idx) {
                            final active = idx == _currentIndex;
                            return GestureDetector(
                              onTap: () {
                                _pageController.animateToPage(
                                  idx,
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                );
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                  vertical: 4,
                                ),
                                width: active ? 48 : 38,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: active ? p.gold : Colors.white24,
                                    width: active ? 2 : 1,
                                  ),
                                ),
                                child: MediaThumbnail(
                                  asset: _assets[idx],
                                  sizePx: 120,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: LuminaGlass(
                        color: const Color(0xAA0C0E14),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _ViewerHudButton(
                              icon: isFav
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              label: 'Favorite',
                              color: isFav ? p.danger : Colors.white,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                ref
                                    .read(galleryProvider.notifier)
                                    .toggleFavorite(_currentAsset.id);
                              },
                            ),
                            _ViewerHudButton(
                              icon: Icons.folder_copy_outlined,
                              label: 'Folder',
                              onTap: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                final moved = await showModalBottomSheet<
                                    SmartFolderRecord>(
                                  context: context,
                                  isScrollControlled: true,
                                  builder: (_) => MoveToFolderSheet(
                                    mediaIds: [_currentAsset.id],
                                    currentFolderId: rec?.smartFolderId,
                                  ),
                                );
                                if (moved != null && mounted) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content:
                                          Text('Moved to "${moved.name}"'),
                                    ),
                                  );
                                }
                              },
                            ),
                            _ViewerHudButton(
                              icon: Icons.auto_awesome_rounded,
                              label: 'Similar',
                              color: p.gold,
                              onTap: _showSimilarPhotos,
                            ),
                            _ViewerHudButton(
                              icon: Icons.share_outlined,
                              label: 'Share',
                              onTap: () => ref
                                  .read(mediaGalleryServiceProvider)
                                  .shareAssets([_currentAsset]),
                            ),
                            PopupMenuButton<String>(
                              color: p.surfaceElevated,
                              icon: const Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.more_horiz_rounded,
                                      color: Colors.white, size: 22),
                                  SizedBox(height: 2),
                                  Text(
                                    'More',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                              onSelected: (action) {
                                if (action == 'ocr') {
                                  _showOcrSheet();
                                } else if (action == 'wallpaper') {
                                  _showWallpaperDialog();
                                } else if (action == 'slideshow') {
                                  _toggleSlideshow();
                                } else if (action == 'delete') {
                                  _deleteCurrent();
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'ocr',
                                  child: Row(
                                    children: [
                                      Icon(Icons.document_scanner_outlined,
                                          size: 18),
                                      SizedBox(width: 10),
                                      Text('Extract Text (OCR)'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'wallpaper',
                                  child: Row(
                                    children: [
                                      Icon(Icons.wallpaper_rounded, size: 18),
                                      SizedBox(width: 10),
                                      Text('Set as Wallpaper'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'slideshow',
                                  child: Row(
                                    children: [
                                      const Icon(Icons.slideshow_rounded,
                                          size: 18),
                                      const SizedBox(width: 10),
                                      Text(_slideshowSeconds > 0
                                          ? 'Stop Slideshow'
                                          : 'Start Slideshow'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Row(
                                    children: [
                                      Icon(Icons.delete_outline_rounded,
                                          size: 18, color: p.danger),
                                      const SizedBox(width: 10),
                                      Text('Delete Photo',
                                          style: TextStyle(color: p.danger)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewerHudButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  const _ViewerHudButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                color: color,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoomablePhotoPage extends StatefulWidget {
  final AssetEntity asset;
  final String heroTagPrefix;
  final int quarterTurns;
  final BoxFit fit;
  final bool kenBurnsActive;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomChanged;

  const _ZoomablePhotoPage({
    required this.asset,
    required this.heroTagPrefix,
    required this.quarterTurns,
    required this.fit,
    required this.kenBurnsActive,
    required this.onTap,
    required this.onZoomChanged,
  });

  @override
  State<_ZoomablePhotoPage> createState() => _ZoomablePhotoPageState();
}

class _ZoomablePhotoPageState extends State<_ZoomablePhotoPage>
    with SingleTickerProviderStateMixin {
  final TransformationController _transform = TransformationController();
  late final AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;
  Offset? _doubleTapPosition;
  File? _fullFile;
  bool _fullDecoded = false;

  @override
  void initState() {
    super.initState();
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        if (_zoomAnimation != null) {
          _transform.value = _zoomAnimation!.value;
          _notifyZoom();
        }
      });
    _loadFullFile();
  }

  @override
  void didUpdateWidget(covariant _ZoomablePhotoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _transform.value = Matrix4.identity();
      _fullFile = null;
      _fullDecoded = false;
      _loadFullFile();
    }
  }

  Future<void> _loadFullFile() async {
    final f = await widget.asset.file;
    if (!mounted) return;
    if (f != null) {
      setState(() => _fullFile = f);
    }
  }

  void _notifyZoom() {
    final scale = _transform.value.getMaxScaleOnAxis();
    widget.onZoomChanged(scale > 1.03);
  }

  void _handleDoubleTap() {
    final currentScale = _transform.value.getMaxScaleOnAxis();
    final targetScale = currentScale > 1.8 ? 1.0 : 2.6;
    final Matrix4 endMatrix;

    if (targetScale == 1.0 || _doubleTapPosition == null) {
      endMatrix = Matrix4.identity();
    } else {
      final pos = _doubleTapPosition!;
      endMatrix = Matrix4.identity()
        ..translateByDouble(
          -pos.dx * (targetScale - 1),
          -pos.dy * (targetScale - 1),
          0.0,
          1.0,
        )
        ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
    }

    _zoomAnimation = Matrix4Tween(
      begin: _transform.value,
      end: endMatrix,
    ).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic),
    );
    _zoomAnimController.forward(from: 0);
  }

  @override
  void dispose() {
    _zoomAnimController.dispose();
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = Stack(
      fit: StackFit.expand,
      children: [
        // Progressive zero-flicker thumbnail underlay hidden once full-res decodes
        if (!_fullDecoded)
          Center(
            child: RotatedBox(
              quarterTurns: widget.quarterTurns,
              child: MediaThumbnail(
                asset: widget.asset,
                sizePx: 480,
                fit: widget.fit,
              ),
            ),
          ),
        if (_fullFile != null)
          Center(
            child: RotatedBox(
              quarterTurns: widget.quarterTurns,
              child: Image.file(
                _fullFile!,
                fit: widget.fit,
                gaplessPlayback: true,
                cacheWidth: 2048,
                filterQuality: FilterQuality.high,
                frameBuilder: (ctx, child, frame, wasSync) {
                  if ((frame != null || wasSync) && !_fullDecoded) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && !_fullDecoded) {
                        setState(() => _fullDecoded = true);
                      }
                    });
                  }
                  return child;
                },
              ),
            ),
          ),
      ],
    );

    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1.0,
        maxScale: 6.0,
        onInteractionEnd: (_) => _notifyZoom(),
        child: Hero(
          tag: '${widget.heroTagPrefix}_${widget.asset.id}',
          child: AnimatedScale(
            scale: widget.kenBurnsActive ? 1.06 : 1.0,
            duration: const Duration(seconds: 4),
            curve: Curves.easeInOut,
            child: content,
          ),
        ),
      ),
    );
  }
}
