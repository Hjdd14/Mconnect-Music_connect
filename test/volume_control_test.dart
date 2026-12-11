import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_now_playing_panel.dart';
import 'package:mconnect/core/desktop/desktop_player_bar.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/features/player/presentation/screens/player_screen.dart';
import 'package:mconnect/features/player/presentation/widgets/volume_control.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

import 'support/content_page_fakes.dart';

/// Widget-level checks for the three volume surfaces.
///
/// The behaviour itself lives in test/player_volume_test.dart (notifier level).
/// Here the question is only "does each surface render, respond, and stay inside
/// its budget". The width-dependent branch of the desktop bar (hover slider vs
/// icon + popup) is covered on the real bar by
/// test/player_desktop_page_comments_test.dart's narrow-window case; this file
/// drives [VolumeControl] directly so it does not depend on a viewport size.
const _song = Song(
  id: 'vol-1',
  platform: PlatformType.qq,
  name: '音量测试曲',
  artists: [Artist(id: 'a1', name: '歌手')],
);

class _Player extends PlayerNotifier {
  _Player()
    : super(
        audioController: IdleAudioController(),
        audioControllerFactory: IdleAudioController.new,
        keepAliveController: const NoopPlaybackKeepAliveController(),
        notificationController: const NoopPlaybackNotificationController(),
        stuckWatchdogInterval: Duration.zero,
        playbackHealthCheckInterval: Duration.zero,
      ) {
    state = state.copyWith(
      currentSong: _song,
      playlist: const [_song],
      currentIndex: 0,
      duration: const Duration(minutes: 3),
    );
  }
}

Future<void> _pump(WidgetTester tester, PlayerNotifier player, Widget child) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [playerProvider.overrideWith((ref) => player)],
      child: MaterialApp(
        home: Scaffold(
          body: Center(child: child),
          bottomNavigationBar: null,
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Logical viewport for the test.
///
/// tester.binding.setSurfaceSize is a no-op for the view-backed MediaQuery in this
/// Flutter version (measured: 1400x900 still rendered an 800 wide bar), so the
/// view is set directly. dpr is pinned to 1 so the numbers mean logical pixels.
void _setViewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Future<void> _hover(WidgetTester tester, Finder target) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  addTearDown(gesture.removePointer);
  await tester.pump();
  await gesture.moveTo(tester.getCenter(target));
  await tester.pumpAndSettle();
}

Future<void> _unhover(WidgetTester tester) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.moveTo(Offset.zero);
  await tester.pumpAndSettle();
  await gesture.removePointer();
}

void main() {
  group('hover shape (desktop bar)', () {
    testWidgets('the slider only exists while the pointer is on the control', (
      tester,
    ) async {
      final player = _Player();
      await _pump(
        tester,
        player,
        const SizedBox(width: 260, child: VolumeControl.hover()),
      );

      expect(find.byKey(VolumeControl.sliderKey), findsNothing);

      await _hover(tester, find.byKey(VolumeControl.muteButtonKey));
      expect(find.byKey(VolumeControl.sliderKey), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _unhover(tester);
      expect(find.byKey(VolumeControl.sliderKey), findsNothing);
    });

    testWidgets('the glyph follows the level and the mute flag', (tester) async {
      final player = _Player();
      await _pump(
        tester,
        player,
        const SizedBox(width: 260, child: VolumeControl.hover()),
      );

      expect(find.byIcon(Icons.volume_up), findsOneWidget);

      await player.setVolume(0.2);
      await tester.pump();
      expect(find.byIcon(Icons.volume_down), findsOneWidget);

      await player.toggleMute();
      await tester.pump();
      expect(find.byIcon(Icons.volume_off), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the mute button toggles the notifier', (tester) async {
      final player = _Player();
      await _pump(
        tester,
        player,
        const SizedBox(width: 260, child: VolumeControl.hover()),
      );

      await tester.tap(find.byKey(VolumeControl.muteButtonKey));
      await tester.pump();
      expect(player.state.isMuted, isTrue);
      expect(player.state.volume, 1.0, reason: '静音保留电平');

      await tester.tap(find.byKey(VolumeControl.muteButtonKey));
      await tester.pump();
      expect(player.state.isMuted, isFalse);
    });
  });

  group('expanded shape (panel / immersive page)', () {
    testWidgets('the slider is always visible and drags the notifier', (
      tester,
    ) async {
      final player = _Player();
      await _pump(
        tester,
        player,
        const SizedBox(width: 300, child: VolumeControl.expanded()),
      );

      expect(find.byKey(VolumeControl.sliderKey), findsOneWidget);

      await tester.drag(
        find.byKey(VolumeControl.sliderKey),
        const Offset(-140, 0),
      );
      await tester.pump();

      expect(player.state.volume, lessThan(1.0));
      expect(player.state.isMuted, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('icon + popup shape (narrow bar / mobile page)', () {
    testWidgets('tapping opens a popup with a working slider', (tester) async {
      final player = _Player();
      await _pump(
        tester,
        player,
        const VolumeControlButton(),
      );

      await tester.tap(find.byKey(VolumeControl.muteButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('音量'), findsOneWidget);
      expect(find.byKey(VolumeControl.sliderKey), findsOneWidget);

      await tester.drag(
        find.byKey(VolumeControl.sliderKey),
        const Offset(-140, 0),
      );
      await tester.pump();

      expect(player.state.volume, lessThan(1.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a muted player shows the off glyph', (tester) async {
      final player = _Player();
      await player.toggleMute();
      await _pump(tester, player, const VolumeControlButton());

      expect(find.byIcon(Icons.volume_off), findsOneWidget);
    });
  });

  group('the real chrome wires one volume affordance per surface', () {
    testWidgets('desktop player bar', (tester) async {
      // 800 宽（默认视口）下播放栏本来就溢出 —— 仓库既有注释记录过这一点；
      // 900 是 player_desktop_page_comments_test 用的"窄窗口"基准，与之对齐，
      // 这样这条用例守的是"我加的入口没有额外挤爆"，而不是视口本身太小。
      _setViewport(tester, const Size(900, 800));

      final player = _Player();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerProvider.overrideWith((ref) => player)],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox.shrink(),
              bottomNavigationBar: DesktopPlayerBar(),
            ),
          ),
        ),
      );
      await tester.pump();

      final affordances =
          find.byType(VolumeControl).evaluate().length +
          find.byType(VolumeControlButton).evaluate().length;
      expect(affordances, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wide bar uses the hover shape and expands on hover', (
      tester,
    ) async {
      _setViewport(tester, const Size(1400, 900));

      final player = _Player();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerProvider.overrideWith((ref) => player)],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox.shrink(),
              bottomNavigationBar: DesktopPlayerBar(),
            ),
          ),
        ),
      );
      await tester.pump();

      // 宽窗口走 hover 形态：图标常驻、滑条平时不存在。
      expect(find.byType(VolumeControl), findsOneWidget);
      expect(find.byKey(VolumeControl.sliderKey), findsNothing);

      await _hover(tester, find.byKey(VolumeControl.muteButtonKey));
      expect(find.byKey(VolumeControl.sliderKey), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '展开不能把播放栏挤溢出');
    });

    testWidgets('the narrowest three-zone window survives the hover', (
      tester,
    ) async {
      // 1120 是 mediumBreakpoint：再小就是单行形态。这里是三区布局的下界，
      // 悬停展开的 96 dp 全靠中区的 Expanded 吸收。
      _setViewport(tester, const Size(1130, 900));

      final player = _Player();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerProvider.overrideWith((ref) => player)],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox.shrink(),
              bottomNavigationBar: DesktopPlayerBar(),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(VolumeControl), findsOneWidget);
      await _hover(tester, find.byKey(VolumeControl.muteButtonKey));
      expect(find.byKey(VolumeControl.sliderKey), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '三区下界悬停溢出');
    });

    testWidgets('the compact bar keeps a single affordance', (tester) async {
      _setViewport(tester, const Size(900, 800));

      final player = _Player();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerProvider.overrideWith((ref) => player)],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox.shrink(),
              bottomNavigationBar: DesktopPlayerBar(compact: true),
            ),
          ),
        ),
      );
      await tester.pump();

      final affordances =
          find.byType(VolumeControl).evaluate().length +
          find.byType(VolumeControlButton).evaluate().length;
      expect(affordances, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop now-playing panel', (tester) async {
      final player = _Player();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerProvider.overrideWith((ref) => player)],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(width: 360, child: DesktopNowPlayingPanel()),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(VolumeControl), findsOneWidget);
      expect(find.byKey(VolumeControl.sliderKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('immersive player page', (tester) async {
      final player = _Player();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerProvider.overrideWith((ref) => player)],
          child: const MaterialApp(home: PlayerScreen()),
        ),
      );
      await tester.pump();

      expect(find.byType(VolumeControlButton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
