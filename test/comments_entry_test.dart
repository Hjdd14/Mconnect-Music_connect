import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_provider.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_settings_provider.dart';
import 'package:mconnect/features/comments/presentation/widgets/comment_entry_button.dart';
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

const _commentKey = (platform: PlatformType.netease, songId: 'song-1');

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required FakeMusicPlatform platform,
  required bool enabled,
}) async {
  PlatformRegistry.register(platform);
  final container = ProviderContainer(
    overrides: [
      commentsSettingsStoreProvider.overrideWithValue(
        MemoryCommentsSettingsStore({'enabled': enabled}),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(
          body: Center(child: CommentEntryButton(song: _song)),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  testWidgets('设置里关掉评论入口后按钮不存在，且一个请求都不发', (tester) async {
    final platform = FakeMusicPlatform()
      ..pageBuilder = (_) => CommentPage(latest: const [], total: 99);

    await _pump(tester, platform: platform, enabled: false);

    expect(find.byKey(const ValueKey('comments_entry_button')), findsNothing);
    expect(platform.requests, isEmpty);
  });

  testWidgets('平台不支持评论时不渲染入口（而不是点了报错）', (tester) async {
    await _pump(
      tester,
      platform: FakeMusicPlatform(commentSupport: false),
      enabled: true,
    );

    expect(find.byKey(const ValueKey('comments_entry_button')), findsNothing);
  });

  testWidgets('没有评论时不显示角标', (tester) async {
    final platform = FakeMusicPlatform()
      ..pageBuilder = (_) => CommentPage.empty;

    await _pump(tester, platform: platform, enabled: true);

    expect(find.byKey(const ValueKey('comments_entry_button')), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(find.byIcon(Icons.mode_comment_outlined), findsOneWidget);
  });

  testWidgets('已加载评论后角标显示总数', (tester) async {
    final platform = FakeMusicPlatform()
      ..pageBuilder = (_) => CommentPage(
        latest: [
          MusicComment(
            id: 'c1',
            content: '评论',
            createdAt: DateTime(2026, 11, 18),
            authorName: '用户',
          ),
        ],
        total: 42,
      );
    final container = await _pump(tester, platform: platform, enabled: true);

    await container.read(commentsProvider(_commentKey).notifier).load();
    await tester.pump();

    expect(find.text('42'), findsOneWidget);
  });

  testWidgets('角标超过 999 截断成 999+', (tester) async {
    final platform = FakeMusicPlatform()
      ..pageBuilder = (_) => CommentPage(
        latest: [
          MusicComment(
            id: 'c1',
            content: '评论',
            createdAt: DateTime(2026, 11, 18),
            authorName: '用户',
          ),
        ],
        total: 123456,
      );
    final container = await _pump(tester, platform: platform, enabled: true);

    await container.read(commentsProvider(_commentKey).notifier).load();
    await tester.pump();

    expect(find.text('999+'), findsOneWidget);
  });
}
