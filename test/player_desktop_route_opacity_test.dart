import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_ambient_background.dart';
import 'package:mconnect/core/desktop/desktop_backdrop.dart';
import 'package:mconnect/core/theme/app_background.dart';
import 'package:mconnect/core/theme/app_background_provider.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/desktop/player_desktop_page.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/platform/base/platform_registry.dart';

import 'fake_music_platform.dart';
import 'support/content_page_fakes.dart';

/// 桌面 /player 必须是**不透明**的一层（2026-12-11 用户截图确认）。
///
/// 根因不是路由透明（/player 的 `CustomTransitionPage` 默认 `opaque: true`，
/// go_router 14.8.1 custom_transition_page.dart:23），而是沉浸页自己的底色被
/// Mica 分支降到了 0.55：那张 wash 下面压着的是**主壳这个路由的内容**
/// （侧栏、「我喜欢」标题、列表），不是壁纸。于是播放页变成一扇 45% 透明的窗，
/// 两层叠在一起。
///
/// 这里钉住三条**结构性**结论，任何一条被改坏都会让截图里的现象回来：
/// 1. 沉浸页根部 wash 的 alpha 恒为 1.0（Mica 生效态下也是）；
/// 2. 普通页面在 Mica 生效时仍然走低 alpha（主壳的材质不能被顺手关掉）；
/// 3. 移动端 /player 的玻璃层下面仍有一块不透明 floor。
const _song = Song(
  id: 'desktop-opacity-1',
  platform: PlatformType.netease,
  name: '不透明测试曲',
  artists: [Artist(id: 'a1', name: '歌手')],
  duration: Duration(seconds: 200),
);

class _Player extends PlayerNotifier {
  _Player()
    : super(
        audioController: IdleAudioController(),
        audioControllerFactory: IdleAudioController.new,
        keepAliveController: const NoopPlaybackKeepAliveController(),
        notificationController: const NoopPlaybackNotificationController(),
        stuckWatchdogInterval: Duration.zero,
      ) {
    state = state.copyWith(
      currentSong: _song,
      playlist: const [_song],
      currentIndex: 0,
      duration: const Duration(seconds: 200),
    );
  }
}

class _Background extends AppBackgroundSettingsNotifier {
  _Background() {
    state = const AppBackgroundSettings();
  }
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [playerProvider.overrideWith((ref) => _Player())],
      child: MaterialApp(home: child),
    ),
  );
  await tester.pump();
}

ColoredBox _surface(WidgetTester tester) =>
    tester.widget<ColoredBox>(find.byKey(DesktopAmbientBackground.surfaceKey));

void main() {
  setUp(() {
    PlatformRegistry.register(FakeMusicPlatform());
  });

  tearDown(resetDesktopBackdropForTest);

  group('桌面 /player 不透明', () {
    testWidgets('Mica 生效时根部 wash 仍是 alpha 1.0', (tester) async {
      desktopBackdropActive.value = true;

      await _pump(tester, const PlayerDesktopPage());

      expect(
        _surface(tester).color.a,
        1.0,
        reason: '沉浸页底下是主壳内容，任何透明度都会让侧栏/列表透出来（截图现象）',
      );
      expect(
        tester
            .widget<DesktopAmbientBackground>(
              find.byType(DesktopAmbientBackground),
            )
            .forceOpaque,
        isTrue,
      );
    });

    testWidgets('Mica 未生效时同样 alpha 1.0（回归保护）', (tester) async {
      await _pump(tester, const PlayerDesktopPage());

      expect(_surface(tester).color.a, 1.0);
    });
  });

  group('主壳保留 Mica 低 alpha', () {
    testWidgets('普通页面在 Mica 生效时仍走低 alpha 分支', (tester) async {
      desktopBackdropActive.value = true;

      await _pump(tester, const DesktopAmbientBackground(child: SizedBox()));

      expect(
        _surface(tester).color.a,
        desktopAmbientSurfaceAlpha(backdropActive: true),
      );
      expect(
        _surface(tester).color.a,
        lessThan(1.0),
        reason: '把主壳也钉成不透明等于把 Mica 关掉',
      );
    });

    testWidgets('普通页面在 Mica 未生效时是完全不透明的老样子', (tester) async {
      await _pump(tester, const DesktopAmbientBackground(child: SizedBox()));

      expect(_surface(tester).color.a, 1.0);
    });
  });

  group('移动端 /player floor', () {
    testWidgets('玻璃层下面有不透明 floor，且 child 在它里面', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appBackgroundSettingsProvider.overrideWith((ref) => _Background()),
          ],
          child: const MaterialApp(
            home: PlayerGlassRouteSurface(child: Text('player')),
          ),
        ),
      );

      expect(find.text('player'), findsOneWidget);
      final base = tester.widget<ColoredBox>(
        find.byKey(const Key('player-glass-route-base')),
      );
      expect(
        base.color.a,
        1.0,
        reason: 'floor 一旦不透明不了，手机端 push /player 时也会看到旧页',
      );
      expect(
        find.ancestor(
          of: find.text('player'),
          matching: find.byKey(const Key('player-glass-route-base')),
        ),
        findsOneWidget,
        reason: 'floor 必须在内容之下，而不是盖在上面',
      );
    });
  });
}
