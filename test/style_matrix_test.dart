import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mconnect/core/design/components/app_surface.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/design_tokens.dart';
import 'package:mconnect/core/design/glass_surface.dart';
import 'package:mconnect/core/desktop/desktop_command_palette.dart';
import 'package:mconnect/core/desktop/desktop_player_bar.dart';
import 'package:mconnect/core/theme/app_theme.dart';
import 'package:mconnect/features/download/presentation/screens/download_page.dart';
import 'package:mconnect/features/library/presentation/screens/library_screen.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/pages/queue_page.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/features/player/presentation/screens/player_screen.dart';
import 'package:mconnect/features/search/presentation/screens/search_screen.dart';
import 'package:mconnect/features/settings/presentation/pages/settings_page.dart';

import 'support/content_page_fakes.dart';

/// The style matrix: every key screen must build in **both** styles.
///
/// ## What this catches that a single-style test cannot
///
/// * a page that only works because the ambient style happened to be flat
///   (a hard-coded colour, a `Card` that assumed an opaque parent, a text style
///   that assumed a solid backdrop);
/// * a layout that overflows once a glass token changes a radius or a padding;
/// * the backlog rule with teeth: a **glass** screen may mount at most
///   [GlassSurface.maxBackdrops] blurred surfaces, and a **flat** screen may
///   mount none at all. Without this, "glass" degrades into "everything blurs"
///   and the two-slide-per-frame budget is spent before the player even opens.
void main() {
  ThemeData themeFor(DesignStyle style) {
    final base = AppTheme.light();
    return withDesignTokens(base, style);
  }

  Widget app(Widget home, DesignStyle style, {GoRouter? router}) {
    final container = ProviderContainer(
      overrides: [playerProvider.overrideWith((ref) => _SilentPlayer())],
    );
    addTearDown(container.dispose);
    final theme = themeFor(style);
    return UncontrolledProviderScope(
      container: container,
      child: router != null
          ? MaterialApp.router(theme: theme, routerConfig: router)
          : MaterialApp(theme: theme, home: home),
    );
  }

  /// Pumps [home] in [style] and asserts the three invariants.
  Future<void> pumpMatrix(
    WidgetTester tester,
    String name,
    DesignStyle style,
    Widget home, {
    GoRouter? router,
    bool openPalette = false,
  }) async {
    GlassSurface.resetBudgetForTest();
    await tester.pumpWidget(app(home, style, router: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    if (openPalette) {
      await tester.tap(find.text('open-palette'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 1. It builds: an overflow (or any build error) surfaces as an exception.
    expect(
      tester.takeException(),
      isNull,
      reason: '$name must build in ${style.name} without an exception',
    );

    // 2. Backdrop budget.
    if (style == DesignStyle.glass) {
      expect(
        GlassSurface.mountedBlurredSurfaces,
        lessThanOrEqualTo(GlassSurface.maxBackdrops),
        reason:
            '$name spends more than the ${GlassSurface.maxBackdrops} backdrop slots',
      );
    } else {
      expect(
        find.byType(BackdropFilter),
        findsNothing,
        reason: '$name must not filter the backdrop in the flat style',
      );
      expect(GlassSurface.mountedBlurredSurfaces, 0);
    }
  }

  /// One entry per key screen. Kept as data so the two styles cannot drift into
  /// two different page lists.
  final pages = <String, Widget Function()>{
    'settings-appearance': () => const SettingsAppearancePage(),
    'player': () => const PlayerScreen(),
    'queue': () => const QueuePage(),
    // These two are *tab bodies*, not routes: the shell supplies the Scaffold,
    // so the matrix has to supply one too (otherwise there is no Material
    // ancestor and the first ListTile/TextField asserts).
    'search': () => const Scaffold(body: SearchScreen()),
    'library': () => const Scaffold(body: LibraryScreen()),
    'downloads': () => const DownloadPage(),
    'desktop-player-bar': () => const Scaffold(body: DesktopPlayerBar()),
  };

  for (final style in DesignStyle.values) {
    for (final entry in pages.entries) {
      testWidgets(
        '${entry.key} builds in ${style.name} within the backdrop budget',
        (tester) async {
          await pumpMatrix(tester, entry.key, style, entry.value());
        },
      );
    }
  }

  // The palette is a dialog over a router, so it gets its own case.
  for (final style in DesignStyle.values) {
    testWidgets('desktop command palette builds in ${style.name}', (
      tester,
    ) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (context, state) => const _PaletteHost()),
        ],
      );
      await pumpMatrix(
        tester,
        'desktop-command-palette',
        style,
        const SizedBox.shrink(),
        router: router,
        openPalette: true,
      );
      expect(find.byType(Dialog), findsOneWidget);
    });
  }

  testWidgets('positive control: the budget counter really counts', (
    tester,
  ) async {
    // Every page above mounts **zero** blurred surfaces — the shell owns the
    // navigation capsule and the player, and list cards pass `blur: false`
    // (which is the rule, see AppSurface). That makes the '<= 2' assertion
    // vacuous on its own, so the harness proves the counter works: three
    // forced-blur surfaces must still reserve only two, and the third must
    // fall back to a tint.
    GlassSurface.resetBudgetForTest();
    await tester.pumpWidget(
      app(
        const Scaffold(
          body: Column(
            children: [
              GlassSurface(
                blurOverride: true,
                blurredKey: Key('blur-a'),
                child: SizedBox(height: 20, width: 100),
              ),
              GlassSurface(
                blurOverride: true,
                blurredKey: Key('blur-b'),
                child: SizedBox(height: 20, width: 100),
              ),
              GlassSurface(
                blurOverride: true,
                blurredKey: Key('blur-c'),
                child: SizedBox(height: 20, width: 100),
              ),
            ],
          ),
        ),
        DesignStyle.glass,
      ),
    );
    await tester.pump();

    expect(GlassSurface.mountedBlurredSurfaces, GlassSurface.maxBackdrops);
    expect(find.byKey(const Key('blur-a')), findsOneWidget);
    expect(find.byKey(const Key('blur-b')), findsOneWidget);
    expect(
      find.byKey(const Key('blur-c')),
      findsNothing,
      reason: '第三个必须退化成 tint，而不是排队等预算',
    );
  });

  testWidgets('flat card surfaces are opaque plates, glass ones are panes', (
    tester,
  ) async {
    // The one *positive* material assertion: a flat surface must never be the
    // glass branch (otherwise "flat" is only a colour, not a material).
    for (final style in DesignStyle.values) {
      GlassSurface.resetBudgetForTest();
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: AppSurface(
                blur: false,
                child: SizedBox(height: 40, width: 200),
              ),
            ),
          ),
          style,
        ),
      );
      // `MaterialApp` cross-fades a theme change over 200 ms, and
      // `DesignTokens.lerp` keeps the *old* style below t = 0.5 — so a single
      // `pump()` would still be measuring the previous style's material.
      await tester.pump(const Duration(milliseconds: 300));

      final flatPlate = find.byKey(AppSurface.flatDecorationKey);
      if (style == DesignStyle.flat) {
        expect(flatPlate, findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
      } else {
        expect(flatPlate, findsNothing, reason: 'glass 走 GlassSurface，不是扁平盘面');
        // `blur: false` keeps the budget slot free even in glass.
        expect(GlassSurface.mountedBlurredSurfaces, 0);
      }
    }
  });
}

/// A player with no audio, no Hive and no notification channel — the shared
/// pages read `playerProvider` on their first frame, and building the real
/// notifier wires audio, Hive and the media notification.
class _SilentPlayer extends PlayerNotifier {
  _SilentPlayer()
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
