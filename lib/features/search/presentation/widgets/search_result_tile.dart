import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../objectbox/indexed_photo.dart';

/// Search result tile that loads thumbnail via photo_manager by assetId.
class SearchResultTile extends StatefulWidget {
  final IndexedPhoto photo;
  final VoidCallback onTap;

  const SearchResultTile(
      {super.key, required this.photo, required this.onTap});

  @override
  State<SearchResultTile> createState() => _SearchResultTileState();
}

class _SearchResultTileState extends State<SearchResultTile> {
  AssetEntity? _asset;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final asset = await AssetEntity.fromId(widget.photo.assetId);
    if (mounted) setState(() => _asset = asset);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: Hero(
        tag: 'photo_${widget.photo.assetId}',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_asset != null)
                Image(
                  image: AssetEntityImageProvider(
                    _asset!,
                    isOriginal: false,
                    thumbnailSize: const ThumbnailSize(200, 200),
                  ),
                  fit: BoxFit.cover,
                )
              else
                Container(
                  color: AppColors.surface,
                  child: const Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          color: AppColors.accent, strokeWidth: 1.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
