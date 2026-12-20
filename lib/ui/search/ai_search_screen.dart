import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../state/gallery_notifier.dart';
import '../../state/search_notifier.dart';
import '../../state/smart_folders_notifier.dart';
import '../viewer/photo_viewer_screen.dart';

const _suggestedQueries = [
  'golden sunset sky',
  'beach sunset -people',
  'WiFi password',
  'printed document or receipt',
  'smiling friends together',
  'green mountain landscape',
  'aesthetic dark wallpaper',
  'night city lights',
];

const _colorSwatches = <(String, Color)>[
  ('Warm', Color(0xFFFF9852)),
  ('Cool', Color(0xFF56C2F6)),
  ('Vibrant', Color(0xFFE056FD)),
  ('Dark', Color(0xFF262A36)),
  ('Light', Color(0xFFE9ECF2)),
  ('Neutral', Color(0xFF9EA4B0)),
];

const _moodFilters = [
  'Minimalist',
  'Warm',
  'Neon Night',
  'Vintage',
  'Food',
  'Pets',
  'Travel',
  'Nature',
  'Architecture',
  'Night',
];

class AiSearchScreen extends ConsumerStatefulWidget {
  const AiSearchScreen({super.key});

  @override
  ConsumerState<AiSearchScreen> createState() => _AiSearchScreenState();
}

class _AiSearchScreenState extends ConsumerState<AiSearchScreen> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _runPreset(String prompt) {
    HapticFeedback.selectionClick();
    _controller.text = prompt;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: prompt.length),
    );
    ref.read(searchProvider.notifier).runImmediate(prompt);
  }

  Future<void> _pickPhotoToSearch() async {
    final p = context.lumina;
    final assets = ref.read(galleryProvider).allAssets.take(90).toList();
    if (assets.isEmpty) return;

    final chosen = await showModalBottomSheet(
      context: context,
      backgroundColor: p.surfaceElevated,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
              child: Row(
                children: [
                  Icon(Icons.image_search_rounded, color: p.gold),
                  const SizedBox(width: 8),
                  Text(
                    'Search by Photo',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                controller: scrollCtrl,
                padding: const EdgeInsets.all(10),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                itemCount: assets.length,
                itemBuilder: (_, i) {
                  final a = assets[i];
                  return GestureDetector(
                    onTap: () => Navigator.of(ctx).pop(a),
                    child: MediaThumbnail(
                      asset: a,
                      sizePx: 200,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );

    if (chosen != null) {
      _controller.clear();
      await ref.read(searchProvider.notifier).searchByPhoto(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final search = ref.watch(searchProvider);
    final foldersState = ref.watch(smartFoldersProvider);
    final indexedCount = ref.watch(galleryProvider.select((g) => g.indexedCount));

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Search',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 3),
                Text(
                  'Hybrid CLIP + OCR + Color + Date • $indexedCount indexed',
                  style: TextStyle(fontSize: 12, color: p.inkSecondary),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    gradient: p.prismGradient,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: p.violet.withValues(alpha: 0.16),
                        blurRadius: 18,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(16.5),
                    ),
                    child: TextField(
                      controller: _controller,
                      style: TextStyle(color: p.inkPrimary, fontSize: 15),
                      textInputAction: TextInputAction.search,
                      onChanged: (v) =>
                          ref.read(searchProvider.notifier).setQuery(v),
                      onSubmitted: (v) =>
                          ref.read(searchProvider.notifier).runImmediate(v),
                      decoration: InputDecoration(
                        hintText: 'Try "beach -people" or text in docs…',
                        hintStyle: TextStyle(color: p.inkMuted, fontSize: 14),
                        border: InputBorder.none,
                        prefixIcon: Icon(
                          Icons.auto_awesome_rounded,
                          color: p.gold,
                        ),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (search.query.isNotEmpty ||
                                _controller.text.isNotEmpty)
                              IconButton(
                                icon: Icon(Icons.close_rounded,
                                    color: p.inkSecondary),
                                onPressed: () {
                                  _controller.clear();
                                  ref.read(searchProvider.notifier).setQuery('');
                                },
                              ),
                            IconButton(
                              tooltip: 'Search by Photo',
                              icon: Icon(Icons.image_search_rounded,
                                  color: p.cyan),
                              onPressed: _pickPhotoToSearch,
                            ),
                          ],
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                ),
                if (search.visualQueryAsset != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.cyan.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 28,
                          height: 28,
                          child: MediaThumbnail(
                            asset: search.visualQueryAsset!,
                            sizePx: 100,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Matching visually similar photos',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.cyan,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.close_rounded,
                              size: 16, color: p.inkSecondary),
                          onPressed: () =>
                              ref.read(searchProvider.notifier).clearVisualQuery(),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                // Folder + Date Range row
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      ...DateRangeFilter.values.map((df) {
                        final selected = search.dateFilter == df;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(df.label),
                            selected: selected,
                            showCheckmark: false,
                            selectedColor: p.surfaceElevated,
                            backgroundColor: p.surface,
                            side: BorderSide(
                              color: selected ? p.cyan : p.glassBorder,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 11.5,
                              color: selected ? p.cyan : p.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                            onSelected: (_) => ref
                                .read(searchProvider.notifier)
                                .setDateFilter(df),
                          ),
                        );
                      }),
                      const SizedBox(width: 6),
                      ...foldersState.folders.map((folder) {
                        final selected =
                            search.folderFilterId == folder.folderId;
                        final accent = Color(folder.colorHex);
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(folder.name),
                            selected: selected,
                            showCheckmark: false,
                            selectedColor: p.surfaceElevated,
                            backgroundColor: p.surface,
                            side: BorderSide(
                              color: selected ? accent : p.glassBorder,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 11.5,
                              color: selected ? accent : p.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                            onSelected: (_) => ref
                                .read(searchProvider.notifier)
                                .setFolderFilter(
                                    selected ? null : folder.folderId),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                // Color palette swatches + mood/tag filter strip
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      ..._colorSwatches.map((sw) {
                        final name = sw.$1;
                        final color = sw.$2;
                        final selected = search.colorBucketFilter == name;
                        return Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ref
                                  .read(searchProvider.notifier)
                                  .setColorFilter(selected ? null : name);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? color.withValues(alpha: 0.22)
                                    : p.surface,
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: selected ? color : p.glassBorder,
                                  width: selected ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 11,
                                    height: 11,
                                    decoration: BoxDecoration(
                                      color: color,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white24,
                                        width: 0.8,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    name,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? p.inkPrimary
                                          : p.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                      ..._moodFilters.map((mood) {
                        final selected = search.moodOrTagFilter == mood;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            label: Text(mood),
                            selected: selected,
                            showCheckmark: false,
                            selectedColor: p.violet.withValues(alpha: 0.20),
                            backgroundColor: p.surface,
                            side: BorderSide(
                              color: selected ? p.violet : p.glassBorder,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 11.5,
                              color: selected ? p.violet : p.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                            onSelected: (_) => ref
                                .read(searchProvider.notifier)
                                .setMoodFilter(selected ? null : mood),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (search.isSearching)
          SliverFillRemaining(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: p.gold),
                  const SizedBox(height: 12),
                  Text(
                    'Searching LanceDB vector & OCR index…',
                    style: TextStyle(color: p.inkSecondary, fontSize: 13),
                  ),
                ],
              ),
            ),
          )
        else if (!search.hasAnyActiveCriteria)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Try searching for',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _suggestedQueries.map((prompt) {
                      return ActionChip(
                        avatar: Icon(Icons.search_rounded,
                            size: 16, color: p.cyan),
                        label: Text(prompt),
                        backgroundColor: p.surface,
                        side: BorderSide(color: p.glassBorder),
                        labelStyle: TextStyle(
                          fontSize: 12.5,
                          color: p.inkPrimary,
                        ),
                        onPressed: () => _runPreset(prompt),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          )
        else if (search.error != null)
          SliverFillRemaining(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  search.error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.danger),
                ),
              ),
            ),
          )
        else if (search.results.isEmpty)
          SliverFillRemaining(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.image_search_rounded,
                        size: 52, color: p.inkMuted),
                    const SizedBox(height: 12),
                    Text(
                      indexedCount == 0
                          ? 'Indexing still in progress'
                          : 'No matching photos found',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      indexedCount == 0
                          ? 'Wait a few moments while CLIP encodes your gallery.'
                          : 'Try broader keywords or clear active color/date filters.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: p.inkSecondary),
                    ),
                    if (search.hasAnyActiveCriteria) ...[
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () {
                          _controller.clear();
                          ref.read(searchProvider.notifier).clearAllFilters();
                        },
                        child: Text('Clear all filters',
                            style: TextStyle(color: p.gold)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 125),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = search.results[index];
                  final resultAssets =
                      search.results.map((e) => e.asset).toList(growable: false);
                  final pct = (item.similarity * 100).clamp(0, 99).round();

                  return GestureDetector(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PhotoViewerScreen(
                            assets: resultAssets,
                            initialIndex: index,
                            heroTagPrefix: 'search',
                          ),
                        ),
                      );
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Hero(
                          tag: 'search_${item.asset.id}',
                          child: MediaThumbnail(
                            asset: item.asset,
                            sizePx: 300,
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        Positioned(
                          left: 6,
                          right: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xC80A0B10),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: (item.isOcrMatch ? p.cyan : p.gold)
                                    .withValues(alpha: 0.50),
                              ),
                            ),
                            child: Text(
                              item.isOcrMatch ? 'Text match' : '$pct% match',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: item.isOcrMatch ? p.cyan : p.gold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
                childCount: search.results.length,
              ),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
            ),
          ),
      ],
    );
  }
}
