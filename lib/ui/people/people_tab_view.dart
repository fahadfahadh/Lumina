import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../state/gallery_notifier.dart';
import '../../state/people_notifier.dart';
import 'face_avatar.dart';
import 'person_detail_screen.dart';

class PeopleTabView extends ConsumerWidget {
  const PeopleTabView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.lumina;
    final peopleState = ref.watch(peopleProvider);
    final assetById = ref.watch(galleryProvider.select((g) => g.assetById));

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.glassBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: p.violet.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.face_retouching_natural_rounded,
                        color: p.violet, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          peopleState.isScanning
                              ? 'Scanning Faces ${peopleState.scanned}/${peopleState.total}'
                              : 'Offline Face Grouping',
                          style: TextStyle(
                            color: p.inkPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          peopleState.isScanning
                              ? 'YuNet + SFace INT8 clustering in LanceDB…'
                              : '100% on-device (~10.4 MB) • Name & merge people',
                          style:
                              TextStyle(color: p.inkSecondary, fontSize: 11.5),
                        ),
                        if (peopleState.isScanning && peopleState.total > 0) ...[
                          const SizedBox(height: 7),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: peopleState.scanned / peopleState.total,
                              minHeight: 4,
                              color: p.violet,
                              backgroundColor: p.surfaceElevated,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: peopleState.isScanning
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            ref
                                .read(peopleProvider.notifier)
                                .scanLibraryForFaces(
                                  onlyUnscanned: peopleState.people.isNotEmpty,
                                );
                          },
                    child: Text(
                      peopleState.isScanning
                          ? 'Scanning…'
                          : (peopleState.people.isEmpty ? 'Scan' : 'Update'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (peopleState.people.isEmpty && !peopleState.isScanning)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 42,
                ),
                child: Column(
                  children: [
                    Icon(Icons.people_outline_rounded,
                        size: 56, color: p.inkMuted),
                    const SizedBox(height: 12),
                    Text(
                      'No people grouped yet',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tap "Scan" above to detect & cluster faces privately using YuNet + SFace INT8 right on your phone.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.inkSecondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
            )
          else
            SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final person = peopleState.people[index];
                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PersonDetailScreen(person: person),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        children: [
                          FaceAvatar(
                            asset: assetById[person.coverMediaId],
                            bboxX: person.coverBboxX,
                            bboxY: person.coverBboxY,
                            bboxW: person.coverBboxW,
                            bboxH: person.coverBboxH,
                            size: 82,
                            borderColor: person.isNamed
                                ? p.gold
                                : p.glassBorder.withValues(alpha: 0.9),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            person.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: person.isNamed
                                  ? p.inkPrimary
                                  : p.inkSecondary,
                            ),
                          ),
                          Text(
                            '${person.photoCount} photos',
                            style: TextStyle(fontSize: 11, color: p.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                childCount: peopleState.people.length,
              ),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 10,
                crossAxisSpacing: 8,
                childAspectRatio: 0.78,
              ),
            ),
        ],
      ),
    );
  }
}
