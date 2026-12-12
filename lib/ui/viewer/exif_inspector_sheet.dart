import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:exif/exif.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/memory/thumbnail_cache.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../state/gallery_notifier.dart';
import '../../state/smart_folders_notifier.dart';
import '../folders/folder_icons.dart';

class _RgbHistogramData {
  final List<double> r;
  final List<double> g;
  final List<double> b;

  const _RgbHistogramData(this.r, this.g, this.b);
}

class ExifInspectorSheet extends ConsumerStatefulWidget {
  final AssetEntity asset;

  const ExifInspectorSheet({super.key, required this.asset});

  @override
  ConsumerState<ExifInspectorSheet> createState() => _ExifInspectorSheetState();
}

class _ExifInspectorSheetState extends ConsumerState<ExifInspectorSheet> {
  String? _filePath;
  int? _fileBytes;
  Map<String, IfdTag> _exifTags = const {};
  _RgbHistogramData? _histogram;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    try {
      final file = await widget.asset.originFile ?? await widget.asset.file;
      String? path;
      int? len;
      Map<String, IfdTag> tags = const {};
      if (file != null && await file.exists()) {
        path = file.path;
        len = await file.length();
        try {
          final headerBuilder = BytesBuilder(copy: false);
          await for (final chunk in file.openRead(0, 65536)) {
            headerBuilder.add(chunk);
          }
          final headerBytes = headerBuilder.takeBytes();
          if (headerBytes.isNotEmpty) {
            tags = await Isolate.run(() => readExifFromBytes(headerBytes));
          }
        } catch (_) {}
      }

      _RgbHistogramData? hist;
      final thumb = await ThumbnailMemoryCache.instance.loadThumbnail(
        widget.asset,
        size: 160,
      );
      if (thumb != null) {
        hist = _computeHistogram(thumb);
      }

      if (!mounted) return;
      setState(() {
        _filePath = path;
        _fileBytes = len;
        _exifTags = tags;
        _histogram = hist;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  _RgbHistogramData? _computeHistogram(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    const bins = 48;
    final rCounts = List<int>.filled(bins, 0);
    final gCounts = List<int>.filled(bins, 0);
    final bCounts = List<int>.filled(bins, 0);

    for (var y = 0; y < decoded.height; y += 2) {
      for (var x = 0; x < decoded.width; x += 2) {
        final px = decoded.getPixel(x, y);
        final ri = ((px.r.toInt() * (bins - 1)) ~/ 255).clamp(0, bins - 1);
        final gi = ((px.g.toInt() * (bins - 1)) ~/ 255).clamp(0, bins - 1);
        final bi = ((px.b.toInt() * (bins - 1)) ~/ 255).clamp(0, bins - 1);
        rCounts[ri]++;
        gCounts[gi]++;
        bCounts[bi]++;
      }
    }

    var peak = 1;
    for (var i = 0; i < bins; i++) {
      peak = math.max(peak, math.max(rCounts[i], math.max(gCounts[i], bCounts[i])));
    }

    return _RgbHistogramData(
      rCounts.map((c) => c / peak).toList(growable: false),
      gCounts.map((c) => c / peak).toList(growable: false),
      bCounts.map((c) => c / peak).toList(growable: false),
    );
  }

  String _formatSize(int? bytes) {
    if (bytes == null) return '—';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String? _tag(String key) => _exifTags[key]?.printable.trim();

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final gallery = ref.watch(galleryProvider);
    final folders = ref.watch(smartFoldersProvider).folders;
    final rec = gallery.indexedById[widget.asset.id];
    final dateFmt = DateFormat('EEE, MMM d, yyyy • h:mm a');

    final camera = [
      _tag('Image Make'),
      _tag('Image Model'),
    ].where((e) => e != null && e.isNotEmpty).join(' ');

    final exposure = [
      if (_tag('EXIF FNumber') != null) 'f/${_tag('EXIF FNumber')}',
      if (_tag('EXIF ExposureTime') != null) '${_tag('EXIF ExposureTime')}s',
      if (_tag('EXIF ISOSpeedRatings') != null) 'ISO ${_tag('EXIF ISOSpeedRatings')}',
      if (_tag('EXIF FocalLength') != null) '${_tag('EXIF FocalLength')}mm',
    ].join('  •  ');

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.inkMuted.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.asset.title ?? 'Photo Details',
                style: Theme.of(context).textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                dateFmt.format(widget.asset.createDateTime),
                style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
              ),
              const SizedBox(height: 16),
              if (_histogram != null) ...[
                Container(
                  height: 82,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.glassBorder),
                  ),
                  child: CustomPaint(
                    painter: _HistogramPainter(_histogram!),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (folders.isNotEmpty) ...[
                Text(
                  'Virtual AI Smart Folder',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: p.inkSecondary,
                      ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: folders.map((f) {
                    final active = rec?.smartFolderId == f.folderId;
                    final accent = Color(f.colorHex);
                    return ChoiceChip(
                      selected: active,
                      showCheckmark: false,
                      avatar: Icon(
                        iconForFolder(f.iconName),
                        size: 16,
                        color: accent,
                      ),
                      label: Text(f.name),
                      selectedColor: accent.withValues(alpha: 0.18),
                      backgroundColor: p.surfaceElevated,
                      side: BorderSide(color: active ? accent : p.glassBorder),
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: active ? accent : p.inkPrimary,
                      ),
                      onSelected: (_) {
                        ref
                            .read(smartFoldersProvider.notifier)
                            .movePhotosToFolder(
                              [widget.asset.id],
                              f.folderId,
                              isManual: true,
                            );
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.glassBorder),
                  ),
                  child: Column(
                    children: [
                      _MetaRow(
                        label: 'Resolution',
                        value:
                            '${widget.asset.width} × ${widget.asset.height} px',
                      ),
                      _MetaRow(
                        label: 'File Size',
                        value: _formatSize(_fileBytes),
                      ),
                      if (camera.isNotEmpty)
                        _MetaRow(label: 'Camera', value: camera),
                      if (exposure.isNotEmpty)
                        _MetaRow(label: 'Exposure', value: exposure),
                      if (_filePath != null)
                        _MetaRow(label: 'Location', value: _filePath!),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;

  const _MetaRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                color: p.inkPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistogramPainter extends CustomPainter {
  final _RgbHistogramData data;

  _HistogramPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    _drawChannel(canvas, size, data.r, const Color(0x88FF5C77));
    _drawChannel(canvas, size, data.g, const Color(0x8848E59B));
    _drawChannel(canvas, size, data.b, const Color(0x8864C8FF));
  }

  void _drawChannel(
    Canvas canvas,
    Size size,
    List<double> bins,
    Color color,
  ) {
    if (bins.isEmpty) return;
    final path = Path()..moveTo(0, size.height);
    final step = size.width / (bins.length - 1);
    for (var i = 0; i < bins.length; i++) {
      final x = i * step;
      final y = size.height - (bins[i] * size.height);
      path.lineTo(x, y);
    }
    path.lineTo(size.width, size.height);
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _HistogramPainter oldDelegate) =>
      oldDelegate.data != data;
}
