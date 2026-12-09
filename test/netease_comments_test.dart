import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/l10n/l10n.dart';
import 'package:mconnect/models/music_comment.dart';
import 'package:mconnect/platform/netease/netease_api.dart';
import 'package:mconnect/platform/netease/netease_platform.dart';

/// 真实响应的裁剪版（歌曲 `186016`《晴天》，2026-11-18 匿名抓取）。
///
/// 来源 `tool/probe/netease/out/01_plain_v1_post.json` 与 `A_limit_100.json`
/// 的 `comments[0..2]`（首页）与 `comments[20..22]`（offset=20 那页）——
/// 字段没有手编，连 `beReplied` 引用块都是服务端原样。
Map<String, dynamic> _fixture(String name) {
  final file = File('test/fixtures/comments/$name');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

/// 假网易云后端：登录、用户信息、评论列表（按 query 的 offset 回放 fixture）、
/// 发评论四个接口。
///
/// 记录每一个 [RequestOptions]，因为评论接口的**参数位置**本身就被测
/// —— 参数落进 body 会被服务端静默丢弃（HTTP 仍 200，数据永远第一页）。
class _FakeBackend {
  _FakeBackend({
    this.alwaysFirstPage = false,
    this.addCommentResponse = const {'code': 200},
  });

  /// true 时无论 offset 多少都回首页（含 hotComments），用来验证"翻页时 hot
  /// 必须为空"不是靠服务端自觉。
  final bool alwaysFirstPage;

  /// `/api/v1/resource/comments/add` 的响应体（每个用例可以分别给 200/301/-460/…）。
  final Map<String, dynamic> addCommentResponse;

  final List<RequestOptions> requests = [];

  late final Dio dio = _buildDio();

  /// 只属于"评论列表"的请求：登录、用户信息、发评论都不算，断言据此定位。
  List<RequestOptions> get listRequests => requests
      .where((r) => r.path.contains('/api/v1/resource/comments/R_SO_4_'))
      .toList(growable: false);

  List<RequestOptions> get addRequests => requests
      .where((r) => r.path.contains('/api/v1/resource/comments/add'))
      .toList(growable: false);

  Dio _buildDio() {
    final dio = Dio(BaseOptions(baseUrl: 'https://music.163.com'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          final path = options.path;

          if (path.contains('/api/login/cellphone')) {
            handler.resolve(
              _json(options, {
                'code': 200,
                'cookie': 'MUSIC_U=fake-music-u; __csrf=csrf-from-login',
              }),
            );
            return;
          }
          if (path.contains('/api/nuser/account/get')) {
            handler.resolve(
              _json(options, {
                'profile': {'userId': 42, 'nickname': 'tester'},
              }),
            );
            return;
          }
          if (path.contains('/api/v1/resource/comments/add')) {
            handler.resolve(_json(options, addCommentResponse));
            return;
          }
          if (path.contains('/api/v1/resource/comments/R_SO_4_')) {
            final offset =
                int.tryParse('${options.queryParameters['offset']}') ?? 0;
            handler.resolve(
              _json(
                options,
                _fixture(
                  alwaysFirstPage || offset == 0
                      ? 'netease_first_page.json'
                      : 'netease_second_page.json',
                ),
              ),
            );
            return;
          }
          handler.next(options);
        },
      ),
    );
    return dio;
  }

  Response<Map<String, dynamic>> _json(
    RequestOptions options,
    Map<String, dynamic> data,
  ) {
    return Response<Map<String, dynamic>>(
      requestOptions: options,
      statusCode: 200,
      data: data,
    );
  }
}

/// 让 [NeteasePlatform] 真的走到"已登录"：走现有手机号登录链路并断言成功，
/// 这样 [NeteasePlatform.isLoggedIn] / supportsCommentPosting 的取值才有意义。
Future<NeteasePlatform> _loggedInPlatform(_FakeBackend backend) async {
  final platform = NeteasePlatform(api: NeteaseApi(dio: backend.dio));
  final login = await platform.loginByPhone('13800000000', '1234');
  expect(login.success, isTrue, reason: '测试前置：登录链路必须能建立登录态');
  return platform;
}

void main() {
  group('NeteasePlatform.getComments', () {
    test('翻页参数进 URL query，且第二页首条评论与首页不同（防 body 被静默丢弃）', () async {
      final backend = _FakeBackend();
      final platform = NeteasePlatform(api: NeteaseApi(dio: backend.dio));

      final first = await platform.getComments('186016');
      final second = await platform.getComments('186016', offset: 20);

      final listRequests = backend.listRequests;
      expect(listRequests, hasLength(2));

      // 端点是实测可用的 /api/v1 歌曲线程（/api/v2 是 404「接口未找到」）。
      expect(
        listRequests.first.path,
        '/api/v1/resource/comments/R_SO_4_186016',
      );

      // ⚠️ 本组断言的**存在理由**：offset/limit 落进 body 时，服务端会在缺
      // Content-Type 的情况下整体丢弃参数、回落 offset=0/limit=10，HTTP 还
      // 是 200 —— 表现是"永远第一页"，没有任何错误信号。
      expect(listRequests.first.queryParameters['offset'], 0);
      expect(listRequests.first.queryParameters['limit'], 20);
      expect(listRequests.last.queryParameters['offset'], 20);
      expect(listRequests.last.uri.toString(), contains('offset=20'));
      expect(listRequests.last.uri.queryParameters['rid'], 'R_SO_4_186016');
      // 参数没有退化进 body：GET 的 data 必须为空。
      expect(listRequests.last.data, isNull);

      // 服务端原样数据：首页首条 5283361886，offset=20 首条 3159514782。
      expect(first.latest.first.id, '5283361886');
      expect(second.latest.first.id, '3159514782');
      expect(second.latest.first.id, isNot(first.latest.first.id));
      expect(second.total, first.total);
    });

    test('hotComments 只在 offset==0 返回；翻页时即使服务端回传也清空', () async {
      final firstBackend = _FakeBackend();
      final first = await NeteasePlatform(
        api: NeteaseApi(dio: firstBackend.dio),
      ).getComments('186016');

      expect(first.hot.map((c) => c.id), ['4956438', '5453734']);
      expect(first.latest, hasLength(3));

      // 服务端"不老实"的情形：offset=20 的响应里仍然带着 hotComments。
      final backend = _FakeBackend(alwaysFirstPage: true);
      final second = await NeteasePlatform(
        api: NeteaseApi(dio: backend.dio),
      ).getComments('186016', offset: 20);

      expect(second.hot, isEmpty, reason: '翻页时热评必须为空，否则 UI 会重复插入');
      expect(second.latest, isNotEmpty);
    });

    test('单条评论字段按实测响应映射，引用块取 beReplied[0]', () async {
      final backend = _FakeBackend();
      final platform = NeteasePlatform(api: NeteaseApi(dio: backend.dio));

      final page = await platform.getComments('186016');
      final comment = page.latest.firstWhere((c) => c.id == '5283361886');

      expect(comment.content, isNotEmpty);
      expect(comment.authorName, '用户I');
      expect(
        comment.authorAvatar,
        startsWith('http://'),
        reason: '头像实测都是明文 http（126.net 在 Android 明文白名单里）',
      );
      expect(comment.likeCount, 11930);
      // time 是毫秒时间戳（1618057027143 → 2021-04-10）。
      expect(comment.createdAt.millisecondsSinceEpoch, 1618057027143);
      // 匿名态服务端恒回 liked=false —— 不能拿 likeCount>0 反推。
      expect(comment.likedByMe, isFalse);

      // 引用块 = 被回复的那条原评论（不是回复本身）。
      expect(comment.hasQuote, isTrue);
      expect(comment.repliedToAuthor, '用户J');
      expect(comment.repliedToText, '晴天吗');

      final plain = page.latest.firstWhere((c) => c.id == '5257496022');
      expect(plain.repliedToText, isNull);
      expect(plain.repliedToAuthor, isNull);
      expect(plain.hasQuote, isFalse);
    });

    test('total 与 more 原样透传（total 极大、hasMore 以服务端 more 为准）', () async {
      final backend = _FakeBackend();
      final page = await NeteasePlatform(
        api: NeteaseApi(dio: backend.dio),
      ).getComments('186016');

      expect(page.total, 1969866);
      expect(page.hasMore, isTrue);
      expect(page.effectiveTotal, 1969866);
    });

    test('limit/offset 被钳到服务端真实生效区间（>100 会被静默回退成 20）', () async {
      final backend = _FakeBackend();
      final api = NeteaseApi(dio: backend.dio);

      await api.songComments('186016', offset: 5000, limit: 500);

      expect(backend.requests.single.queryParameters['limit'], 100);
      expect(backend.requests.single.queryParameters['offset'], 1000);
      expect(NeteaseApi.maxCommentLimit, 100);
      expect(NeteaseApi.maxCommentOffset, 1000);
    });

    test('能力位：评论可读与登录无关，发评论才需要登录', () async {
      final anonymousBackend = _FakeBackend();
      final anonymous = NeteasePlatform(
        api: NeteaseApi(dio: anonymousBackend.dio),
      );
      expect(anonymous.supportsComments, isTrue);
      expect(anonymous.supportsCommentPosting, isFalse);

      final loggedIn = await _loggedInPlatform(_FakeBackend());
      expect(loggedIn.supportsComments, isTrue);
      expect(loggedIn.supportsCommentPosting, isTrue);
    });
  });

  group('NeteasePlatform.postComment', () {
    test('200 → true；参数（threadId/content/csrf_token）在 query 里', () async {
      final backend = _FakeBackend();
      final platform = await _loggedInPlatform(backend);
      final csrf = platform.api.csrf;

      final ok = await platform.postComment('186016', '  好听  ');

      expect(ok, isTrue);
      final addRequest = backend.addRequests.single;
      expect(addRequest.method, 'POST');
      expect(addRequest.queryParameters['threadId'], 'R_SO_4_186016');
      expect(
        addRequest.queryParameters['content'],
        '好听',
        reason: '正文要去掉首尾空白',
      );
      expect(addRequest.queryParameters['csrf_token'], csrf);
      expect(addRequest.uri.toString(), contains('threadId=R_SO_4_186016'));
    });

    test('301 → 抛"需要登录"，不是笼统的失败', () async {
      final platform = await _loggedInPlatform(
        _FakeBackend(addCommentResponse: const {'code': 301}),
      );

      await expectLater(
        platform.postComment('186016', '好听'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            ApiErrorCode.loginExpired,
          ),
        ),
      );
    });

    test('-460 → 抛"操作太频繁"', () async {
      final platform = await _loggedInPlatform(
        _FakeBackend(addCommentResponse: const {'code': -460}),
      );

      await expectLater(
        platform.postComment('186016', '好听'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', -460)
              .having(
                (e) => e.message,
                'message',
                zhAppLocalizations.commentsTooFrequent,
              ),
        ),
      );
    });

    test('未登录直接抛"需要登录"，且不发请求（匿名必 301，别浪费往返）', () async {
      final backend = _FakeBackend();
      final platform = NeteasePlatform(api: NeteaseApi(dio: backend.dio));

      await expectLater(
        platform.postComment('186016', '好听'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            ApiErrorCode.loginExpired,
          ),
        ),
      );
      expect(backend.requests, isEmpty);
    });

    test('其它错误码：文案不带 "null"，也不丢原始 code', () async {
      final platform = await _loggedInPlatform(
        _FakeBackend(
          // 实测：失败响应体里 message/msg 都是 null。
          addCommentResponse: const {'code': -447, 'message': null, 'msg': null},
        ),
      );

      await expectLater(
        platform.postComment('186016', '好听'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', -447)
              .having((e) => e.message, 'message', isNot(contains('null')))
              .having((e) => e.details, 'details', contains('-447')),
        ),
      );
    });
  });

  test('解析出来的是共享模型 MusicComment（不是平台私有类型）', () async {
    final backend = _FakeBackend();
    final page = await NeteasePlatform(
      api: NeteaseApi(dio: backend.dio),
    ).getComments('186016');

    expect(page.latest.first, isA<MusicComment>());
    expect(page.hot.first, isA<MusicComment>());
  });
}
