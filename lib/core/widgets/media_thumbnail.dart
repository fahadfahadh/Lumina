import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../memory/thumbnail_cache.dart';
import '../theme/lumina_tokens.dart';

/// Fast, zero-copy MediaStore thumbnail widget backed by [ThumbnailMemoryCache].
class MediaThumbnail extends StatefulWidget {
  final AssetEntity asset;
  final int sizePx;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  const MediaThumbnail({
    super.key,
    required this.asset,
    this.sizePx = 280,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  Uint8List? _bytes;
  bool _loading = true;
  ThumbnailLoadToken? _token;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant MediaThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id ||
        oldWidget.sizePx != widget.sizePx) {
      _resolve();
    }
  }

  @override
  void dispose() {
    _token?.cancel();
    _token = null;
    super.dispose();
  }

  Future<void> _resolve() async {
    _token?.cancel();
    final immediate = ThumbnailMemoryCache.instance.getCached(
      widget.asset.id,
      widget.sizePx,
    );
    if (immediate != null) {
      _token = null;
      if (mounted) {
        setState(() {
          _bytes = immediate;
          _loading = false;
        });
      }
      return;
    }

    final token = ThumbnailLoadToken();
    _token = token;

    if (mounted) {
      setState(() {
        _bytes = null;
        _loading = true;
      });
    }

    final data = await ThumbnailMemoryCache.instance.loadThumbnail(
      widget.asset,
      size: widget.sizePx,
      token: token,
    );
    if (!mounted || token.isCancelled || _token != token) return;
    setState(() {
      _bytes = data;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    Widget content;
    if (_bytes != null) {
      content = Image.memory(
        _bytes!,
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        cacheWidth: widget.sizePx,
      );
    } else if (_loading) {
      content = Container(color: p.surfaceElevated);
    } else {
      content = Container(
        color: p.surfaceElevated,
        alignment: Alignment.center,
        child: Icon(Icons.broken_image_outlined, color: p.inkMuted, size: 22),
      );
    }

    if (widget.borderRadius != null) {
      return ClipRRect(borderRadius: widget.borderRadius!, child: content);
    }
    return content;
  }
}
