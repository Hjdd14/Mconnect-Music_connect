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

/// 底部播放栏的进度条（2026-12-03 用户反馈回归）。
///
/// 现场：在**底部**播放栏拖动/点击进度条，松手后歌曲回到 0 从头播；右侧
/// "正在播放"面板与全屏播放页都正常。
///
/// 根因：`Slider` 回调给的是 **0..1 的比例**，而 `onChangeEnd` 里直接把这个
/// 比例 `value.round()` 当成毫秒传给了 `seek` —— 拖到 50% 就是 seek 到 0.5ms，
/// 于是"松手就从头播"。另外两个面各自乘了时长，所以只有这一条坏。
const _song = Song(
  id: 'seek-1',
  platform: PlatformType.qq,
  name: '进度条测试曲',
  artists: [Artist(id: 'a1', name: '歌手')],
  duration: Duration(seconds: 200),
);

class _RecordingPlayer extends PlayerNotifier {
  _RecordingPlayer()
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

  final List<Duration> seeks = <Duration>[];

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    state = state.copyWith(position: position);
  }
}

void main() {
  Future<_RecordingPlayer> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final player = _RecordingPlayer();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerProvider.overrideWith((ref) => player)],
        child: MaterialApp(
          home: Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: const DesktopPlayerBar(),
          ),
        ),
      ),
    );
    await tester.pump();
    return player;
  }

  testWidgets('拖到 50% 时 seek 到总时长的一半（不是 0.5 毫秒）', (tester) async {
    final player = await pump(tester);

    final slider = find.byType(Slider);
    expect(slider, findsOneWidget);

    // 直接从轨道中点按下再抬起：Slider 会把该点换算成 0..1。
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.center.dx, rect.center.dy));
    await tester.pumpAndSettle();

    expect(player.seeks, isNotEmpty, reason: '点进度条必须触发 seek');
    expect(
      player.seeks.last.inSeconds,
      closeTo(100, 6),
      reason: '50% 的位置应当在 100 秒附近；旧实现会得到 0 秒（从头播）',
    );
  });

  testWidgets('把滑块拖到接近末尾时 seek 到接近总时长', (tester) async {
    final player = await pump(tester);

    final rect = tester.getRect(find.byType(Slider));
    // 拖到轨道 90% 处。
    await tester.dragFrom(
      Offset(rect.center.dx, rect.center.dy),
      Offset(rect.width * 0.4, 0),
    );
    await tester.pumpAndSettle();

    expect(player.seeks, isNotEmpty);
    expect(player.seeks.last.inSeconds, greaterThan(120));
  });
}
