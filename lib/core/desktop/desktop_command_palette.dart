import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/player/presentation/providers/player_provider.dart';
import '../../l10n/l10n.dart';
import '../design/components/app_surface.dart';
import '../design/design_tokens.dart';
import '../router/player_route.dart';
import 'desktop_panel_provider.dart';
import 'desktop_tokens.dart';

/// One row of the desktop command palette.
class DesktopCommand {
  final String id;
  final String label;
  final String? hint;
  final IconData icon;
  final void Function(BuildContext context, WidgetRef ref) run;
  final bool Function(WidgetRef ref)? isChecked;

  const DesktopCommand({
    required this.id,
    required this.label,
    required this.icon,
    required this.run,
    this.hint,
    this.isChecked,
  });
}

/// The command palette (Ctrl+K).
///
/// Windows apps converge on this pattern because it replaces a menu tree with a
/// keyboard-first list: type three letters, press Enter, done. Every entry here
/// is a **router call or an existing provider method** — the palette never owns
/// business state.
Future<void> showDesktopCommandPalette(
  BuildContext context,
  WidgetRef ref,
) {
  return showDialog<void>(
    context: context,
    barrierColor: DesignTokens.of(context).scrim,
    builder: (_) => const _CommandPaletteDialog(),
  );
}

class _CommandPaletteDialog extends ConsumerStatefulWidget {
  const _CommandPaletteDialog();

  @override
  ConsumerState<_CommandPaletteDialog> createState() =>
      _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends ConsumerState<_CommandPaletteDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  int _active = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<DesktopCommand> _commands(BuildContext context) {
    final l = context.l10n;
    final router = GoRouter.of(context);
    void go(String path) {
      Navigator.of(context).pop();
      router.go(path);
    }

    final player = ref.read(playerProvider.notifier);
    return <DesktopCommand>[
      DesktopCommand(
        id: 'search',
        label: l.navSearch,
        hint: 'Ctrl F',
        icon: Icons.search,
        run: (_, _) => go('/search'),
      ),
      DesktopCommand(
        id: 'discover',
        label: l.navDiscover,
        icon: Icons.explore_outlined,
        run: (_, _) => go('/'),
      ),
      DesktopCommand(
        id: 'library',
        label: l.navLibrary,
        icon: Icons.library_music_outlined,
        run: (_, _) => go('/library'),
      ),
      DesktopCommand(
        id: 'downloads',
        label: l.navDownloads,
        icon: Icons.download_outlined,
        run: (_, _) => go('/downloads'),
      ),
      DesktopCommand(
        id: 'likes',
        label: l.libraryLikes,
        icon: Icons.favorite_border,
        run: (_, _) => go('/likes'),
      ),
      DesktopCommand(
        id: 'history',
        label: l.libraryHistory,
        icon: Icons.history,
        run: (_, _) => go('/history'),
      ),
      DesktopCommand(
        id: 'stats',
        label: l.statsTitle,
        icon: Icons.insights_outlined,
        run: (_, _) => go('/listening-stats'),
      ),
      DesktopCommand(
        id: 'smart',
        label: l.smartPlaylistTitle,
        icon: Icons.auto_awesome_outlined,
        run: (_, _) => go('/smart-playlists'),
      ),
      DesktopCommand(
        id: 'settings',
        label: l.settingsTitle,
        icon: Icons.settings_outlined,
        run: (_, _) => go('/settings'),
      ),
      DesktopCommand(
        id: 'player',
        label: l.playerNowPlaying,
        icon: Icons.album_outlined,
        run: (_, _) {
          Navigator.of(context).pop();
          if (GoRouterState.of(context).uri.path != playerRoutePath) {
            router.push(playerRoutePath);
          }
        },
      ),
      DesktopCommand(
        id: 'queue',
        label: l.desktopPlaylistSection,
        icon: Icons.queue_music,
        run: (_, ref) {
          ref.read(desktopPanelTabProvider.notifier).state =
              DesktopPanelTab.queue;
        },
      ),
      DesktopCommand(
        id: 'play_pause',
        label: l.playerPlay,
        hint: 'Space',
        icon: Icons.play_arrow,
        run: (_, _) {
          Navigator.of(context).pop();
          player.togglePlay();
        },
      ),
      DesktopCommand(
        id: 'next',
        label: l.playerNext,
        hint: 'Ctrl →',
        icon: Icons.skip_next,
        run: (_, _) {
          Navigator.of(context).pop();
          player.skipToNext();
        },
      ),
      DesktopCommand(
        id: 'previous',
        label: l.playerPrevious,
        hint: 'Ctrl ←',
        icon: Icons.skip_previous,
        run: (_, _) {
          Navigator.of(context).pop();
          player.skipToPrevious();
        },
      ),
      DesktopCommand(
        id: 'sidebar',
        label: l.desktopCollapseSidebar,
        hint: 'Ctrl B',
        icon: Icons.keyboard_double_arrow_left,
        run: (_, ref) {
          final provider = ref.read(desktopSidebarCollapsedProvider.notifier);
          provider.state = !provider.state;
          Navigator.of(context).pop();
        },
      ),
    ];
  }

  List<DesktopCommand> _filtered(List<DesktopCommand> all) {
    final query = _controller.text.trim().toLowerCase();
    if (query.isEmpty) return all;
    return all
        .where(
          (c) =>
              c.label.toLowerCase().contains(query) ||
              c.id.contains(query) ||
              (c.hint ?? '').toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  void _run(DesktopCommand command) {
    command.run(context, ref);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    final commands = _filtered(_commands(context));
    if (_active >= commands.length) _active = commands.isEmpty ? 0 : commands.length - 1;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(DesktopSpacing.xxxl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.arrowDown): () {
              if (commands.isEmpty) return;
              setState(() => _active = (_active + 1) % commands.length);
            },
            const SingleActivator(LogicalKeyboardKey.arrowUp): () {
              if (commands.isEmpty) return;
              setState(
                () => _active =
                    (_active - 1 + commands.length) % commands.length,
              );
            },
            const SingleActivator(LogicalKeyboardKey.enter): () {
              if (commands.isEmpty) return;
              _run(commands[_active]);
            },
            // The field keeps the focus, so the route-level dismiss never sees
            // Escape; bind it here or the keyboard-first panel cannot be closed
            // from the keyboard (DEFECT R7-1).
            const SingleActivator(LogicalKeyboardKey.escape): () {
              Navigator.of(context).maybePop();
            },
          },
          child: AppSurface(
            role: AppSurfaceRole.panel,
            blur: false,
            padding: EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    DesktopSpacing.md,
                    DesktopSpacing.sm,
                    DesktopSpacing.md,
                    0,
                  ),
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    onChanged: (_) => setState(() => _active = 0),
                    style: DesktopText.body,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: context.l10n.desktopCommandPaletteHint,
                      hintStyle: DesktopText.body.copyWith(
                        color: tokens.surface == Colors.transparent
                            ? null
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, color: tokens.hairline),
                Flexible(
                  child: commands.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(DesktopSpacing.xl),
                          child: Text(
                            context.l10n.desktopCommandPaletteEmpty,
                            style: DesktopText.caption.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: commands.length,
                          itemBuilder: (context, index) {
                            final command = commands[index];
                            final selected = index == _active;
                            return InkWell(
                              onTap: () => _run(command),
                              onHover: (_) => setState(() => _active = index),
                              child: Container(
                                height: 40,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: DesktopSpacing.md,
                                ),
                                color: selected
                                    ? Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.12)
                                    : null,
                                child: Row(
                                  children: [
                                    Icon(
                                      command.icon,
                                      size: 18,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                    const SizedBox(width: DesktopSpacing.md),
                                    Expanded(
                                      child: Text(
                                        command.label,
                                        style: DesktopText.body,
                                      ),
                                    ),
                                    if (command.hint != null)
                                      Text(
                                        command.hint!,
                                        style: DesktopText.caption.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
