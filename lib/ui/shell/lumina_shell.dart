import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/performance/ui_interaction_gate.dart';
import '../../core/theme/lumina_theme.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../data/media/media_gallery_service.dart';
import '../../state/app_providers.dart';
import '../../state/gallery_notifier.dart';
import '../../state/indexing_controller.dart';
import '../folders/smart_folders_screen.dart';
import '../search/ai_search_screen.dart';
import '../studio/studio_screen.dart';
import '../timeline/timeline_screen.dart';
import '../widgets/lumina_indexing_card.dart';

class LuminaShell extends ConsumerWidget {
  const LuminaShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.lumina;
    final activeTab = ref.watch(activeTabProvider);
    final (showIndexing, isMinimized) = ref.watch(
      indexingProvider.select(
        (idx) => (
          idx.isActive || (idx.phase == IndexingPhase.paused && idx.total > 0),
          idx.isMinimized,
        ),
      ),
    );
    final isLimited = ref.watch(
      galleryProvider.select(
        (g) => g.permission == GalleryPermissionAccess.limited,
      ),
    );
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                if (isLimited)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => ref
                          .read(galleryProvider.notifier)
                          .presentLimitedAccessManager(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: p.gold.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.photo_library_outlined,
                                size: 17, color: p.gold),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Limited photo access • Tap to manage allowed photos',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.inkPrimary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded,
                                size: 18, color: p.gold),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: IndexedStack(
                    index: activeTab,
                    children: const [
                      TimelineScreen(),
                      SmartFoldersScreen(),
                      AiSearchScreen(),
                      StudioScreen(),
                    ],
                  ),
                ),
              ],
            ),

            // Minimized top floating pill or expanded bottom glass indexing card
            if (showIndexing && isMinimized)
              Positioned(
                top: isLimited ? 52 : 8,
                left: 0,
                right: 0,
                child: const LuminaIndexingCard(),
              ),
            if (showIndexing && !isMinimized)
              Positioned(
                left: 0,
                right: 0,
                bottom: 84 + bottomInset,
                child: const LuminaIndexingCard(),
              ),

            // Floating frosted bottom navigation dock
            Positioned(
              left: 16,
              right: 16,
              bottom: 14 + bottomInset,
              child: LuminaGlass(
                borderRadius: BorderRadius.circular(26),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _DockItem(
                      icon: Icons.photo_outlined,
                      activeIcon: Icons.photo_rounded,
                      label: 'Timeline',
                      active: activeTab == 0,
                      onTap: () {
                        UiInteractionGate.instance.notifyInteraction();
                        ref.read(activeTabProvider.notifier).setTab(0);
                      },
                    ),
                    _DockItem(
                      icon: Icons.folder_outlined,
                      activeIcon: Icons.folder_special_rounded,
                      label: 'Folders',
                      active: activeTab == 1,
                      onTap: () {
                        UiInteractionGate.instance.notifyInteraction();
                        ref.read(activeTabProvider.notifier).setTab(1);
                      },
                    ),
                    _DockItem(
                      icon: Icons.auto_awesome_outlined,
                      activeIcon: Icons.auto_awesome_rounded,
                      label: 'AI Search',
                      active: activeTab == 2,
                      onTap: () {
                        UiInteractionGate.instance.notifyInteraction();
                        ref.read(activeTabProvider.notifier).setTab(2);
                      },
                    ),
                    _DockItem(
                      icon: Icons.tune_outlined,
                      activeIcon: Icons.tune_rounded,
                      label: 'Studio',
                      active: activeTab == 3,
                      onTap: () {
                        UiInteractionGate.instance.notifyInteraction();
                        ref.read(activeTabProvider.notifier).setTab(3);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _DockItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? p.gold.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              active ? activeIcon : icon,
              size: 21,
              color: active ? p.gold : p.inkSecondary,
            ),
            if (active) ...[
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: p.gold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
