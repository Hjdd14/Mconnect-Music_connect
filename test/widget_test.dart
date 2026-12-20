import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:mconnect/core/motion/app_page_transition.dart';
import 'package:mconnect/core/router/app_router.dart';
import 'package:mconnect/core/theme/app_background_provider.dart';
import 'package:mconnect/features/home/presentation/screens/home_screen.dart';
import 'package:mconnect/features/library/presentation/pages/likes_page.dart';
import 'package:mconnect/features/library/presentation/screens/library_screen.dart';
import 'package:mconnect/features/player/presentation/screens/player_screen.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/features/player/presentation/widgets/mini_player_bar.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

void main() {
  testWidgets(
    'home screen renders without eagerly creating a native audio player',
    (tester) async {
      var createdAudioControllers = 0;
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(
              (ref) => PlayerNotifier(
                audioControllerFactory: () {
                  createdAudioControllers++;
                  return _IdleAudioController();
                },
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );

      await tester.pump();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(createdAudioControllers, 0);
    },
  );

  testWidgets(
    'switching tabs updates the router location so player back returns to the active tab',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/?tab=3',
        routes: [
          GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(
              (ref) => PlayerNotifier(
                audioControllerFactory: () => _IdleAudioController(),
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );

      await tester.pump();
      expect(router.routeInformationProvider.value.uri.toString(), '/?tab=3');

      await tester.tap(find.byIcon(Icons.search).last);
      await tester.pump(const Duration(milliseconds: 150));

      expect(router.routeInformationProvider.value.uri.toString(), '/');
    },
  );

  testWidgets('home screen supports horizontal swiping between adjacent tabs', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(
            (ref) => PlayerNotifier(
              audioControllerFactory: () => _IdleAudioController(),
            ),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.pump();
    expect(router.routeInformationProvider.value.uri.toString(), '/');

    await tester.drag(find.byType(HomeScreen), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.toString(), '/?tab=1');

    await tester.drag(find.byType(HomeScreen), const Offset(500, 0));
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.toString(), '/');
  });

  testWidgets('home screen reuses cached tab pages across tab changes', (
    tester,
  ) async {
    var searchFactoryCalls = 0;
    var discoveryFactoryCalls = 0;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => HomeScreen(
            screenFactories: {
              0: () {
                searchFactoryCalls++;
                return const SizedBox();
              },
              1: () {
                discoveryFactoryCalls++;
                return const SizedBox();
              },
              2: () => const SizedBox(),
              3: () => const SizedBox(),
            },
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(
            (ref) => PlayerNotifier(
              audioControllerFactory: () => _IdleAudioController(),
            ),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.pump();
    expect(searchFactoryCalls, 1);

    await tester.tap(find.byIcon(Icons.explore).last);
    await tester.pumpAndSettle();
    expect(discoveryFactoryCalls, 1);

    await tester.tap(find.byIcon(Icons.search).last);
    await tester.pumpAndSettle();

    expect(searchFactoryCalls, 1);
    expect(discoveryFactoryCalls, 1);
  });

  testWidgets(
    'mini player passes the current location to the player back button',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/?tab=2',
        routes: [
          ShellRoute(
            builder: (context, state, child) => AppRouteShell(child: child),
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          GoRoute(
            path: '/player',
            builder: (context, state) => const PlayerScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );

      await tester.pump();
      expect(find.byType(MiniPlayerBar), findsOneWidget);
      await tester.tap(find.text('Song 1'));
      await tester.pumpAndSettle();

      final backButton = find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.keyboard_arrow_down),
      );
      expect(backButton, findsOneWidget);

      await tester.tap(backButton);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.library_music), findsOneWidget);
      expect(find.text('Song 1'), findsOneWidget);
    },
  );

  testWidgets('route shell keeps mini player visible outside home tabs', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/likes',
      routes: [
        ShellRoute(
          builder: (context, state, child) => AppRouteShell(child: child),
          routes: [
            GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
            GoRoute(
              path: '/likes',
              builder: (context, state) =>
                  const Scaffold(body: Center(child: Text('Likes Page'))),
            ),
          ],
        ),
        GoRoute(
          path: '/player',
          builder: (context, state) => const PlayerScreen(),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.pump();

    expect(find.text('Likes Page'), findsOneWidget);
    expect(find.byType(MiniPlayerBar), findsOneWidget);

    await tester.tap(find.text('Song 1'));
    await tester.pumpAndSettle();

    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(find.byType(MiniPlayerBar), findsNothing);
  });

  testWidgets('player route has a glass surface during its transition', (
    tester,
  ) async {
    appRouter.go('/?tab=2');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
          appBackgroundSettingsProvider.overrideWith(
            (ref) => _WidgetTestBackgroundNotifier(),
          ),
        ],
        child: MaterialApp.router(routerConfig: appRouter),
      ),
    );

    await tester.pump();
    expect(find.byType(MiniPlayerBar), findsOneWidget);

    await tester.tap(find.byType(MiniPlayerBar));
    await tester.pumpAndSettle();

    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(find.byKey(const Key('player-glass-route-surface')), findsOneWidget);
    final routeSurface = tester.widget<ColoredBox>(
      find.byKey(const Key('player-glass-route-base')),
    );
    expect(
      routeSurface.color,
      Theme.of(tester.element(find.byType(PlayerScreen))).colorScheme.surface,
    );
  });

  testWidgets(
    'app router uses background-backed custom transitions for transparent pages',
    (tester) async {
      appRouter.go('/');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
          ],
          child: MaterialApp.router(routerConfig: appRouter),
        ),
      );

      await tester.pump();
      unawaited(appRouter.push('/likes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));

      expect(find.byType(LikesPage), findsOneWidget);
      expect(
        find.byKey(const Key('app-route-background-surface')),
        findsWidgets,
      );

      final materialPages = tester
          .widgetList<Navigator>(find.byType(Navigator))
          .expand((navigator) => navigator.pages)
          .whereType<MaterialPage<Object?>>();

      expect(materialPages, isEmpty);
    },
  );

  testWidgets('app router gives normal pages a readable transition pace', (
    tester,
  ) async {
    appRouter.go('/');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
        ],
        child: MaterialApp.router(routerConfig: appRouter),
      ),
    );

    await tester.pump();
    unawaited(appRouter.push('/likes'));
    await tester.pump();

    final likesPage = tester
        .widgetList<Navigator>(find.byType(Navigator))
        .expand((navigator) => navigator.pages)
        .whereType<AppMotionPage<void>>()
        .singleWhere((page) => page.name == '/likes');

    expect(likesPage.transitionDuration, const Duration(milliseconds: 280));
    expect(
      likesPage.reverseTransitionDuration,
      const Duration(milliseconds: 220),
    );
  });

  testWidgets('route shell gives mini player normal material text style', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/likes',
      routes: [
        ShellRoute(
          builder: (context, state, child) => AppRouteShell(child: child),
          routes: [
            GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
            GoRoute(
              path: '/likes',
              builder: (context, state) =>
                  const Scaffold(body: Center(child: Text('Likes Page'))),
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.pump();

    final songTextContext = tester.element(
      find.descendant(
        of: find.byType(MiniPlayerBar),
        matching: find.text('Song 1'),
      ),
    );
    final artistTextContext = tester.element(
      find.descendant(
        of: find.byType(MiniPlayerBar),
        matching: find.text('Artist 1'),
      ),
    );

    final songDefaultStyle = DefaultTextStyle.of(songTextContext).style;
    final artistDefaultStyle = DefaultTextStyle.of(artistTextContext).style;

    expect(songDefaultStyle.decorationStyle, isNot(TextDecorationStyle.double));
    expect(
      artistDefaultStyle.decorationStyle,
      isNot(TextDecorationStyle.double),
    );
    expect(songDefaultStyle.color, isNot(const Color(0xD0FF0000)));
    expect(artistDefaultStyle.color, isNot(const Color(0xD0FF0000)));
  });

  testWidgets(
    'library tab scrolls to settings on compact screens above the mini player',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 520);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const HomeScreen(
              screenFactories: {
                0: _EmptyTab.new,
                1: _EmptyTab.new,
                2: LibraryScreen.new,
                3: _EmptyTab.new,
              },
            ),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('Settings Page'))),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );

      await tester.pump();
      await tester.tap(find.byIcon(Icons.library_music).last);
      await tester.pumpAndSettle();

      expect(find.byType(MiniPlayerBar), findsOneWidget);
      expect(find.byType(LibraryScreen), findsOneWidget);

      final libraryScrollable = find.descendant(
        of: find.byType(LibraryScreen),
        matching: find.byType(Scrollable),
      );
      expect(libraryScrollable, findsOneWidget);
      expect(find.text('设置').hitTestable(), findsNothing);

      await tester.scrollUntilVisible(
        find.text('设置'),
        120,
        scrollable: libraryScrollable,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('设置').hitTestable());
      await tester.pumpAndSettle();

      expect(find.text('Settings Page'), findsOneWidget);
    },
  );

  testWidgets(
    'mini player progress updates when only playback progress changes',
    (tester) async {
      final notifier = _SeededPlayerNotifier()
        ..setProgress(
          position: const Duration(seconds: 30),
          duration: const Duration(minutes: 2),
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerProvider.overrideWith((ref) => notifier)],
          child: const MaterialApp(home: Scaffold(body: MiniPlayerBar())),
        ),
      );

      await tester.pump();

      LinearProgressIndicator progress() {
        return tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
      }

      expect(progress().value, 0.25);

      notifier.setProgress(
        position: const Duration(seconds: 60),
        duration: const Duration(minutes: 2),
      );
      await tester.pump();

      expect(progress().value, 0.5);
    },
  );

  for (final route in const [
    (path: '/likes', label: 'Likes Page'),
    (path: '/history', label: 'History Page'),
  ]) {
    testWidgets('player return keeps ${route.path} on the navigation stack', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          ShellRoute(
            builder: (context, state, child) => AppRouteShell(child: child),
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => const HomeScreen(
                  screenFactories: {
                    0: _EmptyTab.new,
                    1: _EmptyTab.new,
                    2: _EmptyTab.new,
                    3: _EmptyTab.new,
                  },
                ),
              ),
              GoRoute(
                path: route.path,
                builder: (context, state) => Scaffold(
                  appBar: AppBar(title: Text(route.label)),
                  body: Center(child: Text(route.label)),
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/player',
            builder: (context, state) => const PlayerScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );

      await tester.pump();
      unawaited(router.push(route.path));
      await tester.pumpAndSettle();
      expect(find.text(route.label), findsWidgets);

      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Song 1'));
        await tester.pumpAndSettle();
        expect(find.byType(PlayerScreen), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byIcon(Icons.keyboard_arrow_down),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(route.label), findsWidgets);
      }

      router.pop();
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.toString(), '/');
    });
  }

  testWidgets('player screen can be dismissed by swiping down', (tester) async {
    final router = GoRouter(
      initialLocation: '/player?from=%2F%3Ftab%3D2',
      routes: [
        GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
        GoRoute(
          path: '/player',
          builder: (context, state) => const PlayerScreen(),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.byType(PlayerScreen), findsOneWidget);

    await tester.drag(find.byType(PlayerScreen), const Offset(0, 360));
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.toString(), '/?tab=2');
  });

  testWidgets('player screen shows existing progress on first frame', (
    tester,
  ) async {
    final notifier = _SeededPlayerNotifier()
      ..setProgress(
        position: const Duration(minutes: 1, seconds: 23),
        duration: const Duration(minutes: 4, seconds: 5),
      );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(home: PlayerScreen()),
      ),
    );

    await tester.pump();

    expect(find.text('01:23'), findsOneWidget);
    expect(find.text('04:05'), findsOneWidget);
  });

  testWidgets('player middle artwork toggles lyrics display', (tester) async {
    final router = GoRouter(
      initialLocation: '/player?from=%2F',
      routes: [
        GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
        GoRoute(
          path: '/player',
          builder: (context, state) => const PlayerScreen(),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.lyrics_outlined),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('player_middle_toggle')));
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.album),
      ),
      findsOneWidget,
    );
  });

  testWidgets('player lyrics mode uses a taller lyrics panel than artwork', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
        ],
        child: const MaterialApp(home: PlayerScreen()),
      ),
    );

    await tester.pumpAndSettle();
    final artworkSize = tester.getSize(
      find.byKey(const ValueKey('player_artwork_panel')),
    );
    expect(artworkSize.height, artworkSize.width);

    await tester.tap(find.byKey(const ValueKey('player_middle_toggle')));
    await tester.pump(const Duration(milliseconds: 350));

    final lyricsSize = tester.getSize(
      find.byKey(const ValueKey('player_lyrics_panel')),
    );
    expect(lyricsSize.height, greaterThan(artworkSize.height));
  });

  testWidgets('opening lyrics never pushes the transport row off screen', (
    tester,
  ) async {
    // The lyrics panel used to be a flat 400 dp (or 58 % of the height). On a
    // ~736 dp-tall device that made the column ~21 dp taller than the viewport, and
    // because the `SingleChildScrollView` sits at offset 0 the shortfall was cut off
    // at the *bottom* — opens lyrics and the
    // shuffle/previous/play/next/repeat row sank below the screen.
    //
    // Sizes here are the reporter's device class plus tighter ones.
    for (final height in [700.0, 736.0, 780.0, 840.0]) {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = Size(414, height);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith((ref) => _SeededPlayerNotifier()),
          ],
          child: const MaterialApp(home: PlayerScreen()),
        ),
      );
      // Deliberately not `pumpAndSettle`: the lyrics panel shows a spinner while it
      // loads, so there is always something animating and settling never completes.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.byKey(const ValueKey('player_middle_toggle')));
      await tester.pump(const Duration(milliseconds: 400));

      // Nothing may be left to scroll: a non-zero extent means part of the column
      // is outside the viewport, which is the defect.
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(
        scrollable.position.maxScrollExtent,
        0,
        reason: 'at ${height}dp the column must fit without scrolling',
      );

      for (final icon in [
        Icons.shuffle,
        Icons.skip_previous,
        Icons.skip_next,
        Icons.repeat,
      ]) {
        final finder = find.byIcon(icon);
        expect(
          finder,
          findsWidgets,
          reason: '$icon must still be built at ${height}dp',
        );
        final rect = tester.getRect(finder.first);
        expect(
          rect.bottom,
          lessThanOrEqualTo(height),
          reason: '$icon must stay on screen at ${height}dp',
        );
        expect(rect.top, greaterThanOrEqualTo(0));
      }
    }
  });
}

const _song = Song(
  id: 'song-1',
  platform: PlatformType.netease,
  name: 'Song 1',
  artists: [Artist(id: 'artist-1', name: 'Artist 1')],
);

class _SeededPlayerNotifier extends PlayerNotifier {
  _SeededPlayerNotifier()
    : super(
        audioController: _IdleAudioController(),
        audioControllerFactory: () => _IdleAudioController(),
      ) {
    state = state.copyWith(
      currentSong: _song,
      playlist: const [_song],
      currentIndex: 0,
    );
  }

  void setProgress({required Duration position, required Duration duration}) {
    state = state.copyWith(position: position, duration: duration);
  }
}

class _EmptyTab extends StatelessWidget {
  const _EmptyTab();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _WidgetTestBackgroundNotifier extends AppBackgroundSettingsNotifier {
  _WidgetTestBackgroundNotifier() {
    state = const AppBackgroundSettings();
  }
}

class _IdleAudioController implements PlayerAudioController {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _playerStateController =
      StreamController<AudioPlaybackState>.broadcast();

  @override
  bool get playing => false;

  @override
  Duration get position => Duration.zero;

  @override
  double get volume => 1.0;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<AudioPlaybackState> get playerStateStream =>
      _playerStateController.stream;

  @override
  Future<void> stop() async {}

  @override
  Future<void> setUrl(String url) async {}

  @override
  Future<void> play() async {
    _playerStateController.add(
      const AudioPlaybackState(
        playing: true,
        processingState: just_audio.ProcessingState.ready,
      ),
    );
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> applyEqualizer({
    required bool enabled,
    required List<double> bandGains,
  }) async {}

  @override
  Future<void> dispose() async {
    await _positionController.close();
    await _durationController.close();
    await _playerStateController.close();
  }
}
