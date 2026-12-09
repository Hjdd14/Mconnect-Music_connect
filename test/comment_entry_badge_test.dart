import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_player_bar.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_provider.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/music_comment.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/platform/base/platform_registry.dart';

import 'fake_music_platform.dart';
import 'support/content_page_fakes.dart';

/// 评论数角标不能压住右边邻居（2026-12-07 用户反馈）。
///
/// 现场：底部播放栏 / 全屏播放页里，评论数显示成 `999+` 时那个 Badge 会盖到
/// "喜欢" 或 "歌词" 图标上 —— 因为 `Badge` 的标签是**浮层**，不参与布局，
/// 四字符标签直接溢出按钮的 34 dp 盒子。
///
/// 修法：紧凑形态不再用 Badge，改成"图标 + 紧贴右侧的小胶囊"的 Row —— 数字
/// 占多少位置就吃掉多少位置，邻居顺势右移。这个文件量的是**几何**：胶囊的右边缘
/// 必须落在邻居的左边缘左边，且整排不溢出。
const _song = Song(
  id: 'badge-1',
  platform: PlatformType.qq,
  name: '角标测试曲',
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

void main() {
  late FakeMusicPlatform platform;

  setUp(() {
    platform = FakeMusicPlatform(type: PlatformType.qq, loggedIn: true);
    platform.pageBuilder = (_) => const CommentPage(
      hot: <MusicComment>[],
      latest: <MusicComment>[],
      total: 123456,
      hasMore: false,
    );
    PlatformRegistry.register(platform);
  });

  Future<void> pumpBar(WidgetTester tester, {required Size size}) async {
    // 用 view.physicalSize + dpr=1 表达"逻辑像素"，而不是 setSurfaceSize：
    // 后者在 dpr≠1 时会再乘一次，实测 900 变成了 2400 逻辑宽 —— 那样永远走宽布局，
    // 这条"窄窗口"用例就成了假绿。
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final container = ProviderContainer(
      overrides: [playerProvider.overrideWith((ref) => _Player())],
    );
    addTearDown(container.dispose);

    // 先把评论数拉出来（total=123456 ⇒ 标签是 "999+"），这正是会溢出的那一档。
    await container
        .read(
          commentsProvider((platform: PlatformType.qq, songId: _song.id))
              .notifier,
        )
        .load();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox.shrink(),
            bottomNavigationBar: DesktopPlayerBar(),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('999+ 的胶囊右边缘在邻居图标左侧，且整排不溢出', (tester) async {
    await pumpBar(tester, size: const Size(1440, 900));

    expect(find.text('999+'), findsOneWidget, reason: '数字要保留，只是换形态');

    final entry = tester.getRect(
      find.byKey(const ValueKey('comments_entry_button')),
    );
    final lyrics = tester.getRect(find.byIcon(Icons.lyrics_outlined));

    expect(
      entry.right,
      lessThanOrEqualTo(lyrics.left),
      reason: '入口（含胶囊）必须完全落在邻居左侧 —— 溢出就是用户截图里的"遮住"',
    );
    expect(tester.takeException(), isNull, reason: '这一排不能溢出');
  });

  testWidgets('窄窗口（900）：隐藏数字以保证不溢出，图标仍可点', (tester) async {
    await pumpBar(tester, size: const Size(900, 800));

    // 900 dp 时这一排的横向预算已经被压到极限：实测带胶囊会溢出 27 px。
    // 取舍是"窄窗口不显示数字"，而不是继续压缩别的控件。
    expect(find.text('999+'), findsNothing);
    expect(
      find.byKey(const ValueKey('comments_entry_button')),
      findsOneWidget,
      reason: '数字可以收敛，入口本身不能消失',
    );
    expect(tester.takeException(), isNull, reason: '窄窗口下绝不能溢出');
  });

  testWidgets('没有评论时不显示数字，宽度与普通图标一致', (tester) async {
    platform.pageBuilder = (_) => const CommentPage(
      hot: <MusicComment>[],
      latest: <MusicComment>[],
      total: 0,
      hasMore: false,
    );
    await pumpBar(tester, size: const Size(1440, 900));

    expect(find.text('999+'), findsNothing);
    final entry = tester.getRect(
      find.byKey(const ValueKey('comments_entry_button')),
    );
    expect(entry.width, lessThanOrEqualTo(40), reason: '无评论时不该多占宽度');
  });
}
