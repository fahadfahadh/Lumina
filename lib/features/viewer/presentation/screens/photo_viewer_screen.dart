import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../objectbox/indexed_photo.dart';
import '../../../../main.dart';
import '../../../indexing/data/datasources/exif_datasource.dart';
// ignore: depend_on_referenced_packages
import '../../../../objectbox.g.dart';

class PhotoViewerScreen extends StatefulWidget {
  final String assetId;
  const PhotoViewerScreen({super.key, required this.assetId});

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen>
    with SingleTickerProviderStateMixin {
  AssetEntity? _asset;
  Uint8List? _imageData;
  bool _showOverlay = true;
  bool _loadingFull = true;
  IndexedPhoto? _indexedPhoto;
  final _exif = ExifDatasource();

  late AnimationController _overlayCtrl;
  late Animation<double> _overlayAnim;

  @override
  void initState() {
    super.initState();
    _overlayCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
    _overlayAnim =
        CurvedAnimation(parent: _overlayCtrl, curve: Curves.easeInOut);

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _load();
  }

  Future<void> _load() async {
    _asset = await AssetEntity.fromId(widget.assetId);
    if (_asset == null) return;

    // Load full-resolution image
    final file = await _asset!.originFile;
    if (file != null && mounted) {
      final bytes = await file.readAsBytes();
      setState(() {
        _imageData = bytes;
        _loadingFull = false;
      });
    }

    // Fetch indexed metadata from ObjectBox
    final results = globalStore.photoBox
        .query(IndexedPhoto_.assetId.equals(widget.assetId))
        .build()
        .find();
    if (results.isNotEmpty && mounted) {
      setState(() => _indexedPhoto = results.first);
    }
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _overlayCtrl.dispose();
    super.dispose();
  }

  void _toggleOverlay() {
    setState(() => _showOverlay = !_showOverlay);
    _showOverlay ? _overlayCtrl.forward() : _overlayCtrl.reverse();
  }

  Future<void> _sharePhoto() async {
    final file = await _asset?.originFile;
    if (file == null) return;
    await Share.shareXFiles([XFile(file.path)], text: 'Shared from Photo AI');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: _toggleOverlay,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // ── Full-resolution image ────────────────────────────────────
            if (_imageData != null)
              InteractiveViewer(
                minScale: 0.8,
                maxScale: 6.0,
                child: Hero(
                  tag: 'photo_${widget.assetId}',
                  child: Image.memory(_imageData!, fit: BoxFit.contain),
                ),
              )
            else
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // preview thumbnail while full image loads
                    if (_asset != null)
                      Image(
                        image: AssetEntityImageProvider(
                          _asset!,
                          isOriginal: false,
                          thumbnailSize: const ThumbnailSize(600, 600),
                        ),
                        fit: BoxFit.contain,
                      ),
                    if (_loadingFull)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator(
                            color: AppColors.accent, strokeWidth: 2),
                      ),
                  ],
                ),
              ),

            // ── Top overlay (back + title) ───────────────────────────────
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: FadeTransition(
                opacity: _overlayAnim,
                child: Container(
                  padding: EdgeInsets.only(
                    top: MediaQuery.of(context).padding.top + 8,
                    left: 8,
                    right: 16,
                    bottom: 16,
                  ),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.black87, Colors.transparent],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_ios_new_rounded,
                            color: Colors.white, size: 20),
                        onPressed: () => context.pop(),
                      ),
                      const Spacer(),
                      Text(
                        _asset?.title ?? '',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // ── Bottom overlay (share + info) ────────────────────────────
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: FadeTransition(
                opacity: _overlayAnim,
                child: Container(
                  padding: EdgeInsets.only(
                    top: 24,
                    left: 16,
                    right: 16,
                    bottom: MediaQuery.of(context).padding.bottom + 16,
                  ),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.transparent, Colors.black87],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _ActionButton(
                        icon: Icons.share_rounded,
                        label: 'Share',
                        onTap: _sharePhoto,
                      ),
                      _ActionButton(
                        icon: Icons.info_outline_rounded,
                        label: 'Info',
                        onTap: () => _showExifSheet(context),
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

  void _showExifSheet(BuildContext context) {
    final rawJson = _indexedPhoto?.exifJson;
    final raw = _exif.fromJson(rawJson);
    final displayMap = _exif.toDisplayMap(raw);

    // Add basic PhotoManager fields
    if (_asset != null) {
      displayMap['Resolution'] =
          '${_asset!.width} × ${_asset!.height}';
      displayMap['Date'] = _asset!.createDateTime.toLocal().toString().split('.').first;
      displayMap['Album'] = _asset!.relativePath ?? '-';
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.5,
        maxChildSize: 0.9,
        minChildSize: 0.3,
        expand: false,
        builder: (_, controller) => Container(
          decoration: const BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.surfaceBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Photo Info',
                      style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: displayMap.isEmpty
                    ? const Center(
                        child: Text('No metadata available',
                            style: TextStyle(color: AppColors.textSecondary)))
                    : ListView(
                        controller: controller,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        children: displayMap.entries.map((e) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 120,
                                  child: Text(
                                    e.key,
                                    style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    e.value,
                                    style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(25),
              border: Border.all(color: Colors.white24),
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
          const SizedBox(height: 6),
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }
}
