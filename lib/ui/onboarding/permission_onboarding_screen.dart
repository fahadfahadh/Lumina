import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/lumina_theme.dart';
import '../../core/theme/lumina_tokens.dart';
import '../../data/media/media_gallery_service.dart';
import '../../state/app_providers.dart';
import '../../state/gallery_notifier.dart';

class PermissionOnboardingScreen extends ConsumerStatefulWidget {
  const PermissionOnboardingScreen({super.key});

  @override
  ConsumerState<PermissionOnboardingScreen> createState() =>
      _PermissionOnboardingScreenState();
}

class _PermissionOnboardingScreenState
    extends ConsumerState<PermissionOnboardingScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final AnimationController _glowController;
  bool _requesting = false;
  bool _autoPromptTriggered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat(reverse: true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeAutoPrompt();
    });
  }

  Future<void> _maybeAutoPrompt() async {
    if (!mounted || _autoPromptTriggered) return;
    final gallery = ref.read(galleryProvider);
    if (!gallery.hasPromptedPermission && !gallery.hasAccess) {
      _autoPromptTriggered = true;
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (mounted) {
        await _grantAccess();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _glowController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(galleryProvider.notifier).recheckPermissionOnResume();
    }
  }

  Future<void> _grantAccess() async {
    if (_requesting) return;
    HapticFeedback.mediumImpact();
    setState(() => _requesting = true);
    try {
      await ref.read(galleryProvider.notifier).requestPermissionAndLoad();
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    final gallery = ref.watch(galleryProvider);
    final showDeniedHelp = gallery.hasPromptedPermission &&
        gallery.permission == GalleryPermissionAccess.denied;

    return Scaffold(
      backgroundColor: p.background,
      body: Stack(
        children: [
          AnimatedBuilder(
            animation: _glowController,
            builder: (context, _) {
              final t = _glowController.value;
              return Stack(
                children: [
                  Positioned(
                    top: -110 + (t * 28),
                    left: -70 + (t * 24),
                    child: _GlowOrb(
                      size: 320,
                      color: p.violet.withValues(alpha: 0.24),
                    ),
                  ),
                  Positioned(
                    top: 160 - (t * 24),
                    right: -90,
                    child: _GlowOrb(
                      size: 280,
                      color: p.cyan.withValues(alpha: 0.18),
                    ),
                  ),
                  Positioned(
                    bottom: -90 + (t * 20),
                    left: 30,
                    child: _GlowOrb(
                      size: 300,
                      color: p.gold.withValues(alpha: 0.16),
                    ),
                  ),
                ],
              );
            },
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 28).clamp(0, double.infinity),
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Spacer(flex: 2),
                        Center(
                          child: Container(
                            width: 86,
                            height: 86,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(25),
                              boxShadow: [
                                BoxShadow(
                                  color: p.gold.withValues(alpha: 0.28),
                                  blurRadius: 30,
                                  spreadRadius: 2,
                                ),
                              ],
                              border: Border.all(
                                color: p.gold.withValues(alpha: 0.35),
                                width: 1.5,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: Image.asset(
                                'assets/branding/lumina_icon.png',
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Lumina',
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .headlineLarge
                              ?.copyWith(
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.8,
                              ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'A private, razor-fast AI photo gallery.\nEverything stays strictly on your device.',
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontSize: 14,
                                    height: 1.4,
                                    color: p.inkSecondary,
                                  ),
                        ),
                        const SizedBox(height: 22),
                        _CapabilityRow(
                          icon: Icons.auto_awesome_rounded,
                          accent: p.gold,
                          title: 'CLIP ViT-B/32 Vision AI',
                          subtitle:
                              'Search by concepts, objects, moods, or scenes offline.',
                        ),
                        const SizedBox(height: 10),
                        _CapabilityRow(
                          icon: Icons.layers_clear_rounded,
                          accent: p.cyan,
                          title: 'Zero Photo Copies',
                          subtitle:
                              'Indexes in embedded LanceDB without duplicating files.',
                        ),
                        const SizedBox(height: 10),
                        _CapabilityRow(
                          icon: Icons.folder_special_rounded,
                          accent: p.violet,
                          title: 'Virtual Smart Auto-Folders',
                          subtitle:
                              'Auto-organizes Documents, Scenery, Portraits & custom tags.',
                        ),
                        const Spacer(flex: 3),
                        const SizedBox(height: 16),
                        if (showDeniedHelp) ...[
                          LuminaGlass(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline_rounded,
                                    color: p.gold, size: 19),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Allow Photos & Images access so Lumina can display and index your gallery.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.inkSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: p.prismGradient,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: p.violet.withValues(alpha: 0.30),
                                blurRadius: 22,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ElevatedButton(
                            onPressed: _requesting ? null : _grantAccess,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              foregroundColor: const Color(0xFF0A0B10),
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: _requesting
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Color(0xFF0A0B10),
                                    ),
                                  )
                                : Text(
                                    showDeniedHelp
                                        ? 'Try Permission Prompt Again'
                                        : 'Grant Photo Access',
                                    style: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.1,
                                    ),
                                  ),
                          ),
                        ),
                        if (showDeniedHelp) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: () {
                              ref
                                  .read(mediaGalleryServiceProvider)
                                  .openAppSettings();
                            },
                            icon: Icon(Icons.settings_outlined,
                                size: 17, color: p.inkPrimary),
                            label: Text(
                              'Open System Settings',
                              style: TextStyle(
                                color: p.inkPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          'Images only • No cloud uploads • No video clutter',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _GlowOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}

class _CapabilityRow extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;

  const _CapabilityRow({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    return LuminaGlass(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: BorderRadius.circular(16),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.inkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: p.inkSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
