import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/library/presentation/providers/my_playlists_provider.dart';
import '../../l10n/l10n.dart';
import '../design/components/app_skeleton.dart';
import '../design/design_tokens.dart';
import '../theme/theme_provider.dart';
import 'desktop_panel_provider.dart';
import 'desktop_shell_policy.dart';
import 'desktop_tokens.dart';

/// Left navigation rail / sidebar of the desktop shell.
///
/// ## What changed (Windows desktop revamp)
///
/// * The four top-level destinations and the library entries are now built from
///   localised labels instead of hardcoded strings.
/// * The user's own playlists are listed here (Spotify-style library rail). They
///   are read from the existing `myPlaylistsProvider` - no new data path, no new
///   request type, and the section degrades to a single line when the list is
///   empty, loading or failed.
/// * The sidebar can actually be collapsed by the user now. The provider existed
///   but had no writer, so a wide window was permanently stuck at 248 dp.
/// * "Play queue" used to write a panel tab even when the panel was hidden by a
///   narrow window, i.e. the click did nothing. It now routes to /queue instead.
/// * The brand block is a home button (it was pure decoration).
class DesktopSidebar extends ConsumerWidget {
  final bool collapsed;
  final String? currentPath;

  const DesktopSidebar({super.key, required this.collapsed, this.currentPath});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final path = currentPath ?? GoRouterState.of(context).uri.path;
    final width = collapsed
        ? DesktopShellPolicy.sidebarCollapsedWidth
        : DesktopShellPolicy.sidebarWidth;
    final windowWidth = MediaQuery.sizeOf(context).width;
    final canToggle = windowWidth >= DesktopShellPolicy.sidebarLabelBreakpoint;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          DesktopSpacing.sm,
          DesktopSpacing.xs,
          DesktopSpacing.xs,
          DesktopSpacing.sm,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 680;
            final navGap = compact ? DesktopSpacing.xs : DesktopSpacing.md;
            final top = <Widget>[
              _Brand(
                collapsed: collapsed,
                canToggle: canToggle,
                onToggle: () {
                  final provider = ref.read(
                    desktopSidebarCollapsedProvider.notifier,
                  );
                  provider.state = !provider.state;
                },
              ),
              SizedBox(height: navGap),
              _NavItem(
                icon: Icons.explore_outlined,
                activeIcon: Icons.explore,
                label: l.navDiscover,
                path: '/',
                selected: path == '/',
                collapsed: collapsed,
              ),
              _NavItem(
                icon: Icons.search,
                activeIcon: Icons.search,
                label: l.navSearch,
                path: '/search',
                selected: path == '/search',
                collapsed: collapsed,
              ),
              _NavItem(
                icon: Icons.library_music_outlined,
                activeIcon: Icons.library_music,
                label: l.navLibrary,
                path: '/library',
                selected: path == '/library',
                collapsed: collapsed,
              ),
              _NavItem(
                icon: Icons.download_outlined,
                activeIcon: Icons.download,
                label: l.navDownloads,
                path: '/downloads',
                selected: path == '/downloads',
                collapsed: collapsed,
              ),
              SizedBox(height: navGap),
              _SectionLabel(l.commonPlaylist, collapsed: collapsed),
              _NavItem(
                icon: Icons.folder_open_outlined,
                activeIcon: Icons.folder_open,
                label: l.platformLocal,
                path: '/local-music',
                selected: path == '/local-music',
                collapsed: collapsed,
              ),
              _NavItem(
                icon: Icons.favorite_border,
                activeIcon: Icons.favorite,
                label: l.libraryLikes,
                path: '/likes',
                selected: path == '/likes',
                collapsed: collapsed,
              ),
              _NavItem(
                icon: Icons.history,
                activeIcon: Icons.history,
                label: l.libraryHistory,
                path: '/history',
                selected: path == '/history',
                collapsed: collapsed,
              ),
              _NavItem(
                icon: Icons.insights_outlined,
                activeIcon: Icons.insights,
                label: l.statsTitle,
                path: '/listening-stats',
                selected: path == '/listening-stats',
                collapsed: collapsed,
              ),
              _NavItem(
                icon: Icons.auto_awesome_outlined,
                activeIcon: Icons.auto_awesome,
                label: l.smartPlaylistTitle,
                path: '/smart-playlists',
                selected: path == '/smart-playlists',
                collapsed: collapsed,
              ),
            ];
            final bottom = <Widget>[
              _NavItem(
                icon: Icons.queue_music,
                activeIcon: Icons.queue_music,
                // `/queue` lives on the root navigator (see app_router.dart), so
                // on a wide window the panel is the better destination: it keeps
                // the library page visible next to the queue.
                label: '播放队列',
                path: '/queue',
                selected: path == '/queue',
                collapsed: collapsed,
                onTap: () {
                  if (windowWidth >= DesktopShellPolicy.mediumBreakpoint) {
                    ref.read(desktopPanelTabProvider.notifier).state =
                        DesktopPanelTab.queue;
                  } else {
                    context.push('/queue');
                  }
                },
              ),
              _NavItem(
                icon: Icons.settings_outlined,
                activeIcon: Icons.settings,
                label: l.settingsTitle,
                path: '/settings',
                selected: path.startsWith('/settings'),
                collapsed: collapsed,
              ),
              SizedBox(height: compact ? DesktopSpacing.xs : DesktopSpacing.sm),
              _ThemeToggle(collapsed: collapsed),
              SizedBox(height: compact ? DesktopSpacing.xs : DesktopSpacing.sm),
              _AccountChip(collapsed: collapsed),
            ];

            // Below a 600-logical-height window the fixed column cannot fit the
            // navigation plus the account block. Compact density (32 px rows, no
            // playlist tree) fits every entry; a scroll view remains as a safety
            // net for even shorter windows.
            if (!compact && !collapsed) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...top,
                  SizedBox(height: DesktopSpacing.xs),
                  const Expanded(child: _PlaylistSection()),
                  ...bottom,
                ],
              );
            }
            final content = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...top,
                SizedBox(height: DesktopSpacing.sm),
                if (!collapsed) const _PlaylistSection(alwaysCompact: true),
                ...bottom,
              ],
            );
            if (compact) {
              return _SidebarDensity(
                compact: true,
                child: constraints.maxHeight < 480
                    ? _SidebarScroll(child: content)
                    : content,
              );
            }
            return _SidebarDensity(compact: false, child: content);
          },
        ),
      ),
    );
  }
}

/// The user's own playlists, rendered as a compact, scrollable list.
///
/// Deliberately reads only [myPlaylistsProvider] (local playlists). Platform
/// playlists live behind a per-platform network load and would turn the sidebar
/// into a request fan-out; they stay on /platform-playlists.
class _PlaylistSection extends ConsumerStatefulWidget {
  /// Compact rendering used by the rail / short window: header + 3 rows, no
  /// scrolling, no "more".
  final bool alwaysCompact;

  const _PlaylistSection({this.alwaysCompact = false});

  @override
  ConsumerState<_PlaylistSection> createState() => _PlaylistSectionState();
}

class _PlaylistSectionState extends ConsumerState<_PlaylistSection> {
  bool _expanded = true;

  static const int _collapsedCount = 3;
  static const int _expandedCount = 12;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final state = ref.watch(myPlaylistsProvider);

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        DesktopSpacing.md,
        DesktopSpacing.sm,
        DesktopSpacing.xs,
        DesktopSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l.desktopPlaylistSection,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DesktopText.caption.copyWith(
                color: scheme.onSurfaceVariant,
                letterSpacing: 0.4,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (!widget.alwaysCompact && state.playlists.length > _collapsedCount)
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: BorderRadius.circular(
                DesignTokens.of(context).tileRadius,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );

    Widget body;
    if (state.isLoading && state.playlists.isEmpty) {
      body = Column(
        children: List<Widget>.generate(
          widget.alwaysCompact ? 2 : 4,
          (index) => const _PlaylistRowSkeleton(),
        ),
      );
    } else if (state.error != null && state.playlists.isEmpty) {
      body = _PlaylistMessage(
        icon: Icons.error_outline,
        text: l.libraryPlaylistLoadFailed,
        onRetry: () => ref.read(myPlaylistsProvider.notifier).load(),
      );
    } else if (state.playlists.isEmpty) {
      body = _PlaylistMessage(
        icon: Icons.queue_music,
        text: l.desktopPlaylistSectionEmpty,
      );
    } else {
      final visible = widget.alwaysCompact || !_expanded
          ? _collapsedCount
          : _expandedCount;
      final items = state.playlists.take(visible).toList();
      final list = Column(
        children: [
          for (final playlist in items)
            _PlaylistRow(
              name: playlist.name,
              songCount: playlist.songCount,
              selected:
                  GoRouterState.of(context).uri.path ==
                  '/playlist/${playlist.platform.name}/${playlist.id}',
              onTap: () => context.go(
                '/playlist/${playlist.platform.name}/${playlist.id}',
              ),
            ),
          if (!widget.alwaysCompact &&
              _expanded &&
              state.playlists.length > visible)
            _PlaylistMessage(
              icon: Icons.more_horiz,
              text: l.desktopPlaylistMore,
              onRetry: () => setState(() => _expanded = false),
            ),
        ],
      );
      body = widget.alwaysCompact
          ? list
          : SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: DesktopSpacing.xs),
              child: list,
            );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: widget.alwaysCompact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (!widget.alwaysCompact) header,
        if (widget.alwaysCompact) header,
        if (widget.alwaysCompact) body else Expanded(child: body),
      ],
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  final String name;
  final int songCount;
  final bool selected;
  final VoidCallback onTap;

  const _PlaylistRow({
    required this.name,
    required this.songCount,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    // The selected row takes the same treatment as `AppChip`'s selected state,
    // so "picked" reads identically in the rail and in a filter row. The row is
    // still 30 dp with its original hit area; only the fill and the ink radius
    // change.
    final radius = BorderRadius.circular(tokens.tileRadius);
    final fill = selected
        ? (tokens.glass
              ? scheme.primaryContainer.withValues(alpha: 0.78)
              : scheme.primaryContainer)
        : Colors.transparent;
    return Material(
      color: fill,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        hoverColor: scheme.onSurface.withValues(alpha: 0.06),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.sm),
          child: Row(
            children: [
              Icon(
                Icons.queue_music,
                size: 15,
                color: selected
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: DesktopSpacing.sm),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DesktopText.caption.copyWith(
                    color: selected
                        ? scheme.onPrimaryContainer
                        : scheme.onSurface,
                  ),
                ),
              ),
              Text(
                l.librarySongCount(songCount),
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistRowSkeleton extends StatelessWidget {
  const _PlaylistRowSkeleton();

  @override
  Widget build(BuildContext context) {
    // The two plates come from the shared skeleton component: same geometry as
    // before (14 dp square + a 10 dp bar), but the fill is the token overlay and
    // there is no third hand-mixed grey in the app.
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: DesktopSpacing.sm, vertical: 6),
      child: Row(
        children: [
          AppSkeleton(height: 14, width: 14, shimmer: false),
          SizedBox(width: DesktopSpacing.sm),
          Expanded(child: AppSkeleton(height: 10, shimmer: false)),
        ],
      ),
    );
  }
}

class _PlaylistMessage extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onRetry;

  const _PlaylistMessage({
    required this.icon,
    required this.text,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onRetry,
      borderRadius: BorderRadius.circular(DesignTokens.of(context).tileRadius),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: DesktopSpacing.sm,
          vertical: DesktopSpacing.xs,
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: scheme.onSurfaceVariant),
            const SizedBox(width: DesktopSpacing.sm),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Short-window fallback: the fixed sidebar column cannot fit every entry at
/// 600 logical px, so the whole sidebar scrolls. A persistent thin thumb makes
/// the overflow discoverable; the global desktop shell disables ordinary
/// scrollbars, so this one is explicit.
class _SidebarScroll extends StatefulWidget {
  final Widget child;

  const _SidebarScroll({required this.child});

  @override
  State<_SidebarScroll> createState() => _SidebarScrollState();
}

class _SidebarDensity extends InheritedWidget {
  final bool compact;

  const _SidebarDensity({required this.compact, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SidebarDensity>()?.compact ??
      false;

  @override
  bool updateShouldNotify(_SidebarDensity oldWidget) =>
      oldWidget.compact != compact;
}

class _SidebarScrollState extends State<_SidebarScroll> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _controller,
      thumbVisibility: true,
      thickness: 3,
      radius: const Radius.circular(3),
      child: SingleChildScrollView(
        controller: _controller,
        child: widget.child,
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  final bool collapsed;
  final bool canToggle;
  final VoidCallback onToggle;

  const _Brand({
    required this.collapsed,
    required this.canToggle,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l10n;

    final brand = Row(
      mainAxisAlignment: collapsed
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [scheme.primary, scheme.tertiary],
            ),
            borderRadius: DesktopRadii.smAll,
          ),
          child: Icon(Icons.graphic_eq, size: 18, color: scheme.onPrimary),
        ),
        if (!collapsed) ...[
          const SizedBox(width: DesktopSpacing.sm),
          Expanded(
            child: Text(
              'Mconnect',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DesktopText.title.copyWith(
                color: scheme.onSurface,
                letterSpacing: -0.3,
              ),
            ),
          ),
        ],
      ],
    );

    if (collapsed) {
      return Tooltip(
        message: canToggle ? l.desktopExpandSidebar : 'Mconnect',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: DesktopSpacing.xs),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: canToggle ? onToggle : () => context.go('/'),
              borderRadius: BorderRadius.circular(
                DesignTokens.of(context).tileRadius,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: brand,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: DesktopSpacing.sm,
        vertical: DesktopSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => context.go('/'),
                borderRadius: BorderRadius.circular(
                  DesignTokens.of(context).tileRadius,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: brand,
                ),
              ),
            ),
          ),
          if (canToggle)
            IconButton(
              tooltip: l.desktopCollapseSidebar,
              onPressed: onToggle,
              icon: const Icon(Icons.keyboard_double_arrow_left, size: 16),
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                minimumSize: const Size(28, 28),
                padding: EdgeInsets.zero,
                foregroundColor: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;
  final bool collapsed;
  const _SectionLabel(this.label, {required this.collapsed});

  @override
  Widget build(BuildContext context) {
    final compact = _SidebarDensity.of(context);
    if (collapsed || compact) {
      return SizedBox(height: compact ? DesktopSpacing.xs : DesktopSpacing.sm);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DesktopSpacing.md,
        DesktopSpacing.xs,
        DesktopSpacing.md,
        2,
      ),
      child: Text(
        label,
        style: DesktopText.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          letterSpacing: 0.4,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final String path;
  final bool selected;
  final bool collapsed;
  final VoidCallback? onTap;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.path,
    required this.selected,
    required this.collapsed,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final compact = _SidebarDensity.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    // Selected rows now sit on `primaryContainer` (the AppChip treatment), so
    // the label/icon use its paired `onPrimaryContainer` — primary text on a
    // primary container is not the M3 pair and loses contrast in dark mode.
    final foreground = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    // Same selected treatment as `AppChip` and the playlist rows: the token's
    // radius, the chip's primary-container fill. Row height, padding and the
    // 2 dp leading indicator are untouched.
    final radius = BorderRadius.circular(tokens.tileRadius);
    final fill = !selected
        ? null
        : tokens.glass
        ? scheme.primaryContainer.withValues(alpha: 0.78)
        : scheme.primaryContainer;
    final contents = Container(
      height: compact ? 30 : 36,
      padding: EdgeInsets.symmetric(
        horizontal: collapsed ? 0 : DesktopSpacing.sm,
      ),
      decoration: BoxDecoration(color: fill, borderRadius: radius),
      child: Row(
        mainAxisAlignment: collapsed
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          // A 2 dp indicator on the leading edge is what makes the selected row
          // readable at a glance without adding a second background layer.
          Container(
            width: 2,
            height: selected ? 16 : 0,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          if (!collapsed) const SizedBox(width: DesktopSpacing.sm - 2),
          Icon(
            selected ? activeIcon : icon,
            size: compact ? 17 : 18,
            color: foreground,
          ),
          if (!collapsed) ...[
            const SizedBox(width: DesktopSpacing.sm),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DesktopText.body.copyWith(
                  color: selected
                      ? scheme.onPrimaryContainer
                      : scheme.onSurface,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    final button = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap ?? () => context.go(path),
        borderRadius: radius,
        hoverColor: scheme.onSurface.withValues(alpha: 0.06),
        child: contents,
      ),
    );

    final padded = Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 0 : 1),
      child: button,
    );

    if (!collapsed) return padded;
    return Tooltip(message: label, child: padded);
  }
}

class _ThemeToggle extends ConsumerWidget {
  final bool collapsed;
  const _ThemeToggle({required this.collapsed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = _SidebarDensity.of(context);
    final mode = ref.watch(themeSettingsProvider.select((s) => s.mode));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final icon = isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined;
    final label = isDark ? '切换到浅色' : '切换到深色';

    final radius = BorderRadius.circular(DesignTokens.of(context).tileRadius);
    final button = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => ref
            .read(themeSettingsProvider.notifier)
            .setMode(isDark ? ThemeMode.light : ThemeMode.dark),
        borderRadius: radius,
        hoverColor: Theme.of(context).colorScheme.onSurface
            .withValues(alpha: 0.06),
        child: Container(
          height: compact ? 30 : 34,
          padding: EdgeInsets.symmetric(
            horizontal: collapsed ? 0 : DesktopSpacing.sm,
          ),
          child: Row(
            mainAxisAlignment: collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: compact ? 17 : 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              if (!collapsed) ...[
                const SizedBox(width: DesktopSpacing.sm),
                Text(
                  mode == ThemeMode.system ? '跟随系统' : label,
                  style: DesktopText.caption.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return collapsed ? Tooltip(message: label, child: button) : button;
  }
}

class _AccountChip extends StatelessWidget {
  final bool collapsed;
  const _AccountChip({required this.collapsed});

  @override
  Widget build(BuildContext context) {
    final compact = _SidebarDensity.of(context);
    final scheme = Theme.of(context).colorScheme;
    final button = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => context.go('/settings/accounts'),
        borderRadius: BorderRadius.circular(
          DesignTokens.of(context).tileRadius,
        ),
        hoverColor: scheme.onSurface.withValues(alpha: 0.06),
        child: Container(
          height: compact ? 34 : 40,
          padding: EdgeInsets.symmetric(
            horizontal: collapsed ? 0 : DesktopSpacing.sm,
          ),
          child: Row(
            mainAxisAlignment: collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: compact ? 12 : 13,
                backgroundColor: scheme.primary.withValues(alpha: 0.16),
                child: Icon(
                  Icons.person_outline,
                  size: compact ? 13 : 15,
                  color: scheme.primary,
                ),
              ),
              if (!collapsed) ...[
                const SizedBox(width: DesktopSpacing.sm),
                Expanded(
                  child: Text(
                    '账号与平台',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DesktopText.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return collapsed ? Tooltip(message: '账号与平台', child: button) : button;
  }
}
