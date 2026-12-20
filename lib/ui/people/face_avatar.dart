import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';

/// Circular avatar that zooms & centers cleanly on a detected face bounding box.
class FaceAvatar extends StatelessWidget {
  final AssetEntity? asset;
  final double bboxX;
  final double bboxY;
  final double bboxW;
  final double bboxH;
  final double size;
  final Color? borderColor;

  const FaceAvatar({
    super.key,
    required this.asset,
    required this.bboxX,
    required this.bboxY,
    required this.bboxW,
    required this.bboxH,
    this.size = 76,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final cx = (bboxX + bboxW * 0.5).clamp(0.05, 0.95);
    final cy = (bboxY + bboxH * 0.5).clamp(0.05, 0.95);
    final zoom = (0.72 / (bboxW.clamp(0.16, 0.85))).clamp(1.2, 3.0);

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2.2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: borderColor ?? p.gold.withValues(alpha: 0.55),
          width: 2,
        ),
      ),
      child: ClipOval(
        child: asset == null
            ? Container(
                color: p.surfaceElevated,
                child: Icon(Icons.person_rounded, color: p.inkMuted, size: size * 0.45),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  return Transform.scale(
                    scale: zoom,
                    alignment: Alignment(cx * 2 - 1, cy * 2 - 1),
                    child: MediaThumbnail(
                      asset: asset!,
                      sizePx: 260,
                      fit: BoxFit.cover,
                    ),
                  );
                },
              ),
      ),
    );
  }
}
