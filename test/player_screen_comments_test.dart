import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/components/app_slider.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_settings_provider.dart';
import 'package:mconnect/features/comments/presentation/widgets/comments_sheet.dart';
import 'package:mconnect/features/library/presentation/providers/my_playlists_provider.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/features/player/presentation/screens/player_screen.dart';
import 'package:mconnect/lyrics/lyrics_display_settings.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/music_comment.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/playlist.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/platform/base/platform_registry.dart';

import 'fake_music_platform.dart';
import 'support/content_page_fakes.dart';

const _song = Song(
  id: 'song-1',
  platform: PlatformType.netease,
  name: '正在播放的歌',
  artists: [Artist(id: 'a1', name: '歌手')],
);

/// 播放页需要一条"正在播放"的歌才会渲染 actions 区。
class _SeededPlayer extends PlayerNotifier {
  _SeededPlayer({bool isPlaying = false})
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
      isPlaying: isPlaying,
    );
  }
}

/// 歌单选择器在自己的 initState 里 `ref.read(myPlaylistsProvider.notifier).load()`，
/// 而 [MyPlaylistsNotifier.load] 第一行就同步改 state —— 在 build 期间改 provider
/// 会直接触发 Riverpod 的断言。这里换成"不碰 state"的实现，让本文件只测播放页
/// 自己的行为（选择器本身有自己的测试文件）。
class _QuietMyPlaylists extends MyPlaylistsNotifier {
  @override
  Future<void> load() async {}
}

Future<void> _pumpPlayerScreen(
  WidgetTester tester, {
  required FakeMusicPlatform platform,
  bool commentsEnabled = true,
  bool isPlaying = false,
  List<Override> overrides = const [],
}) async {
  PlatformRegistry.register(platform);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playerProvider.overrideWith(
          (ref) => _SeededPlayer(isPlaying: isPlaying),
        ),
        commentsSettingsStoreProvider.overrideWithValue(
          MemoryCommentsSettingsStore({'enabled': commentsEnabled}),
        ),
        myPlaylistsProvider.overrideWith((ref) => _QuietMyPlaylists()),
        ...overrides,
      ],
      child: const MaterialApp(home: PlayerScreen()),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('进度条是 AppSlider，圆形播放键仍在且可点', (tester) async {
    await _pumpPlayerScreen(tester, platform: FakeMusicPlatform());

    // 1. The progress bar is the shared skin, not a raw Slider.
    expect(find.byType(AppSlider), findsOneWidget);
    final slider = tester.widget<AppSlider>(find.byType(AppSlider));
    expect(slider.onChangeEnd, isNotNull, reason: '拖动结束必须仍然会 seek');
    expect(slider.onChanged, isNotNull);

    // 2. The brand disc is still there: one play glyph, inside an enabled
    // IconButton. `onPressed == null` is how Flutter renders a disabled button,
    // so a non-null handler is exactly "still clickable".
    final playIcon = find.byIcon(Icons.play_arrow);
    expect(playIcon, findsOneWidget, reason: '播放键不能在这一轮里消失');
    final playButton = find
        .ancestor(of: playIcon, matching: find.byType(InkWell))
        .first;
    final button = tester.widget<InkWell>(playButton);
    expect(button.onTap, isNotNull, reason: 'onTap==null 就是禁用');
    expect(
      tester.getSize(playButton).shortestSide,
      52,
      reason: '圆形播放键的命中区固定 52dp',
    );
  });

  testWidgets('暂停图标与圆形按钮同心', (tester) async {
    await _pumpPlayerScreen(
      tester,
      platform: FakeMusicPlatform(),
      isPlaying: true,
    );
    final pauseIcon = find.byIcon(Icons.pause);
    expect(pauseIcon, findsOneWidget);
    final disc = find
        .ancestor(of: pauseIcon, matching: find.byType(InkWell))
        .first;
    expect(tester.getSize(disc), const Size(52, 52));
    final discCenter = tester.getCenter(disc);
    final iconCenter = tester.getCenter(pauseIcon);
    expect((discCenter - iconCenter).distance, lessThanOrEqualTo(0.5));
  });

  testWidgets('点击空白处打开歌词，再点空白处关闭', (tester) async {
    await _pumpPlayerScreen(tester, platform: FakeMusicPlatform());
    final title = find.text('正在播放的歌');
    expect(title, findsOneWidget);

    await tester.tap(title);
    await tester.pump(const Duration(milliseconds: 350));
    final panel = find.byKey(const ValueKey('player_lyrics_panel'));
    expect(panel, findsOneWidget);
    // Borderless: the old translucent Container is gone; the panel is a bare box.
    expect(tester.widget(panel), isA<SizedBox>());

    // A blank part of the body (outside the inner toggle box).
    await tester.tapAt(const Offset(12, 110));
    await tester.pump(const Duration(milliseconds: 350));
    // AnimatedSwitcher removes the outgoing child on a following frame.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('player_lyrics_panel')), findsNothing);
  });

  testWidgets('打开/关闭歌词的整个过程下方控制区不移动', (tester) async {
    tester.view.physicalSize = const Size(414, 736);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpPlayerScreen(tester, platform: FakeMusicPlatform());
    final sliderTop = tester.getRect(find.byType(AppSlider)).top;

    Future<void> expectSliderStable(String phase) async {
      for (final ms in [80, 100, 180, 300]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(
          tester.getRect(find.byType(AppSlider)).top,
          closeTo(sliderTop, 0.5),
          reason: '$phase 进行中（累计再 +${ms}ms）控制区发生了位移',
        );
      }
    }

    // 打开歌词
    await tester.tap(find.text('正在播放的歌'));
    await tester.pump();
    await expectSliderStable('打开歌词');

    // 关闭歌词
    await tester.tapAt(const Offset(12, 110));
    await tester.pump();
    await expectSliderStable('关闭歌词');
  });

  testWidgets('歌词页的“译”开关切换译文', (tester) async {
    await _pumpPlayerScreen(
      tester,
      platform: FakeMusicPlatform(),
      overrides: [
        lyricsDisplayModeProvider.overrideWith(
          (ref) => LyricsDisplayModeNotifier(),
        ),
      ],
    );
    await tester.tap(find.text('正在播放的歌'));
    await tester.pump(const Duration(milliseconds: 350));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlayerScreen)),
    );
    final toggle = find.byKey(
      const ValueKey('player_lyrics_translation_toggle'),
    );
    expect(
      container.read(lyricsDisplayModeProvider),
      LyricsDisplayMode.bilingual,
    );
    await tester.tap(toggle);
    await tester.pump();
    expect(
      container.read(lyricsDisplayModeProvider),
      LyricsDisplayMode.original,
    );
    await tester.tap(toggle);
    await tester.pump();
    expect(
      container.read(lyricsDisplayModeProvider),
      LyricsDisplayMode.bilingual,
    );
  });

  testWidgets('播放页 icon 组里出现评论入口', (tester) async {
    await _pumpPlayerScreen(
      tester,
      platform: FakeMusicPlatform()..pageBuilder = (_) => CommentPage.empty,
    );

    expect(find.byKey(const ValueKey('comments_entry_button')), findsOneWidget);
  });

  testWidgets('设置关掉评论后播放页不渲染入口', (tester) async {
    final platform = FakeMusicPlatform();
    await _pumpPlayerScreen(tester, platform: platform, commentsEnabled: false);

    expect(find.byKey(const ValueKey('comments_entry_button')), findsNothing);
    expect(platform.requests, isEmpty);
  });

  testWidgets('平台不支持评论时不渲染入口', (tester) async {
    await _pumpPlayerScreen(
      tester,
      platform: FakeMusicPlatform(commentSupport: false),
    );

    expect(find.byKey(const ValueKey('comments_entry_button')), findsNothing);
  });

  testWidgets('更多菜单里有评论项，点了打开评论弹层', (tester) async {
    final platform = FakeMusicPlatform()
      ..pageBuilder = (_) => CommentPage(
        latest: [
          MusicComment(
            id: 'c1',
            content: '来自弹层的评论',
            createdAt: DateTime(2026, 11, 18),
            authorName: '用户',
          ),
        ],
        total: 1,
      );
    await _pumpPlayerScreen(tester, platform: platform);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('评论'), findsOneWidget);

    await tester.tap(find.text('评论'));
    await tester.pumpAndSettle();

    expect(find.byType(CommentsSheet), findsOneWidget);
    expect(find.text('来自弹层的评论'), findsOneWidget);
  });

  testWidgets('入口按钮直接打开评论弹层', (tester) async {
    await _pumpPlayerScreen(
      tester,
      platform: FakeMusicPlatform()..pageBuilder = (_) => CommentPage.empty,
    );

    await tester.tap(find.byKey(const ValueKey('comments_entry_button')));
    await tester.pumpAndSettle();

    expect(find.byType(CommentsSheet), findsOneWidget);
  });

  testWidgets('加歌单失败的 toast 带重试按钮', (tester) async {
    final platform = FakeMusicPlatform()
      // 目标歌单必须挂在"已注册的平台"上：选择器是按 playlist.platform 去
      // PlatformRegistry 取实现的，挂一个没注册的平台会走 catch 分支，测到的
      // 就不是"平台拒绝"而是"平台不存在"。
      ..userPlaylists = const [
        Playlist(id: 'p1', name: '我的歌单', platform: PlatformType.netease),
      ];
    // addSongToPlaylist 用基类默认（false），正好模拟"平台拒绝/失败"。
    await _pumpPlayerScreen(tester, platform: platform);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加到平台歌单'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的歌单'));
    await tester.pumpAndSettle();

    expect(find.textContaining('添加失败'), findsOneWidget);
    expect(
      find.byType(SnackBarAction),
      findsOneWidget,
      reason: '失败提示必须带重试，否则用户只能退出播放页再进来一遍',
    );
    expect(find.text('重试'), findsOneWidget);
  });
}
