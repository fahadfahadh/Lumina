import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_colors.dart';
import '../bloc/indexing_bloc.dart';

/// Animated pill banner shown at the bottom of the gallery during indexing.
class IndexingProgressBanner extends StatelessWidget {
  const IndexingProgressBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<IndexingBloc, IndexingState>(
      builder: (context, state) {
        final visible =
            state is IndexingRunning || state is IndexingComplete;

        return AnimatedSlide(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          offset: visible ? Offset.zero : const Offset(0, 1.5),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 250),
            opacity: visible ? 1 : 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: _buildContent(context, state),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, IndexingState state) {
    if (state is IndexingRunning) {
      final label = state.total == 0 
          ? state.phase 
          : 'Indexing ${state.done} / ${state.total} photos…';
      return _PillBanner(
        icon: Icons.auto_awesome_rounded,
        label: label,
        trailing: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            value: state.progress,
            color: AppColors.accent,
            backgroundColor: AppColors.accentGlow,
            strokeWidth: 2.5,
          ),
        ),
        onDismiss: () =>
            context.read<IndexingBloc>().add(IndexingPause()),
      );
    }

    if (state is IndexingComplete) {
      return _PillBanner(
        icon: Icons.check_circle_rounded,
        iconColor: AppColors.success,
        label: '${state.total} photos indexed ✓',
      );
    }

    return const SizedBox.shrink();
  }
}

class _PillBanner extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final Widget? trailing;
  final VoidCallback? onDismiss;

  const _PillBanner({
    required this.icon,
    required this.label,
    this.iconColor,
    this.trailing,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor ?? AppColors.accent, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            trailing!,
          ],
          if (onDismiss != null) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onDismiss,
              child: const Icon(Icons.pause_circle_outline_rounded,
                  color: AppColors.textSecondary, size: 20),
            ),
          ],
        ],
      ),
    );
  }
}
