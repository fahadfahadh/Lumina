import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../data/media/media_gallery_service.dart';
import '../../state/app_providers.dart';
import '../../state/gallery_notifier.dart';
import '../../state/indexing_controller.dart';
import '../../state/insights_notifier.dart';
import '../../state/smart_folders_notifier.dart';
import '../cleanup/cleanup_advisor_screen.dart';

class StudioScreen extends ConsumerWidget {
  const StudioScreen({super.key});

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.lumina;
    final gallery = ref.watch(galleryProvider);
    final indexing = ref.watch(indexingProvider);
    final themeMode = ref.watch(themeModeProvider);
    final cols = ref.watch(gridColumnsProvider);
    final foldersCount = ref.watch(smartFoldersProvider).folders.length;
    final insightsState = ref.watch(insightsProvider);
    final insightsNotifier = ref.read(insightsProvider.notifier);
    final blurryCount = insightsNotifier.blurryAssets(gallery.allAssets).length;
    final screenshotCount =
        insightsNotifier.screenshotAssets(gallery.allAssets).length;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 125),
      children: [
        Text('Studio', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 3),
        Text(
          'On-device CLIP AI, LanceDB storage telemetry & preferences',
          style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
        ),
        const SizedBox(height: 18),

        // Zero-Copy Storage Proof Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.gold.withValues(alpha: 0.30)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                p.gold.withValues(alpha: 0.12),
                p.violet.withValues(alpha: 0.06),
                p.surface,
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.shield_outlined, color: p.gold, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'Zero-Copy Storage Architecture',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'Copied Images',
                      value: '0 B',
                      accent: p.success,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatTile(
                      label: 'LanceDB Size',
                      value: _formatBytes(gallery.lancedbStorageBytes),
                      accent: p.cyan,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatTile(
                      label: 'Indexed',
                      value: '${gallery.indexedCount}',
                      accent: p.gold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Photos remain in your device MediaStore. Lumina stores only 512-D INT8 CLIP vectors and lightweight metadata in embedded Rust LanceDB across $foldersCount Smart Folders.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: p.inkSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // AI Cleanup Advisor Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.cyan.withValues(alpha: 0.28)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.cleaning_services_rounded, color: p.cyan, size: 21),
                  const SizedBox(width: 8),
                  Text(
                    'AI Cleanup Advisor',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'Duplicates',
                      value: '${insightsState.duplicateGroups.length}',
                      accent: p.gold,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatTile(
                      label: 'Blurry',
                      value: '$blurryCount',
                      accent: p.danger,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatTile(
                      label: 'Docs/Shots',
                      value: '$screenshotCount',
                      accent: p.cyan,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CleanupAdvisorScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                label: const Text('Review Duplicates, Blurry & Screenshots'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // AI Engine & Indexing Controls
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.glassBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.memory_rounded, color: p.violet, size: 21),
                  const SizedBox(width: 8),
                  Text(
                    'CLIP ViT-B/32 INT8 ONNX Engine',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (indexing.total > 0) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: indexing.phase == IndexingPhase.complete
                        ? 1.0
                        : indexing.progress,
                    minHeight: 7,
                    backgroundColor: p.surfaceElevated,
                    valueColor: AlwaysStoppedAnimation<Color>(p.gold),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  switch (indexing.phase) {
                    IndexingPhase.warmingUpModel =>
                      'Initializing CLIP ViT-B/32 Vision AI…',
                    IndexingPhase.indexing =>
                      'Embedding ${indexing.processed} of ${indexing.total} photos…',
                    IndexingPhase.compacting =>
                      'Compacting LanceDB fragments…',
                    IndexingPhase.paused =>
                      'Paused at ${indexing.processed} of ${indexing.total}',
                    IndexingPhase.complete =>
                      'All ${gallery.indexedCount} photos indexed & ready',
                    IndexingPhase.idle => 'Ready to index new photos',
                  },
                  style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
                ),
                const SizedBox(height: 14),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (indexing.phase == IndexingPhase.indexing)
                    OutlinedButton.icon(
                      onPressed: () =>
                          ref.read(indexingProvider.notifier).pause(),
                      icon: const Icon(Icons.pause_rounded, size: 18),
                      label: const Text('Pause'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: () =>
                          ref.read(indexingProvider.notifier).resume(),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Sync New'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      HapticFeedback.mediumImpact();
                      final res = await ref
                          .read(smartFoldersProvider.notifier)
                          .autoFormatAllPhotos();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Auto-Formatted ${res.reclassified} photos',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                    label: const Text('Auto-Format'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await ref
                          .read(galleryProvider.notifier)
                          .compactDatabase();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('LanceDB compacted cleanly'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.compress_rounded, size: 18),
                    label: const Text('Compact DB'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        ref.read(indexingProvider.notifier).rebuildAll(),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Re-Index All'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Appearance & Permissions
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.glassBorder),
          ),
          child: Column(
            children: [
              SwitchListTile(
                secondary: Icon(
                  themeMode == ThemeMode.dark
                      ? Icons.dark_mode_rounded
                      : Icons.light_mode_rounded,
                  color: p.gold,
                ),
                title: const Text('Obsidian Dark Theme'),
                subtitle: Text(
                  themeMode == ThemeMode.dark
                      ? 'Obsidian Dark active'
                      : 'Pearl Light active',
                  style: TextStyle(fontSize: 12, color: p.inkSecondary),
                ),
                value: themeMode == ThemeMode.dark,
                onChanged: (_) {
                  HapticFeedback.selectionClick();
                  ref.read(themeModeProvider.notifier).toggle();
                },
              ),
              Divider(height: 1, color: p.glassBorder),
              ListTile(
                leading: Icon(Icons.grid_on_rounded, color: p.cyan),
                title: const Text('Default Grid Density'),
                subtitle: Text(
                  '$cols columns per row (also pinch Timeline to zoom)',
                  style: TextStyle(fontSize: 12, color: p.inkSecondary),
                ),
                trailing: DropdownButton<int>(
                  value: cols,
                  underline: const SizedBox.shrink(),
                  dropdownColor: p.surfaceElevated,
                  items: [2, 3, 4, 5]
                      .map(
                        (c) => DropdownMenuItem(
                          value: c,
                          child: Text('$c cols'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      ref.read(gridColumnsProvider.notifier).setColumns(v);
                    }
                  },
                ),
              ),
              if (gallery.permission == GalleryPermissionAccess.limited) ...[
                Divider(height: 1, color: p.glassBorder),
                ListTile(
                  leading: Icon(Icons.photo_library_outlined, color: p.gold),
                  title: const Text('Manage Selected Photos'),
                  subtitle: Text(
                    'Limited access granted — add or change permitted photos',
                    style: TextStyle(fontSize: 12, color: p.inkSecondary),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => ref
                      .read(galleryProvider.notifier)
                      .presentLimitedAccessManager(),
                ),
              ],
              Divider(height: 1, color: p.glassBorder),
              ListTile(
                leading: Icon(Icons.security_rounded, color: p.inkSecondary),
                title: const Text('System Photo Permissions'),
                subtitle: Text(
                  gallery.permission == GalleryPermissionAccess.authorized
                      ? 'Full Images Access Granted'
                      : 'Partial Images Access Granted',
                  style: TextStyle(fontSize: 12, color: p.inkSecondary),
                ),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () =>
                    ref.read(mediaGalleryServiceProvider).openAppSettings(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _StatTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: accent,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: p.inkSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
