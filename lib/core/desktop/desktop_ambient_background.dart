import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/player/presentation/providers/player_provider.dart';
import 'desktop_backdrop.dart';
import '../design/animation_preference.dart';
import 'desktop_network_image.dart';

/// The desktop window's backdrop.
///
/// It blurs the *cover image itself* (with [ImageFiltered]) rather than the
/// live scene (with [BackdropFilter]). The latter is the expensive path on
/// Windows/Impeller and the project has already been burned by full-screen
/// backdrop filters; blurring a static image once per song is cheap and gives
/// the same "the whole window belongs to this track" effect.
class DesktopAmbientBackground extends ConsumerWidget {
  final Widget child;

  /// Force the wash to be fully opaque, ignoring the OS-material branch.
  ///
  /// The immersive player sets this. Mica is a **window** material, and on a
  /// pushed route the thing behind this widget is another *route's content*
  /// (the shell's sidebar, its「我喜欢」heading, its list), not wallpaper — so
  /// the low-alpha branch that looks right for the shell paints the previous
  /// page through the player. This is also what makes the '/'→'/player' slide
  /// opaque from its first frame instead of showing both pages at once.
  final bool forceOpaque;

  const DesktopAmbientBackground({
    super.key,
    required this.child,
    this.forceOpaque = false,
  });

  /// Key of the root wash.
  ///
  /// `color.a == 1.0` on this box is a correctness property of the immersive
  /// route ("nothing behind may show"), not a decoration, so it is assertable.
  static const Key surfaceKey = Key('desktop-ambient-surface');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final coverUrl = ref.watch(
      playerProvider.select((state) => state.currentSong?.coverUrl),
    );
    final reduceMotion = prefersReducedMotion(context);

    // desktopBackdropActive answers "the OS material is visible behind the
    // client area", and the runner currently says no: frame extension left
    // stale pixels on screen (2026-12-11), so Mica is a title-bar material and
    // this wash stays fully opaque. The low-alpha branch below is therefore
    // dormant on today's runner and kept only for a verified client-area
    // material; with the flag false every value is the pre-Mica constant, so
    // that path stays pixel-identical.
    return ValueListenableBuilder<bool>(
      valueListenable: desktopBackdropActive,
      builder: (context, backdropActive, _) {
        // forceOpaque is a hard override, not a hint: the shell wants the
        // material, a pushed route must never be able to see the route below.
        final active = backdropActive && !forceOpaque;
        return ColoredBox(
          key: surfaceKey,
          color: scheme.surface.withValues(
            alpha: desktopAmbientSurfaceAlpha(backdropActive: active),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: _BrandGradient(backdropActive: active)),
              if (coverUrl != null && coverUrl.trim().isNotEmpty)
                Positioned.fill(
                  child: AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 650),
                    child: RepaintBoundary(
                      key: ValueKey<String>(coverUrl),
                      child: Opacity(
                        // Opacity 1.0 skips the layer entirely, so the
                        // no-backdrop path paints the same tree as before.
                        opacity: desktopAmbientCoverOpacity(
                          backdropActive: active,
                        ),
                        child: ImageFiltered(
                          // 32 rather than 46: the cover is already
                          // downscaled to 640 px and the sigma only has to hide
                          // its edges; a wider blur is the most expensive filter
                          // in the desktop shell and reads the same here.
                          imageFilter: ui.ImageFilter.blur(
                            sigmaX: 32,
                            sigmaY: 32,
                          ),
                          child: DesktopNetworkImage(
                            url: coverUrl,
                            cacheWidth: 640,
                            placeholder: const SizedBox.shrink(),
                            error: const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        for (final alpha in desktopAmbientScrimAlphas(
                          backdropActive: active,
                        ))
                          scheme.surface.withValues(alpha: alpha),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned.fill(child: child),
            ],
          ),
        );
      },
    );
  }
}

class _BrandGradient extends StatelessWidget {
  const _BrandGradient({required this.backdropActive});

  final bool backdropActive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary.withValues(
              alpha: desktopAmbientBrandAlpha(
                0.14,
                backdropActive: backdropActive,
              ),
            ),
            scheme.surface.withValues(alpha: backdropActive ? 0.35 : 1),
            scheme.tertiary.withValues(
              alpha: desktopAmbientBrandAlpha(
                0.08,
                backdropActive: backdropActive,
              ),
            ),
          ],
          stops: const [0, 0.55, 1],
        ),
      ),
    );
  }
}

/// Alpha of the shell's own surface wash.
///
/// 1.0 is the pre-Mica value and keeps the background fully opaque; the lower
/// number is what lets a Mica/Acrylic window material read through the client
/// area. Exposed as functions (rather than inline numbers) so the widget test
/// can assert the two paths without pumping a real window.
double desktopAmbientSurfaceAlpha({required bool backdropActive}) =>
    backdropActive ? 0.55 : 1.0;

/// Opacity applied to the blurred cover behind the shell.
double desktopAmbientCoverOpacity({required bool backdropActive}) =>
    backdropActive ? 0.45 : 1.0;

/// The three gradient alphas of the scrim drawn over the cover.
List<double> desktopAmbientScrimAlphas({required bool backdropActive}) =>
    backdropActive
    ? const <double>[0.30, 0.48, 0.70]
    : const <double>[0.62, 0.86, 1.0];

/// Brand accent alpha for the corner tint.
double desktopAmbientBrandAlpha(double alpha, {required bool backdropActive}) =>
    backdropActive ? alpha * 0.35 : alpha;
