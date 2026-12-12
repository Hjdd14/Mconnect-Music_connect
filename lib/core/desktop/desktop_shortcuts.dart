import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/player/presentation/providers/player_provider.dart';
import 'desktop_command_palette.dart';
import 'desktop_panel_provider.dart';

/// Global keyboard shortcuts for the desktop shell.
///
/// Windows apps live or die by their keyboard story: before this, `Space`,
/// `Esc`, `Ctrl+F` and friends did nothing anywhere in the app, so a desktop
/// user had to reach for the mouse for every transport action.
///
/// Design rules encoded here:
/// * **Never steal keys from a text field.** When the focused node is inside an
///   `EditableText` (search box, rename dialog, lyrics editor) the space bar must
///   type a space, so the whole shortcut map is skipped for that case.
/// * **Only call existing APIs.** Every action below is a provider method or a
///   router call that already existed.
/// * **Discoverable.** Each chord is also shown somewhere the user can see it
///   (the command bar's search pill shows `Ctrl K`).
class DesktopShortcutScope extends ConsumerWidget {
  final Widget child;

  const DesktopShortcutScope({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.space): _TogglePlayIntent(),
        SingleActivator(LogicalKeyboardKey.space, control: true):
            _TogglePlayIntent(),
        SingleActivator(LogicalKeyboardKey.escape): _DismissIntent(),
        SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _SearchIntent(),
        SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _CommandPaletteIntent(),
        SingleActivator(LogicalKeyboardKey.keyB, control: true):
            _ToggleSidebarIntent(),
        SingleActivator(LogicalKeyboardKey.keyS, control: true):
            _ToggleSidebarIntent(),
        SingleActivator(LogicalKeyboardKey.arrowRight, control: true):
            _NextTrackIntent(),
        SingleActivator(LogicalKeyboardKey.arrowLeft, control: true):
            _PreviousTrackIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _TogglePlayIntent: CallbackAction<_TogglePlayIntent>(
            onInvoke: (_) {
              if (_editing(context)) return null;
              ref.read(playerProvider.notifier).togglePlay();
              return null;
            },
          ),
          _DismissIntent: CallbackAction<_DismissIntent>(
            onInvoke: (_) {
              if (ref.read(desktopPanelTabProvider) != null) {
                ref.read(desktopPanelTabProvider.notifier).state = null;
                return null;
              }
              final router = GoRouter.of(context);
              if (router.canPop()) router.pop();
              return null;
            },
          ),
          _CommandPaletteIntent: CallbackAction<_CommandPaletteIntent>(
            onInvoke: (_) {
              showDesktopCommandPalette(context, ref);
              return null;
            },
          ),
          _SearchIntent: CallbackAction<_SearchIntent>(
            onInvoke: (_) {
              GoRouter.of(context).go('/search');
              return null;
            },
          ),
          _ToggleSidebarIntent: CallbackAction<_ToggleSidebarIntent>(
            onInvoke: (_) {
              final provider = ref.read(
                desktopSidebarCollapsedProvider.notifier,
              );
              provider.state = !provider.state;
              return null;
            },
          ),
          _NextTrackIntent: CallbackAction<_NextTrackIntent>(
            onInvoke: (_) {
              if (_editing(context)) return null;
              ref.read(playerProvider.notifier).skipToNext();
              return null;
            },
          ),
          _PreviousTrackIntent: CallbackAction<_PreviousTrackIntent>(
            onInvoke: (_) {
              if (_editing(context)) return null;
              ref.read(playerProvider.notifier).skipToPrevious();
              return null;
            },
          ),
        },
        child: child,
      ),
    );
  }

  /// True when a text field (or anything inside one) currently owns the focus.
  static bool _editing(BuildContext context) {
    final node = FocusManager.instance.primaryFocus;
    if (node == null) return false;
    final context = node.context;
    if (context == null) return false;
    return context.findAncestorWidgetOfExactType<EditableText>() != null;
  }
}

class _TogglePlayIntent extends Intent {
  const _TogglePlayIntent();
}

class _CommandPaletteIntent extends Intent {
  const _CommandPaletteIntent();
}

class _DismissIntent extends Intent {
  const _DismissIntent();
}

class _SearchIntent extends Intent {
  const _SearchIntent();
}

class _ToggleSidebarIntent extends Intent {
  const _ToggleSidebarIntent();
}

class _NextTrackIntent extends Intent {
  const _NextTrackIntent();
}

class _PreviousTrackIntent extends Intent {
  const _PreviousTrackIntent();
}
