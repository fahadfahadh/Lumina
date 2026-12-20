import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../data/lancedb/lancedb_repository.dart';
import '../../state/gallery_notifier.dart';
import '../../state/insights_notifier.dart';
import '../../state/people_notifier.dart';
import '../../state/smart_folders_notifier.dart';
import '../people/people_tab_view.dart';
import 'create_folder_sheet.dart';
import 'folder_icons.dart';
import 'smart_folder_detail_screen.dart';

class SmartFoldersScreen extends ConsumerStatefulWidget {
  const SmartFoldersScreen({super.key});

  @override
  ConsumerState<SmartFoldersScreen> createState() => _SmartFoldersScreenState();
}

class _SmartFoldersScreenState extends ConsumerState<SmartFoldersScreen> {
  int _section = 0; // 0 = Smart Folders, 1 = People

  Future<void> _runAutoFormat(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final res = await ref
        .read(smartFoldersProvider.notifier)
        .autoFormatAllPhotos();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Auto-Formatted: ${res.reclassified} updated across ${res.totalNonManual} AI-managed photos (0 bytes copied)',
        ),
      ),
    );
  }

  Future<void> _openCreateFolder(BuildContext context) async {
    HapticFeedback.selectionClick();
    final created = await showModalBottomSheet<SmartFolderRecord>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const CreateFolderSheet(),
    );
    if (created != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Created "${created.name}" & organized matching photos'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final foldersState = ref.watch(smartFoldersProvider);
    final gallery = ref.watch(galleryProvider);
    final peopleCount = ref.watch(peopleProvider.select((s) => s.people.length));
    // Watch insights count so Best-Shot cover collages refresh reactively
    ref.watch(insightsProvider.select((s) => s.byId.length));
    final insightsNotifier = ref.read(insightsProvider.notifier);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _section == 0 ? 'Smart Folders' : 'People',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _section == 0
                                ? 'Virtual AI organization • 0 bytes duplicated'
                                : 'On-device face clustering • YuNet + SFace INT8',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_section == 0) ...[
                      IconButton.filledTonal(
                        onPressed: foldersState.isFormatting
                            ? null
                            : () => _runAutoFormat(context),
                        style: IconButton.styleFrom(
                          backgroundColor: p.surfaceElevated,
                          foregroundColor: p.gold,
                        ),
                        tooltip: 'Auto-Format Library',
                        icon: foldersState.isFormatting
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: p.gold,
                                ),
                              )
                            : const Icon(Icons.auto_fix_high_rounded),
                      ),
                      const SizedBox(width: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: p.prismGradient,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _openCreateFolder(context),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.add_rounded,
                                  size: 18,
                                  color: Color(0xFF0A0B10),
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Add Folder',
                                  style: TextStyle(
                                    color: Color(0xFF0A0B10),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                // Segmented switcher: Smart Folders | People
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.glassBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _SegmentButton(
                          label: 'Smart Folders (${foldersState.folders.length})',
                          active: _section == 0,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _section = 0);
                          },
                        ),
                      ),
                      Expanded(
                        child: _SegmentButton(
                          label: 'People${peopleCount > 0 ? ' ($peopleCount)' : ''}',
                          active: _section == 1,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _section = 1);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                if (_section == 0 && foldersState.lastFormatSummary != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.glassBorder),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 16,
                          color: p.success,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            foldersState.lastFormatSummary!,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_section == 1)
          const PeopleTabView()
        else if (foldersState.isLoading && foldersState.folders.isEmpty)
          const SliverFillRemaining(
            child: Center(child: CircularProgressIndicator()),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 120),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final folder = foldersState.folders[index];
                  final matched = gallery.assetsForSmartFolder(folder.folderId);
                  final bestCovers =
                      insightsNotifier.bestCoverAssets(matched, count: 3);
                  return _SmartFolderBentoCard(
                    folder: folder,
                    totalCount: matched.length,
                    previewAssets: bestCovers,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              SmartFolderDetailScreen(folder: folder),
                        ),
                      );
                    },
                  );
                },
                childCount: foldersState.folders.length,
              ),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.88,
              ),
            ),
          ),
      ],
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: active ? p.gold.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? p.gold.withValues(alpha: 0.45) : Colors.transparent,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? p.gold : p.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _SmartFolderBentoCard extends StatelessWidget {
  final SmartFolderRecord folder;
  final int totalCount;
  final List<AssetEntity> previewAssets;
  final VoidCallback onTap;

  const _SmartFolderBentoCard({
    required this.folder,
    required this.totalCount,
    required this.previewAssets,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final accent = Color(folder.colorHex);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: p.glassBorder),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: 0.10),
              p.surface,
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    iconForFolder(folder.iconName),
                    color: accent,
                    size: 19,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: p.glassBorder),
                  ),
                  child: Text(
                    '$totalCount',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: accent,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: previewAssets.isEmpty
                  ? Container(
                      decoration: BoxDecoration(
                        color: p.surfaceElevated.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.glassBorder),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.photo_library_outlined,
                        color: p.inkMuted,
                        size: 26,
                      ),
                    )
                  : _FannedCollage(assets: previewAssets),
            ),
            const SizedBox(height: 10),
            Text(
              folder.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: 15.5,
                  ),
            ),
            const SizedBox(height: 2),
            Text(
              folder.isSystem ? 'Suggested • Best Cover' : 'Custom • Best Cover',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: p.inkSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _FannedCollage extends StatelessWidget {
  final List<AssetEntity> assets;

  const _FannedCollage({required this.assets});

  @override
  Widget build(BuildContext context) {
    if (assets.length == 1) {
      return SizedBox.expand(
        child: MediaThumbnail(
          asset: assets[0],
          sizePx: 260,
          borderRadius: BorderRadius.circular(14),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (assets.length >= 3)
              Positioned(
                right: 2,
                top: 8,
                width: w * 0.54,
                height: h - 12,
                child: Transform.rotate(
                  angle: 0.08,
                  child: MediaThumbnail(
                    asset: assets[2],
                    sizePx: 220,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            Positioned(
              right: assets.length >= 3 ? w * 0.16 : 4,
              top: 4,
              width: w * 0.58,
              height: h - 8,
              child: Transform.rotate(
                angle: 0.03,
                child: MediaThumbnail(
                  asset: assets[1],
                  sizePx: 220,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              width: w * 0.64,
              height: h,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x44000000),
                      blurRadius: 10,
                      offset: Offset(2, 2),
                    ),
                  ],
                ),
                child: MediaThumbnail(
                  asset: assets[0],
                  sizePx: 240,
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
