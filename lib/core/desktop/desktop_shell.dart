import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'desktop_ambient_background.dart';
import 'desktop_command_bar.dart';
import 'desktop_density.dart';
import 'desktop_shortcuts.dart';
import 'desktop_now_playing_panel.dart';
import 'desktop_page_surface.dart';
import 'desktop_panel_provider.dart';
import 'desktop_player_bar.dart';
import 'desktop_shell_policy.dart';
import 'desktop_sidebar.dart';
import 'desktop_tokens.dart';

/// The desktop application chrome.
///
/// Layout:
/// ```text
/// +--------------------------------------------------------------+
/// | command bar: back / page title / search          settings     |
/// +----------+---------------------------------+-----------------+
/// | sidebar  | rounded content plate           | now playing     |
/// +----------+---------------------------------+-----------------+
/// | player bar (full width)                                       |
/// +--------------------------------------------------------------+
/// ```
///
/// At or above [DesktopShellPolicy.mediumBreakpoint] the right panel is docked;
/// below it the panel is not mounted at all and the sidebar collapses to a rail.
/// The shell never falls back to the phone navigation capsule, so resizing a
/// desktop window cannot resurrect the mobile UI.
class DesktopShell extends ConsumerWidget {
  final Widget child;
  final String? path;

  const DesktopShell({super.key, required this.child, this.path});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = MediaQuery.of(context);
    final view = View.of(context);
    final viewLogicalSize = view.physicalSize / view.devicePixelRatio;
    // Flutter 3.47's Windows embedder can report the physical client size as
    // the logical size while also reporting a >1 device pixel ratio (observed
    // on a 175% display: MediaQuery 1355x832, dpr 1.75, client 1355x832). That
    // makes every logical widget 1.75x too large and clips the right-hand panel.
    // When the reported size is clearly the physical size, lay out against the
    // size the view itself implies.
    final needsSizeCorrection =
        viewLogicalSize.width > 0 &&
        media.size.width > viewLogicalSize.width * 1.05;
    final correctedSize = needsSizeCorrection ? viewLogicalSize : media.size;
    final width = correctedSize.width;
    final panelTab = ref.watch(desktopPanelTabProvider);
    final userCollapsed = ref.watch(desktopSidebarCollapsedProvider);
    final collapsed =
        userCollapsed || width < DesktopShellPolicy.sidebarLabelBreakpoint;
    final showPanel =
        panelTab != null && width >= DesktopShellPolicy.mediumBreakpoint;
    final compactPlayer = width < DesktopShellPolicy.mediumBreakpoint;
    final panelWidth = ref.watch(
      desktopDensityProvider.select((s) => s.panelWidth),
    );

    return MediaQuery(
      data: media.copyWith(size: correctedSize),
      child: ScrollConfiguration(
        // Desktop pages use explicit, styled scrollbars where they need one.
        // The automatic Material scrollbar otherwise paints a second, native-
        // looking track at the bottom of a vertical list.
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: DesktopShortcutScope(
          child: DesktopAmbientBackground(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  children: [
                    DesktopCommandBar(path: path),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DesktopSidebar(
                            collapsed: collapsed,
                            currentPath: path,
                          ),
                          const SizedBox(width: DesktopSpacing.sm),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: DesktopSpacing.xs,
                                bottom: DesktopSpacing.sm,
                              ),
                              child: DesktopPageSurface(child: child),
                            ),
                          ),
                          // The panel is animated rather than inserted, so opening
                          // or closing it no longer makes the content plate jump a
                          // whole 340 dp in one frame. The 8 dp gutter lives inside
                          // the animated box so it collapses with the panel.
                          AnimatedSize(
                            duration: DesktopDurations.panel,
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.centerRight,
                            child: showPanel
                                ? Padding(
                                    padding: const EdgeInsets.only(
                                      left: DesktopSpacing.xs,
                                    ),
                                    child: Row(
                                      children: [
                                        _PanelResizeHandle(
                                          width: panelWidth,
                                          onChanged: (value) => ref
                                              .read(
                                                desktopDensityProvider.notifier,
                                              )
                                              .setPanelWidth(value),
                                        ),
                                        SizedBox(
                                          width: panelWidth,
                                          child: const DesktopNowPlayingPanel(),
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox(width: 0, height: 0),
                          ),
                          const SizedBox(width: DesktopSpacing.sm),
                        ],
                      ),
                    ),
                    DesktopPlayerBar(compact: compactPlayer),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 6 dp drag strip between the content plate and the now-playing panel.
///
/// The panel used to be a fixed 340 dp; dragging it is the desktop-native way to
/// say "give the lyrics more room". The width lives in the density provider so
/// it survives restarts with the density choice.
class _PanelResizeHandle extends StatefulWidget {
  final double width;
  final ValueChanged<double> onChanged;

  const _PanelResizeHandle({required this.width, required this.onChanged});

  @override
  State<_PanelResizeHandle> createState() => _PanelResizeHandleState();
}

class _PanelResizeHandleState extends State<_PanelResizeHandle> {
  bool _hovered = false;
  double _dragStartWidth = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _dragStartWidth = widget.width,
        onHorizontalDragUpdate: (details) {
          // Dragging left widens the panel (it sits on the right edge).
          widget.onChanged(_dragStartWidth - details.delta.dx);
        },
        child: SizedBox(
          width: DesktopSpacing.sm,
          child: Center(
            child: AnimatedContainer(
              duration: DesktopDurations.hover,
              width: 2,
              height: double.infinity,
              color: _hovered
                  ? scheme.primary.withValues(alpha: 0.45)
                  : Colors.transparent,
            ),
          ),
        ),
      ),
    );
  }
}
