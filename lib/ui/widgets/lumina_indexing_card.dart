import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_theme.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../state/indexing_controller.dart';

/// Aesthetic frosted-glass AI Indexing & Auto-Organization progress overlay.
class LuminaIndexingCard extends ConsumerStatefulWidget {
  const LuminaIndexingCard({super.key});

  @override
  ConsumerState<LuminaIndexingCard> createState() => _LuminaIndexingCardState();
}

class _LuminaIndexingCardState extends ConsumerState<LuminaIndexingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmerCtrl;

  @override
  void initState() {
    super.initState();
    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _shimmerCtrl.dispose();
    super.dispose();
  }

  String _formatEta(Duration? eta) {
    if (eta == null) return 'Calculating…';
    if (eta.inSeconds < 60) return '~${eta.inSeconds}s left';
    final mins = eta.inMinutes;
    final secs = eta.inSeconds % 60;
    return secs > 0 ? '~${mins}m ${secs}s left' : '~${mins}m left';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final idx = ref.watch(indexingProvider);

    final showCard = idx.isActive ||
        (idx.phase == IndexingPhase.paused && idx.total > 0);
    if (!showCard) return const SizedBox.shrink();

    if (idx.isMinimized) {
      final pct = (idx.progress * 100).round();
      return Align(
        alignment: Alignment.topCenter,
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            ref.read(indexingProvider.notifier).toggleMinimized();
          },
          child: LuminaGlass(
            borderRadius: BorderRadius.circular(99),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            border: Border.all(color: p.gold.withValues(alpha: 0.38)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    value: idx.phase == IndexingPhase.indexing
                        ? idx.progress
                        : null,
                    strokeWidth: 2,
                    color: p.gold,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  switch (idx.phase) {
                    IndexingPhase.warmingUpModel => 'Warming up CLIP AI…',
                    IndexingPhase.compacting => 'Compacting LanceDB…',
                    IndexingPhase.paused =>
                      'AI Paused • ${idx.processed}/${idx.total}',
                    _ => 'AI Organizing $pct% • ${idx.processed}/${idx.total}',
                  },
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.inkPrimary,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.expand_more_rounded, size: 16, color: p.gold),
              ],
            ),
          ),
        ),
      );
    }

    final pct = (idx.progress * 100).round();
    final String headline = switch (idx.phase) {
      IndexingPhase.warmingUpModel => 'Initializing CLIP ViT-B/32 Vision AI…',
      IndexingPhase.compacting => 'Compacting LanceDB Vector Store…',
      IndexingPhase.paused => 'AI Organization Paused',
      _ => 'Organizing Gallery • ${idx.processed} of ${idx.total}',
    };

    final String subline = switch (idx.phase) {
      IndexingPhase.warmingUpModel =>
        'Preparing on-device INT8 neural encoders (0 photo copies)',
      IndexingPhase.compacting =>
        'Optimizing local Lance vector fragments for instant search',
      IndexingPhase.paused =>
        '$pct% indexed • Tap Play to continue organizing in background',
      _ =>
        '${idx.photosPerSecond > 0 ? '${idx.photosPerSecond.toStringAsFixed(1)} img/s • ' : ''}${_formatEta(idx.estimatedRemaining)}',
    };

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
        padding: const EdgeInsets.all(1.3),
        decoration: BoxDecoration(
          gradient: p.prismGradient,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: p.violet.withValues(alpha: 0.20),
              blurRadius: 22,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: LuminaGlass(
          borderRadius: BorderRadius.circular(20.7),
          border: Border.all(color: Colors.transparent),
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: idx.currentAsset != null
                          ? MediaThumbnail(
                              asset: idx.currentAsset!,
                              sizePx: 140,
                            )
                          : Container(
                              decoration: BoxDecoration(
                                gradient: p.subtlePrismGradient,
                              ),
                              child: Icon(
                                Icons.auto_awesome_rounded,
                                color: p.gold,
                                size: 22,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: p.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (idx.lastAssignedFolderName != null &&
                      idx.phase == IndexingPhase.indexing)
                    Container(
                      margin: const EdgeInsets.only(right: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Color(idx.lastAssignedFolderColor ?? 0xFFE8C58E)
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: Color(idx.lastAssignedFolderColor ?? 0xFFE8C58E)
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        idx.lastAssignedFolderName!,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(idx.lastAssignedFolderColor ?? 0xFFE8C58E),
                        ),
                      ),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: idx.phase == IndexingPhase.paused
                        ? 'Resume Indexing'
                        : 'Pause Indexing',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      final ctrl = ref.read(indexingProvider.notifier);
                      if (idx.phase == IndexingPhase.paused) {
                        ctrl.resume();
                      } else {
                        ctrl.pause();
                      }
                    },
                    icon: Icon(
                      idx.phase == IndexingPhase.paused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                      color: p.gold,
                      size: 20,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Minimize',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      ref.read(indexingProvider.notifier).toggleMinimized();
                    },
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: p.inkSecondary,
                      size: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  height: 5,
                  child: idx.phase == IndexingPhase.indexing
                      ? RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _shimmerCtrl,
                            builder: (context, _) {
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  ColoredBox(color: p.surfaceElevated),
                                  FractionallySizedBox(
                                    alignment: Alignment.centerLeft,
                                    widthFactor: idx.progress.clamp(0.02, 1.0),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [p.gold, p.violet, p.cyan],
                                          stops: [
                                            0.0,
                                            (0.35 + 0.3 * _shimmerCtrl.value)
                                                .clamp(0.1, 0.9),
                                            1.0,
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        )
                      : LinearProgressIndicator(
                          value: idx.phase == IndexingPhase.paused
                              ? idx.progress
                              : null,
                          backgroundColor: p.surfaceElevated,
                          valueColor: AlwaysStoppedAnimation<Color>(p.gold),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
