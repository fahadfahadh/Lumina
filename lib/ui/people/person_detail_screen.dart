import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../data/lancedb/lancedb_repository.dart';
import '../../state/app_providers.dart';
import '../../state/gallery_notifier.dart';
import '../../state/people_notifier.dart';
import '../viewer/photo_viewer_screen.dart';
import 'face_avatar.dart';

class PersonDetailScreen extends ConsumerWidget {
  final PersonClusterRecord person;

  const PersonDetailScreen({super.key, required this.person});

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    PersonClusterRecord current,
  ) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenamePersonDialog(initialName: current.personName),
    );

    if (newName != null && newName.isNotEmpty) {
      await ref
          .read(peopleProvider.notifier)
          .renamePerson(current.clusterId, newName);
    }
  }

  Future<void> _merge(
    BuildContext context,
    WidgetRef ref,
    PersonClusterRecord current,
    List<PersonClusterRecord> others,
  ) async {
    final p = context.lumina;
    final assetById = ref.read(galleryProvider).assetById;
    final target = await showModalBottomSheet<PersonClusterRecord>(
      context: context,
      backgroundColor: p.surfaceElevated,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                'Merge with another person',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: others.length,
                itemBuilder: (_, i) {
                  final other = others[i];
                  return ListTile(
                    leading: FaceAvatar(
                      asset: assetById[other.coverMediaId],
                      bboxX: other.coverBboxX,
                      bboxY: other.coverBboxY,
                      bboxW: other.coverBboxW,
                      bboxH: other.coverBboxH,
                      size: 44,
                    ),
                    title: Text(other.displayName),
                    subtitle: Text('${other.photoCount} photos'),
                    onTap: () => Navigator.of(ctx).pop(other),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (target != null && context.mounted) {
      await ref
          .read(peopleProvider.notifier)
          .mergePeople(current.clusterId, target.clusterId);
      if (context.mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.lumina;
    final peopleState = ref.watch(peopleProvider);
    final current = peopleState.people
            .where((e) => e.clusterId == person.clusterId)
            .firstOrNull ??
        person;
    final others = peopleState.people
        .where((e) => e.clusterId != current.clusterId)
        .toList(growable: false);
    final gallery = ref.watch(galleryProvider);
    final cols = ref.watch(gridColumnsProvider);

    final assets = <AssetEntity>[];
    for (final id in current.mediaIds) {
      final a = gallery.assetById[id];
      if (a != null) assets.add(a);
    }

    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: Row(
          children: [
            FaceAvatar(
              asset: gallery.assetById[current.coverMediaId],
              bboxX: current.coverBboxX,
              bboxY: current.coverBboxY,
              bboxW: current.coverBboxW,
              bboxH: current.coverBboxH,
              size: 38,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    current.displayName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 18),
                  ),
                  Text(
                    '${assets.length} photos • Face Cluster',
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
          IconButton(
            tooltip: 'Rename Person',
            icon: Icon(Icons.edit_outlined, color: p.gold),
            onPressed: () => _rename(context, ref, current),
          ),
          if (others.isNotEmpty)
            IconButton(
              tooltip: 'Merge Duplicate Person',
              icon: const Icon(Icons.merge_rounded),
              onPressed: () => _merge(context, ref, current, others),
            ),
        ],
      ),
      body: assets.isEmpty
          ? Center(
              child: Text(
                'No matching photos available on device.',
                style: TextStyle(color: p.inkSecondary),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 32),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 3,
                mainAxisSpacing: 3,
              ),
              itemCount: assets.length,
              itemBuilder: (context, index) {
                final asset = assets[index];
                return GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PhotoViewerScreen(
                        assets: assets,
                        initialIndex: index,
                        heroTagPrefix: 'person_${current.clusterId}',
                      ),
                    ),
                  ),
                  child: Hero(
                    tag: 'person_${current.clusterId}_${asset.id}',
                    child: MediaThumbnail(
                      asset: asset,
                      sizePx: cols <= 2 ? 420 : 280,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _RenamePersonDialog extends StatefulWidget {
  final String initialName;

  const _RenamePersonDialog({required this.initialName});

  @override
  State<_RenamePersonDialog> createState() => _RenamePersonDialogState();
}

class _RenamePersonDialogState extends State<_RenamePersonDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    return AlertDialog(
      backgroundColor: p.surfaceElevated,
      title: const Text('Name this Person'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          hintText: 'e.g. Mom, Alex, Sarah…',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
