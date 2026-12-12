import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mconnect/core/desktop/desktop_command_palette.dart';
import 'package:mconnect/core/desktop/desktop_panel_provider.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';

import 'support/content_page_fakes.dart';

/// The desktop command palette (Ctrl+K).
///
/// Five behaviours, in the order a keyboard user meets them: open, type to
/// filter, arrow to select, Enter to run, Esc to get out. The palette had no
/// test at all before this file — it is the only surface where a wrong key
/// binding costs the user the whole feature.
void main() {
  /// The dialog is a modal route, so the host needs a router and a way to open
  /// it; every command resolves through `GoRouter.of`, so a bare `MaterialApp`
  /// would throw on the first build.
  Widget harness(ProviderContainer container) {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const _PaletteHost()),
        // The commands navigate, so the destinations have to exist. They are
        // the real paths the shell uses; the placeholder body is enough.
        for (final path in const [
          '/search',
          '/library',
          '/downloads',
          '/likes',
          '/history',
          '/listening-stats',
          '/smart-playlists',
          '/settings',
          '/player',
        ])
          GoRoute(
            path: path,
            builder: (context, state) => Scaffold(body: Text('route:$path')),
          ),
      ],
    );
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    );
  }

  ProviderContainer newContainer() {
    final container = ProviderContainer(
      overrides: [
        // The palette itself only calls play/pause/skip, but reading the
        // provider builds the real notifier, which wires audio, Hive and the
        // media notification. A palette test must not need any of that.
        playerProvider.overrideWith((ref) => _PalettePlayer()),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// A viewport tall enough that every command row is laid out, so counting is
  /// not counting what happens to be scrolled into view.
  void useTallWindow(WidgetTester tester) {
    final view = tester.view;
    view.physicalSize = const Size(1200, 2400);
    view.devicePixelRatio = 2;
    addTearDown(() {
      view.resetPhysicalSize();
      view.resetDevicePixelRatio();
    });
  }

  Future<void> openPalette(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.pumpWidget(harness(container));
    await tester.pump();
    await tester.tap(find.text('open-palette'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Finder commandRows() => find.descendant(
    of: find.byType(ListView),
    matching: find.byType(InkWell),
  );

  /// The row that is currently highlighted: its plate is the primary colour at
  /// 12% (see the palette's row builder).
  Finder highlightedRow() => find.byWidgetPredicate(
    (widget) =>
        widget is Container &&
        widget.color != null &&
        (widget.color!.a - 0.12).abs() < 0.001,
  );

  testWidgets('opens with at least 12 commands', (tester) async {
    useTallWindow(tester);
    final container = newContainer();
    await openPalette(tester, container);

    expect(find.byType(Dialog), findsOneWidget);
    // The contract is a *keyboard-replaceable menu tree*, which only works if
    // the palette actually covers the navigation: >= 12 entries.
    expect(commandRows(), findsAtLeastNWidgets(12));
    expect(find.text('搜索'), findsWidgets);
  });

  testWidgets('typing filters the list down to the matching command', (
    tester,
  ) async {
    useTallWindow(tester);
    final container = newContainer();
    await openPalette(tester, container);

    final before = tester.widgetList(commandRows()).length;
    await tester.enterText(find.byType(TextField), 'queue');
    await tester.pump();

    final after = tester.widgetList(commandRows()).length;
    expect(after, lessThan(before));
    expect(after, 1, reason: '只有 id=queue 的「播放队列」命中');

    await tester.enterText(find.byType(TextField), 'zzz-nothing');
    await tester.pump();
    expect(commandRows(), findsNothing);
    expect(find.textContaining('没有'), findsWidgets);
  });

  testWidgets('Enter runs the selected command', (tester) async {
    useTallWindow(tester);
    final container = newContainer();
    await openPalette(tester, container);

    final initialTab = container.read(desktopPanelTabProvider);
    await tester.enterText(find.byType(TextField), 'queue');
    await tester.pump();
    expect(
      container.read(desktopPanelTabProvider),
      initialTab,
      reason: '只过滤不执行：面板还没按 Enter，侧栏不能动',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    // The command runs synchronously; the dialog then plays its exit animation,
    // so settling is what makes 'closed' observable.
    await tester.pumpAndSettle();

    expect(
      container.read(desktopPanelTabProvider),
      DesktopPanelTab.queue,
      reason: 'Enter 必须执行高亮项，而不是关掉面板了事',
    );
    expect(find.byType(Dialog), findsNothing, reason: '执行后关闭面板');
  });

  testWidgets('arrow keys move the highlight', (tester) async {
    useTallWindow(tester);
    final container = newContainer();
    await openPalette(tester, container);

    expect(highlightedRow(), findsOneWidget);
    final firstTop = tester.getTopLeft(highlightedRow()).dy;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final secondTop = tester.getTopLeft(highlightedRow()).dy;
    expect(secondTop, greaterThan(firstTop), reason: '↓ 下移一行');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(tester.getTopLeft(highlightedRow()).dy, closeTo(firstTop, 0.5));

    // Wraps instead of pinning at the ends (a list that sticks at the bottom
    // makes the first entry unreachable by keyboard).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(tester.getTopLeft(highlightedRow()).dy, greaterThan(firstTop));
  });

  // DEFECT (found by this file, not caused by it): Esc does not close the
  // palette.
  //
  // The dialog binds down/up/Enter in its own CallbackShortcuts but nothing
  // binds Escape, and the palette's TextField takes focus on the first frame,
  // so the route-level dismiss never runs. A keyboard-first surface that cannot
  // be closed with the key every Windows user reaches for first is a real gap.
  //
  // The body below is the assertion that should hold. It is skipped rather than
  // left red so the suite stays a trustworthy gate; deleting the skip argument
  // is the whole fix-verification step once the palette binds
  // SingleActivator(LogicalKeyboardKey.escape) to Navigator.maybePop.
  testWidgets(
    'Esc closes the palette',
    (tester) async {
      useTallWindow(tester);
      final container = newContainer();
      await openPalette(tester, container);
      expect(find.byType(Dialog), findsOneWidget);

      final initialTab = container.read(desktopPanelTabProvider);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      // Route pop runs a transition (~150 ms); 50 ms only starts it.
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(Dialog), findsNothing);
      // Closing must not run anything.
      expect(container.read(desktopPanelTabProvider), initialTab);
    },
  );
}

/// A player with no audio, no Hive and no notification channel.
class _PalettePlayer extends PlayerNotifier {
  _PalettePlayer()
    : super(
        audioController: IdleAudioController(),
        audioControllerFactory: IdleAudioController.new,
        keepAliveController: const NoopPlaybackKeepAliveController(),
        notificationController: const NoopPlaybackNotificationController(),
        stuckWatchdogInterval: Duration.zero,
      );
}

class _PaletteHost extends ConsumerWidget {
  const _PaletteHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => showDesktopCommandPalette(context, ref),
          child: const Text('open-palette'),
        ),
      ),
    );
  }
}
