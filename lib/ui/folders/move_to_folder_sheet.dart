import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../state/smart_folders_notifier.dart';
import 'folder_icons.dart';

class MoveToFolderSheet extends ConsumerWidget {
  final List<String> mediaIds;
  final String? currentFolderId;

  const MoveToFolderSheet({
    super.key,
    required this.mediaIds,
    this.currentFolderId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.lumina;
    final foldersState = ref.watch(smartFoldersProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 16),
            Text(
              'Move ${mediaIds.length} ${mediaIds.length == 1 ? 'Photo' : 'Photos'} to Virtual Folder',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Rearranges inside Lumina without copying or altering files on disk.',
              style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: foldersState.folders.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final folder = foldersState.folders[index];
                  final isCurrent = folder.folderId == currentFolderId;
                  final accent = Color(folder.colorHex);
                  return ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: isCurrent ? accent : p.glassBorder,
                      ),
                    ),
                    tileColor: p.surfaceElevated,
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        iconForFolder(folder.iconName),
                        color: accent,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      folder.name,
                      style: TextStyle(
                        color: p.inkPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      folder.isSystem ? 'Suggested AI Folder' : 'Custom Folder',
                      style: TextStyle(fontSize: 12, color: p.inkSecondary),
                    ),
                    trailing: isCurrent
                        ? Icon(Icons.check_circle_rounded, color: accent)
                        : Icon(Icons.chevron_right_rounded, color: p.inkMuted),
                    onTap: () async {
                      HapticFeedback.selectionClick();
                      await ref
                          .read(smartFoldersProvider.notifier)
                          .movePhotosToFolder(
                            mediaIds,
                            folder.folderId,
                            isManual: true,
                          );
                      if (context.mounted) {
                        Navigator.of(context).pop(folder);
                      }
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
