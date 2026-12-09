import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/features/auth/presentation/providers/auth_provider.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_provider.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_settings_provider.dart';
import 'package:mconnect/features/comments/presentation/widgets/comment_composer.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/models/user.dart';
import 'package:mconnect/platform/base/platform_registry.dart';

import 'fake_music_platform.dart';

const _song = Song(
  id: 'song-1',
  platform: PlatformType.netease,
  name: '测试歌曲',
  artists: [Artist(id: 'a1', name: '歌手')],
);

const _commentKey = (platform: PlatformType.netease, songId: 'song-1');

/// `state` 是 protected，所以测试从子类里改。
class _FakeAuth extends AuthNotifier {
  void apply(AuthState next) => state = next;
}

AuthNotifier _auth({required bool loggedIn}) {
  final auth = _FakeAuth();
  auth.apply(
    AuthState(
      loggedUsers: loggedIn
          ? {
              PlatformType.netease: const User(
                id: 'u1',
                nickname: '我自己',
                avatarUrl: 'http://cdn/a.png',
                platform: PlatformType.netease,
              ),
            }
          : const {},
    ),
  );
  return auth;
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required FakeMusicPlatform platform,
  required bool allowPosting,
  required bool loggedIn,
}) async {
  PlatformRegistry.register(platform);
  final container = ProviderContainer(
    overrides: [
      commentsSettingsStoreProvider.overrideWithValue(
        MemoryCommentsSettingsStore({
          'enabled': true,
          'allowPosting': allowPosting,
        }),
      ),
      authProvider.overrideWith((ref) => _auth(loggedIn: loggedIn)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: CommentComposer(song: _song)),
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  testWidgets('设置里没打开"允许发表评论"时整块不渲染', (tester) async {
    await _pump(
      tester,
      platform: FakeMusicPlatform(),
      allowPosting: false,
      loggedIn: true,
    );

    expect(find.byKey(const ValueKey('comments_input')), findsNothing);
    expect(find.byKey(const ValueKey('comments_send')), findsNothing);
    expect(find.text('登录后可评论'), findsNothing);
  });

  testWidgets('平台不支持发评论时整块不渲染（只读平台不该有永远失败的发送键）', (
    tester,
  ) async {
    await _pump(
      tester,
      platform: FakeMusicPlatform(postingSupport: false),
      allowPosting: true,
      loggedIn: true,
    );

    expect(find.byKey(const ValueKey('comments_input')), findsNothing);
    expect(find.byKey(const ValueKey('comments_send')), findsNothing);
  });

  testWidgets('未登录时禁用输入并给出可点的登录提示', (tester) async {
    await _pump(
      tester,
      platform: FakeMusicPlatform(),
      allowPosting: true,
      loggedIn: false,
    );

    expect(find.byKey(const ValueKey('comments_login_prompt')), findsOneWidget);
    expect(find.text('未登录'), findsOneWidget);
    expect(find.text('登录后可评论'), findsOneWidget);
    expect(find.byKey(const ValueKey('comments_input')), findsNothing);
  });

  testWidgets('发送成功：清空输入 + 提示 + 新评论前插到列表', (tester) async {
    final platform = FakeMusicPlatform();
    final container = await _pump(
      tester,
      platform: platform,
      allowPosting: true,
      loggedIn: true,
    );

    await tester.enterText(
      find.byKey(const ValueKey('comments_input')),
      '这首歌真好听',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('comments_send')));
    await tester.pump();
    await tester.pump();

    expect(platform.posts.single.content, '这首歌真好听');
    final state = container.read(commentsProvider(_commentKey));
    expect(state.latest, hasLength(1));
    expect(state.latest.first.content, '这首歌真好听');
    expect(
      state.latest.first.authorName,
      '我自己',
      reason: '平台接口只回布尔，作者信息必须由 UI 从登录用户带进来',
    );
    expect(find.text('评论已发送'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('comments_input')))
          .controller
          ?.text,
      isEmpty,
    );
  });

  testWidgets('发送失败：SnackBar 带重试', (tester) async {
    final platform = FakeMusicPlatform()
      ..postError = ApiException(message: '平台说不行');
    await _pump(
      tester,
      platform: platform,
      allowPosting: true,
      loggedIn: true,
    );

    await tester.enterText(find.byKey(const ValueKey('comments_input')), '试试');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('comments_send')));
    await tester.pump();
    await tester.pump();

    expect(find.byType(SnackBarAction), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(platform.posts, hasLength(1));
  });

  testWidgets('提交中禁用发送按钮，避免连点打三个请求', (tester) async {
    final gate = Completer<bool>();
    final platform = FakeMusicPlatform()..postGate = gate;
    await _pump(
      tester,
      platform: platform,
      allowPosting: true,
      loggedIn: true,
    );

    await tester.enterText(find.byKey(const ValueKey('comments_input')), '慢一点');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('comments_send')));
    await tester.pump();

    final button = tester.widget<IconButton>(
      find.byKey(const ValueKey('comments_send')),
    );
    expect(button.onPressed, isNull, reason: '提交中按钮必须是禁用的');

    gate.complete(true);
    await tester.pump();
    await tester.pump();
    expect(platform.posts, hasLength(1));
  });
}
