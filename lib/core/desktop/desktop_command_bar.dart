import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../router/player_route.dart';
import 'desktop_tokens.dart';

/// Window-level navigation bar for the desktop shell.
///
/// Why this exists: the desktop chrome used to jump straight from the sidebar to
/// a rounded content plate, so there was no window-level place for "where am I"
/// and "go back". Browser-less desktop apps (Spotify, Apple Music, MusicBee) all
/// carry one, and without it every page had to repeat its own title block.
///
/// It is deliberately **not** an [AppBar]:
/// * no elevation, no scroll tint - it is a fixed 46 dp strip with a hairline,
/// * the search affordance is a read-only pill that navigates to /search (the
///   real field lives there, with its own focus and IME handling),
/// * it never owns business state: every action goes through the router or an
///   existing provider.
class DesktopCommandBar extends StatelessWidget {
  /// Current location, passed in by the shell so tests can render the bar in
  /// isolation without a router.
  final String? path;

  const DesktopCommandBar({super.key, this.path});

  /// Height of the strip. Kept next to the widget (not in the shell) so a page
  /// that wants to align to it can read one constant.
  static const double height = 46;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    // `maybeOf` so the bar can be rendered (and tested) outside a router; a bar
    // without a router simply has no working navigation, which is a preview
    // situation, not a crash.
    final router = GoRouter.maybeOf(context);
    final location =
        path ?? GoRouterState.of(context).uri.path;
    final canPop = router?.canPop() ?? false;

    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.md),
          child: Row(
            children: [
              _BarIconButton(
                icon: Icons.arrow_back,
                tooltip: l.desktopBack,
                onPressed: () {
                  if (router == null) return;
                  if (canPop) {
                    router.pop();
                  } else {
                    router.go('/');
                  }
                },
              ),
              const SizedBox(width: DesktopSpacing.xs),
              Flexible(
                child: Text(
                  _titleFor(location, l),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DesktopText.bodyStrong.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: DesktopSpacing.lg),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: _SearchPill(
                      hint: l.desktopSearchHint,
                      shortcut: 'Ctrl K',
                      onTap: () => router?.go('/search'),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: DesktopSpacing.lg),
              _BarIconButton(
                icon: Icons.settings_outlined,
                tooltip: l.settingsTitle,
                onPressed: () => router?.go('/settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Page title for the command bar.
  ///
  /// Only existing localisation keys are used: this bar must not add hardcoded
  /// Chinese (the i18n budget is a one-way ratchet).
  static String _titleFor(String location, AppLocalizations l) {
    if (location == '/' || location.isEmpty) return l.navDiscover;
    if (location == playerRoutePath) return l.playerNowPlaying;
    if (location.startsWith('/search')) return l.navSearch;
    if (location.startsWith('/library')) return l.navLibrary;
    if (location.startsWith('/downloads')) return l.navDownloads;
    if (location.startsWith('/settings')) return l.settingsTitle;
    if (location.startsWith('/queue')) return l.desktopPlaylistSection;
    if (location.startsWith('/listening-stats')) return l.statsTitle;
    if (location.startsWith('/smart-playlists')) return l.smartPlaylistTitle;
    if (location.startsWith('/likes')) return l.libraryLikes;
    if (location.startsWith('/history')) return l.libraryHistory;
    if (location.startsWith('/local-music')) return l.platformLocal;
    if (location.startsWith('/offline-cache')) return l.cacheTitle;
    if (location.startsWith('/toplists')) return l.navDiscover;
    return l.appTitle;
  }
}

class _BarIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const _BarIconButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        minimumSize: const Size(32, 32),
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _SearchPill extends StatelessWidget {
  final String hint;
  final String shortcut;
  final VoidCallback onTap;

  const _SearchPill({
    required this.hint,
    required this.shortcut,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh.withValues(alpha: 0.55),
      borderRadius: DesktopRadii.mdAll,
      child: InkWell(
        onTap: onTap,
        borderRadius: DesktopRadii.mdAll,
        hoverColor: scheme.onSurface.withValues(alpha: 0.06),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.md),
          child: Row(
            children: [
              Icon(Icons.search, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: DesktopSpacing.sm),
              Expanded(
                child: Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DesktopText.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              _ShortcutHint(label: shortcut),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keyboard-chord hint (for example `Ctrl K`).
///
/// Rendered as a small bordered chip so it reads as a key, and kept in one place
/// so every shortcut hint in the desktop shell looks the same.
class _ShortcutHint extends StatelessWidget {
  final String label;

  const _ShortcutHint({required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Text(
        label,
        style: DesktopText.caption.copyWith(
          color: scheme.onSurfaceVariant,
          fontSize: 10,
          height: 1.2,
        ),
      ),
    );
  }
}
