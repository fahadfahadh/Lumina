import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_theme.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../core/widgets/media_thumbnail.dart';
import '../../state/app_providers.dart';
import '../../state/insights_notifier.dart';
import '../viewer/photo_viewer_screen.dart';

class MemoryStoryScreen extends ConsumerStatefulWidget {
  final LuminaMemory memory;

  const MemoryStoryScreen({super.key, required this.memory});

  @override
  ConsumerState<MemoryStoryScreen> createState() => _MemoryStoryScreenState();
}

class _MemoryStoryScreenState extends ConsumerState<MemoryStoryScreen>
    with SingleTickerProviderStateMixin {
  static const _slideDuration = Duration(milliseconds: 4200);
  late final AnimationController _progressCtrl;
  int _index = 0;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _progressCtrl = AnimationController(vsync: this, duration: _slideDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _goNext();
        }
      });
    if (widget.memory.assets.isNotEmpty) {
      _progressCtrl.forward();
    }
  }

  @override
  void dispose() {
    _progressCtrl.dispose();
    super.dispose();
  }

  void _goNext() {
    if (!mounted) return;
    if (_index < widget.memory.assets.length - 1) {
      setState(() => _index++);
      _progressCtrl
        ..reset()
        ..forward();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _goPrev() {
    if (!mounted) return;
    if (_index > 0) {
      setState(() => _index--);
    }
    _progressCtrl
      ..reset()
      ..forward();
  }

  void _togglePause() {
    HapticFeedback.selectionClick();
    setState(() {
      _paused = !_paused;
      if (_paused) {
        _progressCtrl.stop();
      } else {
        _progressCtrl.forward();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    if (widget.memory.assets.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.transparent),
        body: const Center(
          child: Text(
            'No photos in this memory.',
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }
    final asset = widget.memory.assets[_index.clamp(0, widget.memory.assets.length - 1)];
    final accent = Color(widget.memory.accentHex);

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onLongPressStart: (_) {
          _progressCtrl.stop();
          setState(() => _paused = true);
        },
        onLongPressEnd: (_) {
          setState(() => _paused = false);
          _progressCtrl.forward();
        },
        onTapUp: (details) {
          final w = MediaQuery.of(context).size.width;
          if (details.localPosition.dx < w * 0.32) {
            _goPrev();
          } else {
            _goNext();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Ken Burns animated photo
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              child: AnimatedBuilder(
                key: ValueKey(asset.id),
                animation: _progressCtrl,
                builder: (context, child) {
                  final scale = 1.0 + (_progressCtrl.value * 0.08);
                  return Transform.scale(scale: scale, child: child);
                },
                child: SizedBox.expand(
                  child: MediaThumbnail(
                    asset: asset,
                    sizePx: 960,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),

            // Top & bottom cinematic gradient vignettes
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x99000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0xBB000000),
                    ],
                    stops: [0.0, 0.24, 0.72, 1.0],
                  ),
                ),
              ),
            ),

            // Top progress bars + title
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: _progressCtrl,
                      builder: (context, _) {
                        return Row(
                          children: List.generate(
                            widget.memory.assets.length,
                            (i) {
                              final double fill;
                              if (i < _index) {
                                fill = 1.0;
                              } else if (i == _index) {
                                fill = _progressCtrl.value;
                              } else {
                                fill = 0.0;
                              }
                              return Expanded(
                                child: Container(
                                  height: 3,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white24,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: FractionallySizedBox(
                                    alignment: Alignment.centerLeft,
                                    widthFactor: fill,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: accent,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.25),
                            shape: BoxShape.circle,
                            border: Border.all(color: accent),
                          ),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: accent,
                            size: 17,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.memory.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${widget.memory.subtitle} • ${_index + 1}/${widget.memory.assets.length}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: _togglePause,
                          icon: Icon(
                            _paused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            color: Colors.white,
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Bottom quick action dock
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: SafeArea(
                child: LuminaGlass(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          asset.title ?? 'Memory Moment',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.inkPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          _progressCtrl.stop();
                          await ref
                              .read(mediaGalleryServiceProvider)
                              .shareAssets([asset]);
                          if (mounted && !_paused) {
                            unawaited(_progressCtrl.forward());
                          }
                        },
                        icon: Icon(Icons.share_outlined,
                            size: 18, color: p.gold),
                        label: Text('Share', style: TextStyle(color: p.gold)),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          _progressCtrl.stop();
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => PhotoViewerScreen(
                                assets: widget.memory.assets,
                                initialIndex: _index,
                                heroTagPrefix: 'memory_${widget.memory.id}',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.open_in_full_rounded, size: 16),
                        label: const Text('Inspect'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
