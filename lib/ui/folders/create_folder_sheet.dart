import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../state/smart_folders_notifier.dart';
import 'folder_icons.dart';

class _QuickSuggestion {
  final String name;
  final String hint;
  final String iconName;
  final int colorHex;

  const _QuickSuggestion(this.name, this.hint, this.iconName, this.colorHex);
}

const _quickSuggestions = [
  _QuickSuggestion(
    'Pets & Animals',
    'dogs, cats, birds, cute animals',
    'pets',
    0xFFF48FB1,
  ),
  _QuickSuggestion(
    'Food & Dining',
    'meals, coffee, desserts, restaurant dishes',
    'restaurant',
    0xFFFFB774,
  ),
  _QuickSuggestion(
    'Receipts & Bills',
    'paper receipts, invoices, payment screenshots',
    'receipt_long',
    0xFFE8C58E,
  ),
  _QuickSuggestion(
    'Cars & Bikes',
    'automobiles, motorcycles, vehicles on road',
    'directions_car',
    0xFF7AD7F0,
  ),
  _QuickSuggestion(
    'Architecture',
    'buildings, bridges, skyscrapers, city streets',
    'apartment',
    0xFF9B8CFF,
  ),
  _QuickSuggestion(
    'Travel & Flights',
    'airports, boarding passes, landmarks, vacation',
    'flight',
    0xFF3FD99B,
  ),
];

class CreateFolderSheet extends ConsumerStatefulWidget {
  const CreateFolderSheet({super.key});

  @override
  ConsumerState<CreateFolderSheet> createState() => _CreateFolderSheetState();
}

class _CreateFolderSheetState extends ConsumerState<CreateFolderSheet> {
  final _nameController = TextEditingController();
  final _hintController = TextEditingController();
  String _selectedIcon = 'star';
  int _selectedColor = luminaFolderColors.first;
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _hintController.dispose();
    super.dispose();
  }

  void _applySuggestion(_QuickSuggestion s) {
    HapticFeedback.selectionClick();
    setState(() {
      _nameController.text = s.name;
      _hintController.text = s.hint;
      _selectedIcon = s.iconName;
      _selectedColor = s.colorHex;
      _error = null;
    });
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter a folder name');
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      final created = await ref
          .read(smartFoldersProvider.notifier)
          .createCustomFolder(
            name: name,
            customHint: _hintController.text.trim(),
            iconName: _selectedIcon,
            colorHex: _selectedColor,
          );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 24 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 18),
            Text(
              'New AI Smart Folder',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Creates a virtual folder and rearranges matching photos inside Lumina — zero files moved or copied.',
              style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
            ),
            const SizedBox(height: 16),
            Text(
              'Quick Suggestions',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: p.inkSecondary,
                  ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _quickSuggestions.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final s = _quickSuggestions[index];
                  return ActionChip(
                    avatar: Icon(
                      iconForFolder(s.iconName),
                      size: 16,
                      color: Color(s.colorHex),
                    ),
                    label: Text(s.name),
                    backgroundColor: p.surfaceElevated,
                    side: BorderSide(color: p.glassBorder),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      color: p.inkPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                    onPressed: () => _applySuggestion(s),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: p.inkPrimary),
              decoration: InputDecoration(
                labelText: 'Folder Name',
                hintText: 'e.g. Sunsets, Receipts, Family',
                filled: true,
                fillColor: p.surfaceElevated,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: p.glassBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: p.glassBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Color(_selectedColor), width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _hintController,
              style: TextStyle(color: p.inkPrimary),
              decoration: InputDecoration(
                labelText: 'Visual Hint (optional)',
                hintText: 'Helps CLIP match specific concepts or scenes',
                filled: true,
                fillColor: p.surfaceElevated,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: p.glassBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: p.glassBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Color(_selectedColor), width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Icon & Accent',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: p.inkSecondary,
                  ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: luminaFolderIcons.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final opt = luminaFolderIcons[index];
                  final selected = opt.name == _selectedIcon;
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _selectedIcon = opt.name),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: selected
                            ? Color(_selectedColor).withValues(alpha: 0.20)
                            : p.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? Color(_selectedColor)
                              : p.glassBorder,
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Icon(
                        opt.icon,
                        size: 20,
                        color: selected
                            ? Color(_selectedColor)
                            : p.inkSecondary,
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: luminaFolderColors.map((hex) {
                final selected = hex == _selectedColor;
                return GestureDetector(
                  onTap: () => setState(() => _selectedColor = hex),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Color(hex),
                      shape: BoxShape.circle,
                      border: selected
                          ? Border.all(color: p.inkPrimary, width: 2.5)
                          : null,
                    ),
                  ),
                );
              }).toList(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: p.danger, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 20),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: p.prismGradient,
                borderRadius: BorderRadius.circular(16),
              ),
              child: ElevatedButton(
                onPressed: _creating ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  foregroundColor: const Color(0xFF0A0B10),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: _creating
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF0A0B10),
                        ),
                      )
                    : const Text(
                        'Create & Auto-Format Photos',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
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
