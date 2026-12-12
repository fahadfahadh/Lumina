import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumina_gallery/core/theme/lumina_theme.dart';
import 'package:lumina_gallery/data/media/media_gallery_service.dart';
import 'package:lumina_gallery/state/gallery_notifier.dart';
import 'package:lumina_gallery/ui/onboarding/permission_onboarding_screen.dart';

class _MockDeniedGalleryNotifier extends GalleryNotifier {
  @override
  GalleryState build() => const GalleryState(
        permission: GalleryPermissionAccess.denied,
        hasPromptedPermission: true,
        isLoading: false,
      );
}

void main() {
  testWidgets('PermissionOnboardingScreen renders Lumina branding and CTA',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          galleryProvider.overrideWith(_MockDeniedGalleryNotifier.new),
        ],
        child: MaterialApp(
          theme: LuminaTheme.dark(),
          home: const PermissionOnboardingScreen(),
        ),
      ),
    );

    await tester.pump();
    expect(find.text('Lumina'), findsOneWidget);
    expect(find.text('CLIP ViT-B/32 Vision AI'), findsOneWidget);
    expect(find.text('Zero Photo Copies'), findsOneWidget);
    expect(find.text('Virtual Smart Auto-Folders'), findsOneWidget);
    expect(find.text('Try Permission Prompt Again'), findsOneWidget);
    expect(find.text('Open System Settings'), findsOneWidget);
  });
}
