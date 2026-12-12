import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_theme.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../data/lancedb/lancedb_repository.dart';
import '../../state/app_providers.dart';
import '../../state/gallery_notifier.dart';
import '../../state/smart_folders_notifier.dart';
import '../viewer/photo_viewer_screen.dart';
import 'folder_icons.dart';
import 'move_to_folder_sheet.dart';

class SmartFolderDetailScreen extends ConsumerStatefulWidget {
  final SmartFolderRecord folder;

  const SmartFolderDetailScreen({super.key, required this.folder});

  @override
  ConsumerState<SmartFolderDetailScreen> createState() =>
      _SmartFolderDetailScreenState();
}

class _SmartFolderDetailScreenState
    extends ConsumerState<SmartFolderDetailScreen> {
  final Set<String> _selectedIds = {};

  bool get _isSelecting => _selectedIds.isNotEmpty;

  void _toggleSelection(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _confirmDeleteFolder() async {
    final p = context.lumina;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surfaceElevated,
        title: Text('Delete "${widget.folder.name}"?'),
        content: const Text(
          'Photos inside this virtual folder will automatically be re-arranged into your remaining Smart Folders. No images on your phone are deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: p.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete Folder'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await ref
          .read(smartFoldersProvider.notifier)
          .deleteCustomFolder(widget.folder.folderId);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final gallery = ref.watch(galleryProvider);
    final cols = ref.watch(gridColumnsProvider);
    final assets = gallery.assetsForSmartFolder(widget.folder.folderId);
    final accent = Color(widget.folder.colorHex);

    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: _isSelecting
            ? Text('${_selectedIds.length} selected')
            : Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      iconForFolder(widget.folder.iconName),
                      color: accent,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.folder.name,
                          style: const TextStyle(fontSize: 18),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${assets.length} photos • Virtual AI Folder',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.inkSecondary,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
        actions: [
          if (_isSelecting)
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(() => _selectedIds.clear()),
            )
          else if (!widget.folder.isSystem)
            IconButton(
              icon: Icon(Icons.delete_outline_rounded, color: p.danger),
              tooltip: 'Delete Custom Folder',
              onPressed: _confirmDeleteFolder,
            ),
        ],
      ),
      body: Stack(
        children: [
          if (assets.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      iconForFolder(widget.folder.iconName),
                      size: 52,
                      color: accent.withValues(alpha: 0.6),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'No photos matched "${widget.folder.name}" yet',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Photos will appear here automatically as CLIP finishes indexing, or you can move photos manually from Timeline.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: p.inkSecondary),
                    ),
                  ],
                ),
              ),
            )
          else
            GridView.builder(
              padding: EdgeInsets.fromLTRB(
                10,
                8,
                10,
                _isSelecting ? 110 : 32,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 3,
                mainAxisSpacing: 3,
              ),
              itemCount: assets.length,
              itemBuilder: (context, index) {
                final asset = assets[index];
                final selected = _selectedIds.contains(asset.id);
                final rec = gallery.indexedById[asset.id];

                return GestureDetector(
                  onLongPress: () => _toggleSelection(asset.id),
                  onTap: () {
                    if (_isSelecting) {
                      _toggleSelection(asset.id);
                      return;
                    }
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PhotoViewerScreen(
                          assets: assets,
                          initialIndex: index,
                          heroTagPrefix: 'folder_${widget.folder.folderId}',
                        ),
                      ),
                    );
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Hero(
                        tag: 'folder_${widget.folder.folderId}_${asset.id}',
                        child: MediaThumbnail(
                          asset: asset,
                          sizePx: cols <= 2 ? 420 : 280,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      if (rec?.isFavorite ?? false)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Color(0x88000000),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.favorite_rounded,
                              size: 13,
                              color: p.danger,
                            ),
                          ),
                        ),
                      if (rec?.isManualFolder ?? false)
                        Positioned(
                          bottom: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x99000000),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Pinned',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      if (selected)
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            color: accent.withValues(alpha: 0.25),
                            border: Border.all(color: accent, width: 2.5),
                          ),
                          alignment: Alignment.topLeft,
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            Icons.check_circle_rounded,
                            color: accent,
                            size: 20,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          if (_isSelecting)
            Positioned(
              left: 16,
              right: 16,
              bottom: 20,
              child: SafeArea(
                child: LuminaGlass(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _FolderActionButton(
                        icon: Icons.drive_file_move_outlined,
                        label: 'Move Folder',
                        onTap: () async {
                          final ids = _selectedIds.toList(growable: false);
                          final moved =
                              await showModalBottomSheet<SmartFolderRecord>(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => MoveToFolderSheet(
                              mediaIds: ids,
                              currentFolderId: widget.folder.folderId,
                            ),
                          );
                          if (moved != null && mounted) {
                            setState(() => _selectedIds.clear());
                          }
                        },
                      ),
                      _FolderActionButton(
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
                      _FolderActionButton(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete',
                        color: p.danger,
                        onTap: () async {
                          final ids = _selectedIds.toList(growable: false);
                          await ref
                              .read(galleryProvider.notifier)
                              .deleteAssets(ids);
                          if (mounted) {
                            setState(() => _selectedIds.clear());
                          }
                        },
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
}

class _FolderActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const _FolderActionButton({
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: c, size: 22),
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
