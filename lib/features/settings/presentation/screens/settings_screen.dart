import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../main.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final box = globalStore.photoBox;
    final count = box.count();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Settings'),
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Index Stats ────────────────────────────────────────────────
          _SectionHeader('Photo Index'),
          _SettingsTile(
            icon: Icons.photo_library_outlined,
            title: 'Indexed Photos',
            subtitle: '$count photos in AI index',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.accentGlow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$count',
                style: const TextStyle(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _SettingsTile(
            icon: Icons.refresh_rounded,
            title: 'Re-embed Photos',
            subtitle: 'Reset AI embeddings — keeps metadata, re-runs AI on all photos',
            onTap: () => _confirmReembed(context),
          ),
          const SizedBox(height: 8),
          _SettingsTile(
            icon: Icons.delete_sweep_rounded,
            title: 'Clear Full Index',
            subtitle: 'Delete all indexed data and start completely fresh',
            onTap: () => _confirmReindex(context),
            iconColor: AppColors.error,
          ),

          const SizedBox(height: 24),

          // ── Storage ───────────────────────────────────────────────────
          _SectionHeader('Storage'),
          _SettingsTile(
            icon: Icons.cleaning_services_rounded,
            title: 'Clear Thumbnail Cache',
            subtitle: 'Frees temporary photo files created by photo_manager',
            onTap: () async {
              await PhotoManager.clearFileCache();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Thumbnail cache cleared')),
                );
              }
            },
          ),

          const SizedBox(height: 24),

          // ── About ─────────────────────────────────────────────────────
          _SectionHeader('About'),
          _SettingsTile(
            icon: Icons.auto_awesome_rounded,
            title: 'Photo AI',
            subtitle: 'v2.0.0 · MobileCLIP-S0 + Real CLIP BPE Tokenizer',
            iconColor: AppColors.accent,
          ),
          _SettingsTile(
            icon: Icons.memory_rounded,
            title: 'AI Model',
            subtitle: 'MobileCLIP-S0 · OpenCLIP normalization · Offline',
          ),
          _SettingsTile(
            icon: Icons.text_fields_rounded,
            title: 'Text Tokenizer',
            subtitle: 'CLIP BPE (vocab.json + merges.txt) — accurate semantic search',
          ),
        ],
      ),
    );
  }

  /// Resets embeddingVersion to 0 on all photos — keeps metadata (dates, EXIF)
  /// but forces AI re-embedding on the next indexing run.
  void _confirmReembed(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Re-embed Photos',
            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        content: const Text(
          'This resets all AI embeddings so they are regenerated with the latest model on your next index run. Metadata (dates, EXIF) is kept.\n\nTap ✦ in the gallery to start re-indexing.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.accent),
            onPressed: () {
              final box = globalStore.photoBox;
              final all = box.getAll();
              for (final p in all) {
                p.embeddingVersion = 0;
                p.embedding = null;
              }
              box.putMany(all);
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Embeddings reset. Tap ✦ in gallery to re-index.'),
                  duration: Duration(seconds: 4),
                ),
              );
            },
            child: const Text('Reset & Re-embed'),
          ),
        ],
      ),
    );
  }

  void _confirmReindex(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Clear Full Index',
            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        content: const Text(
          'This will delete ALL indexed data including metadata, EXIF and embeddings. Everything will be re-scanned from scratch. This cannot be undone.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () {
              globalStore.photoBox.removeAll();
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Index cleared. Tap ✦ in gallery to re-index.'),
                  duration: Duration(seconds: 4),
                ),
              );
            },
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4, left: 4),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          color: AppColors.textTertiary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconColor,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.surfaceBorder),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon,
                  color: iconColor ?? AppColors.textSecondary, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14)),
                  const SizedBox(height: 3),
                  Text(subtitle,
                      style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12)),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ] else if (onTap != null) ...[
              const Icon(Icons.chevron_right_rounded,
                  color: AppColors.textTertiary, size: 20),
            ],
          ],
        ),
      ),
    );
  }
}
