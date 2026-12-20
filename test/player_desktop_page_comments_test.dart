import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_now_playing_panel.dart';
import 'package:mconnect/core/desktop/desktop_player_bar.dart';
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

/// 桌面端评论入口的**位置**（2026-12-07 用户反馈回归）。
///
/// 现场：入口原来在播放页标题栏右上角，离进度条隔了一整屏，用户反馈"太偏"。
/// 现在它跟着进度条走：底部播放栏在音质芯片右侧，右侧"正在播放"面板在进度条
/// 上方那一排。这个文件同时钉住"标题栏不再有"——否则下次改版又会在两个地方
/// 各留一个入口。
const _song = Song(
  id: 'desktop-comment-2',
  platform: PlatformType.netease,
  name: '桌面评论曲',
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

Finder get _entry => find.byKey(const ValueKey('comments_entry_button'));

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

void main() {
  setUp(() {
    PlatformRegistry.register(FakeMusicPlatform());
  });

  testWidgets('底部播放栏：评论入口在进度条那一组里，点开弹出评论面板', (tester) async {
    await _pump(
      tester,
      const Scaffold(
        body: SizedBox.shrink(),
        bottomNavigationBar: DesktopPlayerBar(),
      ),
    );

    expect(_entry, findsOneWidget, reason: '底部播放栏必须有评论入口');

    // 位置断言：入口在 Slider 的右侧、且与它在同一行（y 中心接近）。
    final sliderRect = tester.getRect(find.byType(Slider));
    final entryRect = tester.getRect(_entry);
    expect(
      entryRect.left,
      greaterThan(sliderRect.right),
      reason: '入口应当排在进度条右边，而不是屏幕另一角',
    );
    expect(
      (entryRect.center.dy - sliderRect.center.dy).abs(),
      lessThan(40),
      reason: '入口与进度条应在同一水平带里，否则又回到"太偏"',
    );

    await tester.tap(_entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('右侧正在播放面板：入口紧贴进度条上方那一排', (tester) async {
    await _pump(
      tester,
      const Scaffold(
        body: SizedBox(
          width: 380,
          height: 800,
          child: DesktopNowPlayingPanel(),
        ),
      ),
    );

    expect(_entry, findsOneWidget, reason: '右侧面板也要有入口');

    final sliderRect = tester.getRect(find.byType(Slider).first);
    final entryRect = tester.getRect(_entry);
    expect(
      entryRect.bottom,
      lessThanOrEqualTo(sliderRect.top + 1),
      reason: '入口应在面板进度条的上方一排，而不是标题栏',
    );
  });

  testWidgets('窄窗口下播放栏不溢出（多一个入口不能把这一排挤爆）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerProvider.overrideWith((ref) => _Player())],
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox.shrink(),
            bottomNavigationBar: DesktopPlayerBar(),
          ),
        ),
      ),
    );
    await tester.pump();

    // RenderFlex 溢出在测试里表现为异常；桌面端历史上被这东西坑过（玩家栏在
    // 800 宽下溢出 57px），所以这里把它变成红灯。
    expect(tester.takeException(), isNull);
    expect(_entry, findsOneWidget);
  });

  testWidgets('全屏播放页：入口在"音质/喜欢/下载"那一排，且只在正文里出现一次', (tester) async {
    await _pump(tester, const PlayerDesktopPage());
    await tester.pump();

    expect(
      _entry,
      findsOneWidget,
      reason: '全屏播放器必须有评论入口（用户 2026-12-07 反馈"这里根本没有"）',
    );

    // 位置：与音质芯片同一排（垂直中心接近），且在进度条上方 —— 也就是
    // "音质那一行"，而不是又回到标题栏。
    final qualityText = find.text('标准');
    expect(qualityText, findsOneWidget);
    final qualityRect = tester.getRect(qualityText);
    final entryRect = tester.getRect(_entry);
    expect(
      (entryRect.center.dy - qualityRect.center.dy).abs(),
      lessThan(20),
      reason: '入口应与音质芯片同一排',
    );
    expect(
      entryRect.bottom,
      lessThan(tester.getRect(find.byType(Slider).first).top),
      reason: '这一排在进度条上方',
    );
    expect(
      entryRect.top,
      greaterThan(tester.getRect(find.text('正在播放').first).bottom),
      reason: '不在标题栏里（标题栏那处已撤掉）',
    );

    // 与邻居不重叠：这一排右边是"喜欢"，左边是音质芯片。数字胶囊变成
    // Row 里的实体元素后，邻居必须整体右移，而不是被压住（用户截图里的问题）。
    final heart = tester.getRect(find.byIcon(Icons.favorite_border));
    expect(
      entryRect.right,
      lessThanOrEqualTo(heart.left),
      reason: '评论入口（含 "999+" 胶囊）不能盖住喜欢按钮',
    );
    expect(tester.takeException(), isNull, reason: '这一排不能溢出');
  });
}
