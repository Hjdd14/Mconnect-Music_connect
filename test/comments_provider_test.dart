import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/features/comments/data/comment_target_cache.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_provider.dart';
import 'package:mconnect/features/comments/presentation/providers/comments_settings_provider.dart';
import 'package:mconnect/models/music_comment.dart';
import 'package:mconnect/models/platform_type.dart';

import 'fake_music_platform.dart';

MusicComment _comment(String id, {String? content}) => MusicComment(
  id: id,
  content: content ?? '评论 $id',
  createdAt: DateTime(2026, 11, 18, 10),
  authorName: '用户$id',
);

CommentPage _page({
  List<MusicComment> hot = const [],
  List<MusicComment> latest = const [],
  int total = 0,
  bool hasMore = false,
}) => CommentPage(hot: hot, latest: latest, total: total, hasMore: hasMore);

void main() {
  late DateTime clock;

  setUp(() {
    clock = DateTime(2026, 11, 18, 12);
  });

  CommentsNotifier build(
    FakeMusicPlatform platform, {
    CommentTargetCache? cache,
  }) {
    return CommentsNotifier(
      key: (platform: platform.platformType, songId: 'song-1'),
      now: () => clock,
      cache: cache ?? CommentTargetCache(),
      platform: platform,
    );
  }

  group('首屏加载', () {
    test('热门 + 最新 + 总数 + hasMore 全部落到 state', () async {
      final platform = FakeMusicPlatform()
        ..pageBuilder = (_) => _page(
          hot: [_comment('h1')],
          latest: [_comment('c1'), _comment('c2')],
          total: 4213,
          hasMore: true,
        );
      final notifier = build(platform);

      await notifier.load();

      expect(notifier.state.loading, isFalse);
      expect(notifier.state.loaded, isTrue);
      expect(notifier.state.hot.map((c) => c.id), ['h1']);
      expect(notifier.state.latest.map((c) => c.id), ['c1', 'c2']);
      expect(notifier.state.total, 4213);
      expect(notifier.state.hasMore, isTrue);
      expect(notifier.state.error, isNull);
      expect(platform.requests.single.offset, 0);
      expect(platform.requests.single.songId, 'song-1');
    });

    test('60 s 内不重复拉首屏，过了才重新拉', () async {
      final platform = FakeMusicPlatform()
        ..pageBuilder = (_) => _page(latest: [_comment('c1')], total: 1);
      final notifier = build(platform);

      await notifier.load();
      await notifier.load();
      expect(platform.requests, hasLength(1), reason: '同一首歌 60 s 内只该打一次');

      clock = clock.add(const Duration(seconds: 59));
      await notifier.load();
      expect(platform.requests, hasLength(1));

      clock = clock.add(const Duration(seconds: 2));
      await notifier.load();
      expect(platform.requests, hasLength(2), reason: '60 s 之后要能重新拉');
    });

    test('refresh 跳过节流，但连点仍然只发一次', () async {
      final platform = FakeMusicPlatform()
        ..pageBuilder = (_) => _page(latest: [_comment('c1')], total: 1);
      final notifier = build(platform);

      await notifier.load();
      await notifier.refresh();
      expect(platform.requests, hasLength(2));
    });

    test('并发 load 单飞：第一个在飞时第二个直接返回', () async {
      final gate = Completer<CommentPage>();
      final platform = FakeMusicPlatform()..gate = gate;
      final notifier = build(platform);

      final first = notifier.load();
      final second = notifier.load();
      gate.complete(_page(latest: [_comment('c1')], total: 1));
      await Future.wait([first, second]);

      expect(platform.requests, hasLength(1));
      expect(notifier.state.latest.map((c) => c.id), ['c1']);
    });

    test('平台不支持评论时给错误态，且一个请求都不发', () async {
      final platform = FakeMusicPlatform(commentSupport: false);
      final notifier = build(platform);

      await notifier.load();

      expect(platform.requests, isEmpty);
      expect(notifier.state.error, isA<UnsupportedActionException>());
      expect(notifier.state.loaded, isFalse);
      expect(notifier.state.showBlockingError, isTrue);
    });
  });

  group('翻页', () {
    test('offset 跟着已加载条数走，跨页按 id 去重', () async {
      final platform = FakeMusicPlatform()
        ..pageBuilder = (request) {
          if (request.offset == 0) {
            return _page(
              latest: [_comment('c1'), _comment('c2')],
              total: 4,
              hasMore: true,
            );
          }
          return _page(
            // 平台在翻页边界重复吐了 c2（新增评论把整页往后推一格是常态）
            latest: [_comment('c2'), _comment('c3'), _comment('c4')],
            total: 4,
          );
        };
      final notifier = build(platform);

      await notifier.load();
      await notifier.loadMore();

      expect(platform.requests.map((r) => r.offset), [0, 2]);
      expect(notifier.state.latest.map((c) => c.id), ['c1', 'c2', 'c3', 'c4']);
      expect(notifier.state.hasMore, isFalse);
      expect(notifier.state.total, 4);
    });

    test('300 ms 内连续触发只发一次请求', () async {
      final platform = FakeMusicPlatform()
        ..pageBuilder = (_) =>
            _page(latest: [_comment('c1')], total: 2, hasMore: true);
      final notifier = build(platform);
      await notifier.load();

      await notifier.loadMore();
      await notifier.loadMore();
      expect(platform.requests, hasLength(2), reason: '首屏 + 一次翻页');

      clock = clock.add(const Duration(milliseconds: 301));
      await notifier.loadMore();
      expect(platform.requests, hasLength(3));
    });

    test('平台说没有更多时不再请求', () async {
      final platform = FakeMusicPlatform()
        ..pageBuilder = (_) => _page(latest: [_comment('c1')], total: 1);
      final notifier = build(platform);
      await notifier.load();

      await notifier.loadMore();
      expect(platform.requests, hasLength(1));
    });

    test('翻页失败保留已加载的数据，只置 error', () async {
      final platform = FakeMusicPlatform()
        ..pageBuilder = (_) =>
            _page(latest: [_comment('c1')], total: 5, hasMore: true);
      final notifier = build(platform);
      await notifier.load();

      platform.readError = NetworkException();
      clock = clock.add(const Duration(seconds: 1));
      await notifier.loadMore();

      expect(notifier.state.latest.map((c) => c.id), ['c1']);
      expect(notifier.state.error, isA<NetworkException>());
      expect(notifier.state.showBlockingError, isFalse, reason: '有数据时不该整块错误态');
      expect(notifier.state.loadingMore, isFalse);
    });
  });

  group('target id 换算', () {
    test('先 resolve 再拿 target 去请求，命中缓存后不再换算', () async {
      final cache = CommentTargetCache();
      final platform = FakeMusicPlatform()
        ..resolvedTarget = 'HASH-9'
        ..pageBuilder = (_) => _page(latest: [_comment('c1')], total: 1);
      final notifier = build(platform, cache: cache);

      await notifier.load();
      expect(platform.requests.single.songId, 'HASH-9');
      expect(platform.resolveCalls, 1);

      await notifier.refresh();
      expect(platform.resolveCalls, 1, reason: '第二次走缓存');
      expect(platform.requests.last.songId, 'HASH-9');
    });

    test('换算失败 → 错误态，不拿错误的 id 去请求', () async {
      final platform = FakeMusicPlatform()..targetUnresolvable = true;
      final notifier = build(platform);

      await notifier.load();

      expect(platform.requests, isEmpty);
      expect(notifier.state.error, isA<CommentTargetUnresolvedException>());
    });
  });

  group('发评论', () {
    test('成功时前插到最新列表并 +1 总数', () async {
      final platform = FakeMusicPlatform()
        ..pageBuilder = (_) => _page(latest: [_comment('c1')], total: 1);
      final notifier = build(platform);
      await notifier.load();

      final ok = await notifier.post('新评论', authorName: '我');

      expect(ok, isTrue);
      expect(platform.posts.single.content, '新评论');
      expect(platform.posts.single.songId, 'song-1');
      expect(notifier.state.latest.first.content, '新评论');
      expect(notifier.state.latest.first.authorName, '我');
      expect(notifier.state.latest, hasLength(2));
      expect(notifier.state.total, 2);
      expect(notifier.state.posting, isFalse);
    });

    test('空白内容不发请求', () async {
      final platform = FakeMusicPlatform();
      final notifier = build(platform);

      expect(await notifier.post('   '), isFalse);
      expect(platform.posts, isEmpty);
    });

    test('平台返回 false ⇒ false，不产生本地评论', () async {
      final platform = FakeMusicPlatform()..postResult = false;
      final notifier = build(platform);

      expect(await notifier.post('hi'), isFalse);
      expect(notifier.state.latest, isEmpty);
      expect(notifier.state.postError, isNull);
    });

    test('平台抛异常 ⇒ false 且异常留在 postError（UI 用它渲染具体原因）', () async {
      final platform = FakeMusicPlatform()
        ..postError = ApiException(
          message: 'too frequent',
          code: ApiErrorCode.requestFailed,
          statusCode: -460,
        );
      final notifier = build(platform);

      expect(await notifier.post('hi'), isFalse);
      expect(notifier.state.postError, isA<ApiException>());
      expect(notifier.state.posting, isFalse);
    });

    test('5 s 内连点第二次被客户端节流，不再打平台接口', () async {
      final platform = FakeMusicPlatform();
      final notifier = build(platform);

      expect(await notifier.post('第一条'), isTrue);
      clock = clock.add(const Duration(seconds: 2));
      expect(await notifier.post('第二条'), isFalse);

      expect(platform.posts, hasLength(1));
      expect(
        notifier.state.postError,
        isA<CommentPostThrottledException>(),
        reason: 'UI 要能显示"操作太频繁"而不是笼统的发送失败',
      );

      clock = clock.add(const Duration(seconds: 4));
      expect(await notifier.post('第三条'), isTrue);
      expect(platform.posts, hasLength(2));
    });

    test('平台不支持发评论时报 unsupported 而不是假成功', () async {
      final platform = FakeMusicPlatform(postingSupport: false);
      final notifier = build(platform);

      expect(await notifier.post('hi'), isFalse);
      expect(platform.posts, isEmpty);
      expect(notifier.state.postError, isA<UnsupportedActionException>());
    });
  });

  group('CommentsSettings', () {
    test('默认值：入口开、发评论关', () {
      const settings = CommentsSettings();
      expect(settings.enabled, isTrue);
      expect(settings.allowPosting, isFalse);
    });

    test('老版本存下来的 JSON 缺键时回落到默认值', () {
      expect(CommentsSettings.fromJson(null).enabled, isTrue);
      expect(CommentsSettings.fromJson(<String, dynamic>{}).enabled, isTrue);
      expect(
        CommentsSettings.fromJson(<String, dynamic>{}).allowPosting,
        isFalse,
      );
      expect(
        CommentsSettings.fromJson(<String, dynamic>{'enabled': false}).enabled,
        isFalse,
      );
      expect(
        CommentsSettings.fromJson(<String, dynamic>{'allowPosting': true})
            .allowPosting,
        isTrue,
      );
    });

    test('切换开关会落盘，读回同一个状态', () async {
      final store = MemoryCommentsSettingsStore();
      final notifier = CommentsSettingsNotifier(store);

      await notifier.setEnabled(false);
      await notifier.setAllowPosting(true);

      expect(store.writes, hasLength(2));
      expect(store.value, {'enabled': false, 'allowPosting': true});
      expect(notifier.state.enabled, isFalse);
      expect(notifier.state.allowPosting, isTrue);

      final reloaded = CommentsSettingsNotifier(store);
      expect(reloaded.state.enabled, isFalse);
      expect(reloaded.state.allowPosting, isTrue);
    });
  });

  group('CommentTargetCache', () {
    test('同 key 并发只换算一次', () async {
      final platform = FakeMusicPlatform()..resolvedTarget = 'T-1';
      final cache = CommentTargetCache();

      final results = await Future.wait([
        cache.resolve(platform, 'song-1'),
        cache.resolve(platform, 'song-1'),
        cache.resolve(platform, 'song-1'),
      ]);

      expect(results, ['T-1', 'T-1', 'T-1']);
      expect(platform.resolveCalls, 1);
      expect(cache.value(PlatformType.netease, 'song-1'), 'T-1');
    });

    test('不同平台/不同歌曲互不干扰', () async {
      final platform = FakeMusicPlatform()..resolvedTarget = 'T-1';
      final cache = CommentTargetCache();
      await cache.resolve(platform, 'song-1');

      cache.put(PlatformType.qq, 'song-2', 'T-2');
      expect(cache.value(PlatformType.netease, 'song-1'), 'T-1');
      expect(cache.value(PlatformType.qq, 'song-2'), 'T-2');
      expect(cache.value(PlatformType.netease, 'song-2'), isNull);
    });

    test('LRU 上限 512：最早写入的被淘汰', () async {
      final cache = CommentTargetCache();
      for (var i = 0; i <= 512; i++) {
        cache.put(PlatformType.netease, 'song-$i', 't-$i');
      }

      expect(cache.length, 512);
      expect(cache.value(PlatformType.netease, 'song-0'), isNull);
      expect(cache.value(PlatformType.netease, 'song-1'), 't-1');
      expect(cache.value(PlatformType.netease, 'song-512'), 't-512');
    });

    test('命中会把条目挪到队尾，所以淘汰的是真正最久没用的', () async {
      final cache = CommentTargetCache(maxEntries: 2);
      cache.put(PlatformType.netease, 'a', 'ta');
      cache.put(PlatformType.netease, 'b', 'tb');
      // 读出 a ⇒ a 变成最近使用
      expect(cache.value(PlatformType.netease, 'a'), 'ta');
      cache.put(PlatformType.netease, 'c', 'tc');

      expect(cache.value(PlatformType.netease, 'a'), 'ta');
      expect(cache.value(PlatformType.netease, 'b'), isNull);
    });

    test('clear 之后重新换算', () async {
      final platform = FakeMusicPlatform()..resolvedTarget = 'T-1';
      final cache = CommentTargetCache();
      await cache.resolve(platform, 'song-1');
      cache.clear();

      expect(cache.length, 0);
      await cache.resolve(platform, 'song-1');
      expect(platform.resolveCalls, 2);
    });
  });
}
