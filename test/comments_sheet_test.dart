import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_settings_provider.dart';
import 'package:mconnect/features/comments/presentation/widgets/comments_sheet.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/music_comment.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/platform/base/platform_registry.dart';

import 'fake_music_platform.dart';

const _song = Song(
  id: 'song-1',
  platform: PlatformType.netease,
  name: '测试歌曲',
  artists: [Artist(id: 'a1', name: '歌手')],
);

MusicComment _comment(String id, String content) => MusicComment(
  id: id,
  content: content,
  createdAt: DateTime(2026, 11, 18, 10),
  authorName: '用户',
  likeCount: 3,
);

CommentPage _page({
  List<MusicComment> hot = const [],
  List<MusicComment> latest = const [],
  int total = 0,
  bool hasMore = false,
}) => CommentPage(hot: hot, latest: latest, total: total, hasMore: hasMore);

Future<void> _pumpSheet(
  WidgetTester tester,
  FakeMusicPlatform platform,
) async {
  PlatformRegistry.register(platform);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        commentsSettingsStoreProvider.overrideWithValue(
          MemoryCommentsSettingsStore(),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(body: CommentsSheet(song: _song)),
      ),
    ),
  );
  // 首帧 → post-frame 触发 load → 等异步结果落地
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('渲染热门/最新两个 tab，默认停热门', (tester) async {
    final platform = FakeMusicPlatform()
      ..pageBuilder = (_) => _page(
        hot: [_comment('h1', '这是热门评论')],
        latest: [_comment('c1', '这是最新评论')],
        total: 2,
      );

    await _pumpSheet(tester, platform);
    await tester.pumpAndSettle();

    expect(find.text('热门'), findsOneWidget);
    expect(find.text('最新'), findsOneWidget);
    expect(find.text('这是热门评论'), findsOneWidget);
    expect(find.text('这是最新评论'), findsNothing);

    await tester.tap(find.text('最新'));
    await tester.pumpAndSettle();
    expect(find.text('这是最新评论'), findsOneWidget);
  });

  testWidgets('一条评论都没有时显示空态，而不是转圈或错误', (tester) async {
    final platform = FakeMusicPlatform()..pageBuilder = (_) => CommentPage.empty;

    await _pumpSheet(tester, platform);
    await tester.pumpAndSettle();

    expect(find.text('还没有评论'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('暂时读不到评论'), findsNothing);
  });

  testWidgets('滚到底自动翻页，翻完显示"没有更多了"', (tester) async {
    final platform = FakeMusicPlatform()
      ..pageBuilder = (request) {
        if (request.offset == 0) {
          return _page(
            latest: [_comment('c1', '第一页评论')],
            total: 2,
            hasMore: true,
          );
        }
        return _page(latest: [_comment('c2', '第二页评论')], total: 2);
      };

    await _pumpSheet(tester, platform);
    // footer 出现 → post-frame 自动 loadMore
    await tester.pumpAndSettle();

    expect(platform.requests.map((r) => r.offset), [0, 1]);
    expect(find.text('第二页评论'), findsOneWidget);
    expect(find.text('没有更多了'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
  });

  testWidgets('首屏读取失败显示整块错误态，点重试恢复', (tester) async {
    final platform = FakeMusicPlatform()
      ..readError = NetworkException()
      ..pageBuilder = (_) => _page(latest: [_comment('c1', '恢复后的评论')], total: 1);

    await _pumpSheet(tester, platform);
    await tester.pumpAndSettle();

    expect(find.text('暂时读不到评论'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('恢复后的评论'), findsNothing);

    platform.readError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('恢复后的评论'), findsOneWidget);
    expect(find.text('暂时读不到评论'), findsNothing);
  });

  testWidgets('热门为空时提示 + 自动切到最新', (tester) async {
    final platform = FakeMusicPlatform()
      ..pageBuilder = (_) => _page(
        hot: const [],
        latest: [_comment('c1', '最新里的评论')],
        total: 1,
      );

    await _pumpSheet(tester, platform);
    await tester.pumpAndSettle();

    expect(
      find.text('最新里的评论'),
      findsOneWidget,
      reason: '热门为空时用户不该停在一个空 tab 上',
    );
    expect(find.text('还没有热门评论'), findsNothing);
  });

  testWidgets('平台不支持评论时不会静默显示"还没有评论"', (tester) async {
    final platform = FakeMusicPlatform(commentSupport: false);

    await _pumpSheet(tester, platform);
    await tester.pumpAndSettle();

    expect(platform.requests, isEmpty);
    expect(find.text('暂时读不到评论'), findsOneWidget);
    expect(find.text('还没有评论'), findsNothing);
  });
}
