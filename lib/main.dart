import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/memory/thumbnail_cache.dart';
import 'core/theme/lumina_theme.dart';
import 'data/media/media_gallery_service.dart';
import 'state/app_providers.dart';
import 'state/gallery_notifier.dart';
import 'ui/onboarding/permission_onboarding_screen.dart';
import 'ui/shell/lumina_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ThumbnailMemoryCache.configureImageCache();

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const LuminaApp(),
    ),
  );
}

class LuminaApp extends ConsumerWidget {
  const LuminaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final (permission, isSplash) = ref.watch(
      galleryProvider.select(
        (g) => (
          g.permission,
          g.permission == GalleryPermissionAccess.unknown && g.isLoading,
        ),
      ),
    );
    final hasAccess = permission == GalleryPermissionAccess.authorized ||
        permission == GalleryPermissionAccess.limited;

    Widget home;
    if (isSplash) {
      home = const _SplashScaffold();
    } else if (!hasAccess) {
      home = const PermissionOnboardingScreen();
    } else {
      home = const LuminaShell();
    }

    return MaterialApp(
      title: 'Lumina',
      debugShowCheckedModeBanner: false,
      theme: LuminaTheme.light(),
      darkTheme: LuminaTheme.dark(),
      themeMode: themeMode,
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        child: home,
      ),
    );
  }
}

class _SplashScaffold extends StatelessWidget {
  const _SplashScaffold();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF08090C),
      body: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Image.asset(
            'assets/branding/lumina_icon.png',
            width: 82,
            height: 82,
          ),
        ),
      ),
    );
  }
}
