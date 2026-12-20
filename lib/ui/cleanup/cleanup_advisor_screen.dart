import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/theme/lumina_theme.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../state/gallery_notifier.dart';
import '../../state/insights_notifier.dart';
import '../viewer/photo_viewer_screen.dart';

class CleanupAdvisorScreen extends ConsumerStatefulWidget {
  final int initialTab;

  const CleanupAdvisorScreen({super.key, this.initialTab = 0});

  @override
  ConsumerState<CleanupAdvisorScreen> createState() =>
      _CleanupAdvisorScreenState();
}

class _CleanupAdvisorScreenState extends ConsumerState<CleanupAdvisorScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(insightsProvider.notifier).refreshDuplicates();
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  void _toggle(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final ids = _selectedIds.toList(growable: false);
    final deleted = await ref.read(galleryProvider.notifier).deleteAssets(ids);
    if (mounted) {
      setState(() => _selectedIds.clear());
      if (deleted.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Removed ${deleted.length} photos cleanly')),
        );
        await ref.read(insightsProvider.notifier).refreshDuplicates();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final gallery = ref.watch(galleryProvider);
    final insights = ref.watch(insightsProvider);
    final insightsNotifier = ref.read(insightsProvider.notifier);

    final blurry = insightsNotifier.blurryAssets(gallery.allAssets);
    final screenshots = insightsNotifier.screenshotAssets(gallery.allAssets);

    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: const Text('AI Cleanup Advisor'),
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: p.gold,
          labelColor: p.gold,
          unselectedLabelColor: p.inkSecondary,
          tabs: [
            Tab(text: 'Duplicates (${insights.duplicateGroups.length})'),
            Tab(text: 'Blurry (${blurry.length})'),
            Tab(text: 'Screenshots (${screenshots.length})'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Rescan Duplicates',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () =>
                ref.read(insightsProvider.notifier).refreshDuplicates(),
          ),
        ],
      ),
      body: Stack(
        children: [
          TabBarView(
            controller: _tabCtrl,
            children: [
              // Tab 1: Duplicates & Bursts
              _buildDuplicatesTab(context, gallery, insights, insightsNotifier),
              // Tab 2: Blurry Shots
              _buildAssetGridTab(
                context,
                blurry,
                insights,
                heroPrefix: 'cleanup_blurry',
                emptyTitle: 'No blurry photos flagged',
                emptySub: 'All indexed shots pass the Rust sharpness check.',
                badgeBuilder: (a) {
                  final score =
                      ((insights.forMedia(a.id)?.blurScore ?? 0) * 100).round();
                  return 'Sharpness $score%';
                },
              ),
              // Tab 3: Screenshots & Receipts
              _buildAssetGridTab(
                context,
                screenshots,
                insights,
                heroPrefix: 'cleanup_shot',
                emptyTitle: 'No screenshots or receipts found',
                emptySub: 'Documents and screenshots detected by CLIP appear here.',
              ),
            ],
          ),
          if (_selectedIds.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: 20,
              child: SafeArea(
                child: LuminaGlass(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Text(
                        '${_selectedIds.length} selected',
                        style: TextStyle(
                          color: p.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setState(() => _selectedIds.clear()),
                        child: const Text('Clear'),
                      ),
                      const SizedBox(width: 6),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: p.danger),
                        onPressed: _deleteSelected,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('Delete'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDuplicatesTab(
    BuildContext context,
    GalleryState gallery,
    InsightsState insights,
    InsightsNotifier insightsNotifier,
  ) {
    final p = context.lumina;
    if (insights.isLoadingDuplicates) {
      return const Center(child: CircularProgressIndicator());
    }
    if (insights.duplicateGroups.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_outlined, size: 54, color: p.success),
              const SizedBox(height: 12),
              Text(
                'No duplicate bursts found!',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Rust cosine similarity scan (>94%) found your gallery nice and clean.',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.inkSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        14,
        14,
        14,
        _selectedIds.isNotEmpty ? 110 : 32,
      ),
      itemCount: insights.duplicateGroups.length,
      itemBuilder: (context, index) {
        final group = insights.duplicateGroups[index];
        final assets = group.mediaIds
            .map((id) => gallery.assetById[id])
            .whereType<AssetEntity>()
            .toList(growable: false);
        if (assets.length < 2) return const SizedBox.shrink();

        final bestId = insightsNotifier.bestShotMediaId(
          assets.map((a) => a.id).toList(growable: false),
        );
        final simPct = (group.maxSimilarity * 100).clamp(0, 99).round();

        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.glassBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Similar Set • ${assets.length} photos ($simPct%)',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontSize: 14),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        for (final a in assets) {
                          if (a.id != bestId) _selectedIds.add(a.id);
                        }
                      });
                    },
                    child: Text(
                      'Select extras',
                      style: TextStyle(color: p.gold, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 124,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: assets.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final a = assets[i];
                    final isBest = a.id == bestId;
                    final selected = _selectedIds.contains(a.id);

                    return GestureDetector(
                      onTap: () => _toggle(a.id),
                      onLongPress: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PhotoViewerScreen(
                            assets: assets,
                            initialIndex: i,
                            heroTagPrefix: 'dup_${group.groupId}',
                          ),
                        ),
                      ),
                      child: SizedBox(
                        width: 112,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            MediaThumbnail(
                              asset: a,
                              sizePx: 260,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            if (isBest)
                              Positioned(
                                left: 6,
                                bottom: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC0A0B10),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: p.success),
                                  ),
                                  child: Text(
                                    'Best Shot',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.success,
                                    ),
                                  ),
                                ),
                              ),
                            if (selected)
                              Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  color: p.danger.withValues(alpha: 0.28),
                                  border:
                                      Border.all(color: p.danger, width: 2.5),
                                ),
                                alignment: Alignment.topRight,
                                padding: const EdgeInsets.all(6),
                                child: Icon(Icons.check_circle_rounded,
                                    color: p.danger, size: 20),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAssetGridTab(
    BuildContext context,
    List<AssetEntity> items,
    InsightsState insights, {
    required String heroPrefix,
    required String emptyTitle,
    required String emptySub,
    String Function(AssetEntity)? badgeBuilder,
  }) {
    final p = context.lumina;
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_outlined, size: 52, color: p.inkMuted),
              const SizedBox(height: 12),
              Text(emptyTitle, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                emptySub,
                textAlign: TextAlign.center,
                style: TextStyle(color: p.inkSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(
        10,
        10,
        10,
        _selectedIds.isNotEmpty ? 110 : 32,
      ),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final a = items[i];
        final selected = _selectedIds.contains(a.id);
        final badge = badgeBuilder?.call(a);

        return GestureDetector(
          onTap: () => _toggle(a.id),
          onLongPress: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PhotoViewerScreen(
                assets: items,
                initialIndex: i,
                heroTagPrefix: heroPrefix,
              ),
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              MediaThumbnail(
                asset: a,
                sizePx: 260,
                borderRadius: BorderRadius.circular(8),
              ),
              if (badge != null)
                Positioned(
                  left: 5,
                  bottom: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xBB0A0B10),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        fontSize: 9.5,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              if (selected)
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: p.danger.withValues(alpha: 0.28),
                    border: Border.all(color: p.danger, width: 2.5),
                  ),
                  alignment: Alignment.topRight,
                  padding: const EdgeInsets.all(5),
                  child: Icon(Icons.check_circle_rounded,
                      color: p.danger, size: 20),
                ),
            ],
          ),
        );
      },
    );
  }
}
