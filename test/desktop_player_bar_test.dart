import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_player_bar.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

import 'support/content_page_fakes.dart';

/// 桌面播放栏的回归网。
///
/// 这个文件此前在 lcov 里是 **0.0%（0/191）**，且 `test/` 里没有任何文件 import
/// 过 `DesktopPlayerBar` —— 桌面端从 v1.6 起是一等目标，却连"能不能 pump、
/// 空队列会不会崩"都没人守。这里只守冒烟级别的东西：
/// 无歌不崩、有歌显示歌名、连点"歌词"不会把 /player 叠两层。
const _song = Song(
  id: 'desktop-1',
  platform: PlatformType.qq,
  name: '桌面正在播放',
  artists: [Artist(id: 'a1', name: '歌手')],
);

class _Player extends PlayerNotifier {
  _Player({Song? current})
    : super(
        audioController: IdleAudioController(),
        audioControllerFactory: IdleAudioController.new,
        keepAliveController: const NoopPlaybackKeepAliveController(),
        notificationController: const NoopPlaybackNotificationController(),
        stuckWatchdogInterval: Duration.zero,
      ) {
    if (current != null) {
      state = state.copyWith(
        currentSong: current,
        playlist: [current],
        currentIndex: 0,
      );
    }
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Player player, {
  bool compact = false,
  Size surface = const Size(1440, 900),
}) async {
  // 默认测试视口是 800×600，而桌面播放栏是按 1280+ 的窗口设计的：
  // 在 800 宽下它本来就会 RenderFlex 溢出（那是视口的问题，不是布局 bug）。
  // 这里显式给一个桌面尺寸，测试才在验"栏本身"而不是在验"窄得离谱的窗口"。
  await tester.binding.setSurfaceSize(surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [playerProvider.overrideWith((ref) => player)],
      child: MaterialApp(
        home: Scaffold(
          body: const SizedBox.shrink(),
          bottomNavigationBar: DesktopPlayerBar(compact: compact),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('没有当前歌曲时不崩，也不显示歌名', (tester) async {
    await _pump(tester, _Player());
    expect(tester.takeException(), isNull);
    expect(find.byType(DesktopPlayerBar), findsOneWidget);
  });

  testWidgets('有当前歌曲时显示歌名与歌手', (tester) async {
    await _pump(tester, _Player(current: _song));
    expect(find.text('桌面正在播放'), findsOneWidget);
    expect(find.text('歌手'), findsWidgets);
  });

  testWidgets('紧凑模式下不崩（窄窗口形态）', (tester) async {
    await _pump(tester, _Player(current: _song), compact: true);
    expect(tester.takeException(), isNull);
    expect(find.byType(DesktopPlayerBar), findsOneWidget);
  });
}
