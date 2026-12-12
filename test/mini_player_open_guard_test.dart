import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/features/player/presentation/widgets/mini_player_bar.dart';
import 'package:mconnect/models/platform_type.dart';

import 'support/content_page_fakes.dart';

/// Opening the player from the mini capsule: a tap burst must not stack players.
///
/// On a real device, tapping the capsule quickly stacked N full-screen players —
/// each with its own full-screen blur and its own 1 s / 250 ms timers — which is
/// the "the phone froze and had to be restarted" report. The second test pins the
/// other half of the same fix: the capsule's backdrop must not be re-sampled by
/// the per-frame progress ring.
void main() {
  Future<PlayerNotifier> playerWithCurrentTrack() async {
    final platform = registerFake(FakeContentPlatform(type: PlatformType.qq));
    final player = PlayerNotifier(
      audioController: IdleAudioController(),
      platformResolver: (_) => platform,
    );
    await player.playSong(song('current', PlatformType.qq, name: '正在播放'));
    return player;
  }

  Future<GoRouter> pumpCapsule(
    WidgetTester tester,
    PlayerNotifier player, {
    bool floating = false,
    bool? glassBlurOverride,
  }) async {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: MiniPlayerBar(
              floating: floating,
              glassBlurOverride: glassBlurOverride,
            ),
          ),
        ),
        GoRoute(
          path: playerRoutePath,
          builder: (context, state) =>
              const Scaffold(body: SizedBox(key: Key('player-page'))),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerProvider.overrideWith((ref) => player)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    return router;
  }

  testWidgets('连点迷你播放器 10 次只压入 1 个 /player 路由', (tester) async {
    final player = await playerWithCurrentTrack();
    await pumpCapsule(tester, player);

    // Ten taps with no frame in between: exactly the burst that used to stack ten
    // players. `context.push` only moves the router on the next frame, so the
    // guard has to be a cooldown, not a route-stack check.
    for (var i = 0; i < 10; i++) {
      await tester.tap(find.text('正在播放'));
    }
    await tester.pumpAndSettle();

    // Counted through the widget tree rather than `currentConfiguration`: after an
    // imperative `push` the delegate's configuration still reports the shell's
    // route, while each stacked route does add its own page to the tree.
    expect(
      find.byKey(const Key('player-page'), skipOffstage: false),
      findsOneWidget,
      reason: '10 次连点必须只留下 1 层播放页，否则每层都会自带全屏模糊与定时器',
    );
  });

  testWidgets('胶囊的空白处也要能打开播放页（GlassSurface 不缩小命中区）', (tester) async {
    final player = await playerWithCurrentTrack();
    await pumpCapsule(tester, player, floating: true, glassBlurOverride: false);

    // The tap area is the whole capsule, not the glyphs inside it. The old
    // hand-rolled capsule got that from a `ColoredBox`; the shared surface gets
    // it from its decorated fill (`Decoration.hitTest` answers true across the
    // box). Pinning it here means a future surface swap that drops the fill —
    // e.g. returning a bare `SizedBox` — fails this test instead of silently
    // shrinking the tap target to the text and the buttons.
    expect(
      find.byKey(const Key('player-page'), skipOffstage: false),
      findsNothing,
      reason: 'the route must not be open before the tap',
    );
    final capsule = tester.getRect(find.byType(MiniPlayerBar));
    await tester.tapAt(capsule.centerLeft + const Offset(4, 0));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('player-page'), skipOffstage: false),
      findsOneWidget,
      reason: 'a tap on the capsule background must open the player',
    );
  });

  testWidgets('关掉播放器后立刻再点仍能打开（守卫不是时间冷却）', (tester) async {
    final player = await playerWithCurrentTrack();
    final router = await pumpCapsule(tester, player);

    // The app's own shell tests open → close → open the player twice in a row
    // within milliseconds, so the guard must be "this push is still in flight",
    // never "not again for N milliseconds".
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('正在播放'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('player-page'), skipOffstage: false),
        findsOneWidget,
      );

      router.pop();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('player-page'), skipOffstage: false),
        findsNothing,
      );
    }
  });

  testWidgets('浮层胶囊：进度环与 backdrop 之间必须有一层 RepaintBoundary', (tester) async {
    final player = await playerWithCurrentTrack();
    // The test host is Windows, where `GlassSurface` reports "no shader support"
    // and therefore never blurs — force the blurred branch so the structure the
    // freeze fix depends on is actually on screen.
    await pumpCapsule(tester, player, floating: true, glassBlurOverride: true);

    expect(
      find.byKey(capsuleGlassBlurKey),
      findsOneWidget,
      reason: 'the capsule must be the shared GlassSurface blurred branch',
    );

    // The ring repaints every frame; it has to sit *below* the filter, inside a
    // repaint boundary, or every frame re-records the BackdropFilter and
    // re-samples the whole backdrop for the entire song.
    expect(
      find.ancestor(
        of: find.byKey(capsuleProgressRingKey),
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );
    final boundary = find.ancestor(
      of: find.byKey(capsuleProgressRingKey),
      matching: find.byType(RepaintBoundary),
    );
    expect(
      find.descendant(
        of: find.byKey(capsuleGlassBlurKey),
        matching: boundary.first,
      ),
      findsOneWidget,
      reason: 'the boundary has to be inside the filter, not around it',
    );
  });
}
