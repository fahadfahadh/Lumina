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
  'printed document or receipt',
  'smiling friends together',
  'green mountain landscape',
  'aesthetic dark wallpaper',
  'cute pet or dog',
  'delicious food plate',
  'night city lights',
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

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final search = ref.watch(searchProvider);
    final foldersState = ref.watch(smartFoldersProvider);
    final gallery = ref.watch(galleryProvider);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Search',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 3),
                Text(
                  'Powered by Zento CLIP ViT-B/32 INT8 + LanceDB (${gallery.indexedCount} indexed)',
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
                        hintText: 'Describe a scene, object, text, or mood…',
                        hintStyle: TextStyle(color: p.inkMuted, fontSize: 14.5),
                        border: InputBorder.none,
                        prefixIcon: Icon(
                          Icons.auto_awesome_rounded,
                          color: p.gold,
                        ),
                        suffixIcon: _controller.text.isNotEmpty
                            ? IconButton(
                                icon: Icon(Icons.close_rounded,
                                    color: p.inkSecondary),
                                onPressed: () {
                                  _controller.clear();
                                  ref.read(searchProvider.notifier).setQuery('');
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Folder scope filter
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: const Text('All Folders'),
                          selected: search.folderFilterId == null,
                          showCheckmark: false,
                          selectedColor: p.surfaceElevated,
                          backgroundColor: p.surface,
                          side: BorderSide(
                            color: search.folderFilterId == null
                                ? p.gold
                                : p.glassBorder,
                          ),
                          labelStyle: TextStyle(
                            fontSize: 12,
                            color: search.folderFilterId == null
                                ? p.gold
                                : p.inkSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) => ref
                              .read(searchProvider.notifier)
                              .setFolderFilter(null),
                        ),
                      ),
                      ...foldersState.folders.map((folder) {
                        final selected =
                            search.folderFilterId == folder.folderId;
                        final accent = Color(folder.colorHex);
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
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
                              fontSize: 12,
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
                    'Searching LanceDB vector index…',
                    style: TextStyle(color: p.inkSecondary, fontSize: 13),
                  ),
                ],
              ),
            ),
          )
        else if (search.query.trim().isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 120),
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
                          fontSize: 13,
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
                      gallery.indexedCount == 0
                          ? 'Indexing still in progress'
                          : 'No close visual matches found',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      gallery.indexedCount == 0
                          ? 'Wait a few moments while CLIP encodes your gallery.'
                          : 'Try broader keywords or switch off the folder filter.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: p.inkSecondary),
                    ),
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
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xBD0A0B10),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: p.gold.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              '$pct% match',
                              style: TextStyle(
                                fontSize: 10.5,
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
