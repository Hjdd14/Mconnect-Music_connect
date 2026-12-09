import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/platform/qq/qq_api.dart';
import 'package:mconnect/platform/qq/qq_endpoints.dart';
import 'package:mconnect/platform/qq/qq_platform.dart';

/// QQ 评论接口的回归网（实测 2026-11-18，匿名无 Cookie）。
///
/// 这条链路上有三种**假成功**，每一个都能让 UI 平静地显示"这首歌没有评论"：
///   ① 把 songmid 当 BizId 传 —— 服务端不报错，只回 `req_0.code=10000` + 空列表；
///   ② 只看外层 `code` 判断成败 —— 它永远是 0；
///   ③ 把 `PageSize>25` 传上去 —— 整页失败（`code=10000`），不是截断。
/// 所以这里每一组断言都对应其中一种，且 fixture 全部是真实响应的裁剪。
void main() {
  group('numericSongIdFor：songmid → 数字 songid', () {
    test('用真实 fcg_play_single_song 响应解析出 data[0].id', () async {
      final requests = <String>[];
      final api = QqApi(
        dio: _jsonDio(
          _fixture('qq_song_detail.json'),
          requests: requests,
        ),
      );

      final id = await api.numericSongIdFor('001fsNdn1zuZnA');

      // 真实响应：songmid `001fsNdn1zuZnA`（我不难过）→ songid 8136。
      expect(id, '8136');
      // 走的是 1.5 KB 的 song detail 路径，且 songmid 在 query 里。
      expect(requests.single, contains(QqEndpoints.songDetail));
      expect(requests.single, contains('songmid=001fsNdn1zuZnA'));
    });

    test('同一个 songmid 只打一次请求（进程内缓存）', () async {
      final requests = <String>[];
      final api = QqApi(
        dio: _jsonDio(_fixture('qq_song_detail.json'), requests: requests),
      );

      final first = await api.numericSongIdFor('001fsNdn1zuZnA');
      final second = await api.numericSongIdFor('001fsNdn1zuZnA');

      expect(first, '8136');
      expect(second, '8136');
      expect(requests, hasLength(1));
    });

    test('解析不到 data[0].id 时抛 ApiException，而不是返回 null', () async {
      final api = QqApi(
        dio: _jsonDio({
          'code': 0,
          'data': [
            {'mid': '001fsNdn1zuZnA', 'name': '我不难过'},
          ],
        }),
      );

      // 返回 null 会让上层把"解析不到目标"说成"这首歌没有评论"。
      await expectLater(
        api.numericSongIdFor('001fsNdn1zuZnA'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('songComments：请求参数', () {
    test('PageSize 超过 25 被 clamp 到 25（>25 服务端整页失败）', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = QqApi(
        dio: _jsonDio(
          _fixture('qq_new_page0.json'),
          bodies: bodies,
          onBody: true,
        ),
      );

      await api.songComments('8136', pageNum: 1, pageSize: 50);

      final param = bodies.single['req_0']['param'] as Map;
      expect(param['PageSize'], QqApi.maxCommentPageSize);
      expect(param['PageSize'], 25);
      expect(param['PageNum'], 1);
      expect(param['BizId'], '8136');
      expect(param['BizType'], 1);
      expect(param['WithHot'], 1);
      expect(bodies.single['req_0']['module'], QqEndpoints.moduleCommentRead);
      expect(bodies.single['req_0']['method'], QqEndpoints.methodGetNewCommentList);
    });

    test('数字 songid 原样下发，pageSize 默认 25', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = QqApi(
        dio: _jsonDio(
          _fixture('qq_new_page0.json'),
          bodies: bodies,
          onBody: true,
        ),
      );

      await api.songComments('8136');

      final param = bodies.single['req_0']['param'] as Map;
      expect(param['BizId'], '8136');
      expect(param['BizId'], isA<String>());
      expect(param['PageNum'], 0);
    });

    test('传 songmid 直接抛，且一个请求都不发（静默失败的入口被堵住）', () async {
      final requests = <String>[];
      final api = QqApi(
        dio: _jsonDio(_fixture('qq_new_page0.json'), requests: requests),
      );

      await expectLater(
        api.songComments('001fsNdn1zuZnA'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.details,
            'details',
            allOf(contains('numeric songid'), contains('10000')),
          ),
        ),
      );
      expect(requests, isEmpty);
    });
  });

  group('parseCommentRows：静默失败回归', () {
    test('req_0.code=10000 + TotalCmNum=0 + 空列表 → 判定为错误，不是"没有评论"', () {
      // 这就是把 songmid 当 BizId 传上去时服务端的真实响应形状（外层 code 仍是 0）。
      final silentFailure = {
        'code': 0,
        'req_0': {
          'code': 10000,
          'data': {
            'SubCode': 0,
            'Msg': '',
            'TotalCmNum': 0,
            'CommentList': {
              'Comments': <dynamic>[],
              'HasMore': 1,
              'Total': 0,
              'NextOffset': 0,
              'ListType': 3,
            },
            'CommentList2': {'Comments': <dynamic>[], 'ListType': 1},
          },
        },
      };

      expect(
        () => QqApi.parseCommentRows(
          silentFailure,
          pageNum: 0,
          pageSize: 25,
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.details,
            'details',
            contains('req_0.code=10000'),
          ),
        ),
      );
    });

    test('req_0.code=0 且确实没有评论时，不抛错（真的空 ≠ 失败）', () {
      final genuineEmpty = {
        'code': 0,
        'req_0': {
          'code': 0,
          'data': {
            'TotalCmNum': 0,
            'CommentList': {
              'Comments': <dynamic>[],
              'ListType': 3,
            },
            'CommentList2': {'Comments': <dynamic>[], 'ListType': 1},
          },
        },
      };

      final rows = QqApi.parseCommentRows(
        genuineEmpty,
        pageNum: 0,
        pageSize: 25,
      );

      expect(rows.latest, isEmpty);
      expect(rows.hot, isEmpty);
      expect(rows.total, 0);
      expect(rows.hasMore, isFalse);
    });

    test('songComments 也走同一道检查：坏响应不会被当成空结果返回', () async {
      final api = QqApi(
        dio: _jsonDio({
          'code': 0,
          'req_0': {
            'code': 10000,
            'data': {
              'TotalCmNum': 0,
              'CommentList': {'Comments': <dynamic>[]},
              'CommentList2': {'Comments': <dynamic>[]},
            },
          },
        }),
      );

      await expectLater(
        api.songComments('8136'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('parseCommentRows：双列表分离', () {
    late Map<String, dynamic> page0;

    setUp(() {
      page0 = _fixture('qq_new_page0.json') as Map<String, dynamic>;
    });

    test('热门来自 CommentList2、最新来自 CommentList，两摞不串', () {
      final rows = QqApi.parseCommentRows(
        page0,
        pageNum: 0,
        pageSize: 25,
      );

      // 真实数据：最新 4 条（裁剪后）、热门 2 条，昵称与 CmId 完全不同。
      expect(rows.latest, hasLength(4));
      expect(rows.latest.first['Nick'], 'LJY');
      expect(rows.latest.map((c) => c['CmId']), isNot(contains(rows.hot.first['CmId'])));

      expect(rows.hot, hasLength(2));
      // 热门那条是 2 万赞的老评论，昵称带空格 —— 与最新列表第一条不是同一条。
      expect(rows.hot.first['Nick'], '趾 裥 冰 綡');
      expect(rows.hot.first['PraiseNum'], 21186);

      expect(rows.total, 32549);
    });

    test('热门只在首屏返回（PageNum>=1 一律空，即使响应里带了热门）', () {
      final secondPage = Map<String, dynamic>.from(page0);
      // 故意让第二页响应也带上热门：服务端目前会给空数组，这里模拟最坏情况，
      // 断言解析层自己把它清掉，热门不会被拼进第二页。
      final rows = QqApi.parseCommentRows(
        secondPage,
        pageNum: 1,
        pageSize: 25,
      );

      expect(rows.hot, isEmpty);
      expect(rows.latest, isNotEmpty);
    });

    test('hasMore 由"这一页是否装满"推出，不看 HasMore 字段', () {
      // 真实响应里 HasMore 恒为 1、NextOffset 恒为 0，都不能用。
      final full = QqApi.parseCommentRows(page0, pageNum: 0, pageSize: 4);
      final partial = QqApi.parseCommentRows(page0, pageNum: 0, pageSize: 25);

      expect(full.hasMore, isTrue);
      expect(partial.hasMore, isFalse);
    });

    test('评论行里保留了渲染需要的原始字段（时间按秒）', () {
      final rows = QqApi.parseCommentRows(page0, pageNum: 0, pageSize: 25);
      final reply = rows.latest.firstWhere(
        (c) => (c['RepliedComments'] as List).isNotEmpty,
      );

      expect(reply['Content'], '确实一般');
      // PubTime 是**秒**，不是毫秒 —— 乘以 1000 是解析层的事。
      expect(reply['PubTime'], isA<int>());
      expect(reply['PubTime'], lessThan(10000000000));
      expect(reply['CmId'], isA<String>());
      expect(
        (reply['RepliedComments'] as List).first['Content'],
        '这歌一般',
      );
    });
  });

  group('secureUrl：http 头像统一升 https', () {
    test('http://thirdqq.qlogo.cn 被改写成 https', () {
      expect(
        QqApi.secureUrl('http://thirdqq.qlogo.cn/g?b=sdk&k=abc&s=140'),
        'https://thirdqq.qlogo.cn/g?b=sdk&k=abc&s=140',
      );
    });

    test('已经是 https 的原样返回，空值返回 null', () {
      expect(
        QqApi.secureUrl('https://thirdwx.qlogo.cn/mmopen/vi_32/x/132'),
        'https://thirdwx.qlogo.cn/mmopen/vi_32/x/132',
      );
      expect(QqApi.secureUrl(null), isNull);
      expect(QqApi.secureUrl(''), isNull);
      expect(QqApi.secureUrl('   '), isNull);
      expect(QqApi.secureUrl('null'), isNull);
    });
  });

  group('QqPlatform.getComments：平台层组装', () {
    late List<String> requests;
    late List<Map<String, dynamic>> musicuBodies;
    late QqPlatform platform;

    setUp(() {
      requests = <String>[];
      musicuBodies = <Map<String, dynamic>>[];
      platform = QqPlatform(
        api: QqApi(
          dio: _routedDio(
            songDetail: _fixture('qq_song_detail.json'),
            musicu: _fixture('qq_new_page0.json'),
            requests: requests,
            musicuBodies: musicuBodies,
          ),
        ),
      );
    });

    test('songmid 先换成数字 songid 再去读评论（BizId 不是 songmid）', () async {
      await platform.getComments('001fsNdn1zuZnA');

      final param = musicuBodies.single['req_0']['param'] as Map;
      expect(param['BizId'], '8136');
      // 换成 songmid 的话服务端只会静默回空 —— 这条断言就是那个 bug 的哨兵。
      expect(param['BizId'], isNot('001fsNdn1zuZnA'));
    });

    test('热门来自 CommentList2、最新来自 CommentList', () async {
      final page = await platform.getComments('001fsNdn1zuZnA');

      expect(page.latest, hasLength(4));
      expect(page.latest.first.authorName, 'LJY');
      expect(page.hot, hasLength(2));
      expect(page.hot.first.authorName, '趾 裥 冰 綡');
      // 两摞不串：热门第一条不在最新里。
      expect(
        page.latest.map((c) => c.id),
        isNot(contains(page.hot.first.id)),
      );
      expect(page.total, 32549);
      expect(page.hasMore, isFalse);
      expect(page.isEmpty, isFalse);
    });

    test('PubTime（秒）换算成 2026 年，不是 1970 年', () async {
      final page = await platform.getComments('001fsNdn1zuZnA');

      // 秒当毫秒用会得到 1970-01-21；这一步专门钉住单位。
      expect(page.latest.first.createdAt.year, 2026);
      expect(
        page.latest.first.createdAt.isAfter(DateTime(2023)),
        isTrue,
      );
    });

    test('http 头像统一升 https（Android 9+ 清文被禁会白图）', () async {
      final page = await platform.getComments('001fsNdn1zuZnA');

      for (final comment in [...page.latest, ...page.hot]) {
        final avatar = comment.authorAvatar;
        if (avatar == null) continue;
        expect(avatar.startsWith('https://'), isTrue, reason: avatar);
      }
      // fixture 里第 2 条最新评论的头像就是 http://thirdqq.qlogo.cn。
      expect(page.latest[1].authorAvatar, startsWith('https://thirdqq.qlogo.cn'));
    });

    test('回复关系落到 repliedToText/repliedToAuthor，赞数/我的赞分开', () async {
      final page = await platform.getComments('001fsNdn1zuZnA');
      final reply = page.latest.firstWhere((c) => c.hasQuote);

      expect(reply.content, '确实一般');
      expect(reply.repliedToText, '这歌一般');
      expect(reply.repliedToAuthor, '明天见');
      // IsPraised=0 → likedByMe false；PraiseNum 是别人的赞，不能反推。
      expect(reply.likedByMe, isFalse);
      expect(
        page.latest.every((c) => c.likedByMe == false),
        isTrue,
      );
    });

    test('offset>0 时热门为空（首屏概念），且 PageNum 按 pageSize 换算', () async {
      final page = await platform.getComments('001fsNdn1zuZnA', offset: 25);

      final param = musicuBodies.single['req_0']['param'] as Map;
      expect(param['PageNum'], 1);
      expect(page.hot, isEmpty);
      // 最新照常返回：翻页不能因为"没有热门"而变空。
      expect(page.latest, isNotEmpty);
    });

    test('limit>25 被 clamp 到 25，offset 换算用 clamp 后的 pageSize', () async {
      await platform.getComments('001fsNdn1zuZnA', offset: 50, limit: 100);

      final param = musicuBodies.single['req_0']['param'] as Map;
      expect(param['PageSize'], 25);
      // 50 ~/ 25 = 2，而不是 50 ~/ 100 = 0（后者会让用户永远停在第一页）。
      expect(param['PageNum'], 2);
    });

    test('resolveCommentTarget 覆写为 songmid → 数字 songid', () async {
      expect(
        await platform.resolveCommentTarget('001fsNdn1zuZnA'),
        '8136',
      );
    });

    test('supportsComments=true，未登录时 supportsCommentPosting=false', () {
      expect(platform.supportsComments, isTrue);
      expect(platform.isLoggedIn, isFalse);
      expect(platform.supportsCommentPosting, isFalse);
    });

    test('postComment 未实现时返回 false，绝不假装成功', () async {
      // 假成功会让 UI 清空输入框并提示"已发送"，而评论根本没上去。
      expect(await platform.postComment('001fsNdn1zuZnA', '测试'), isFalse);
    });

    test('"原文已删除"的引用被丢弃，不把"已删除"当引文显示', () async {
      // QQ 实测会把"原文已删除"写成 Content="已删除" + Nick=""；直接映射会让
      // 每一条这种评论都显示一个 "已删除" 的引用块。
      final api = QqApi(
        dio: _routedDio(
          songDetail: _fixture('qq_song_detail.json'),
          musicu: _miniPage([
            {
              'CmId': 'c1',
              'Content': '我还记得',
              'Nick': 'A',
              'PubTime': 1794000000,
              'RepliedComments': [
                {'CmId': 'gone', 'Content': '\u5df2\u5220\u9664', 'Nick': ''},
              ],
            },
            {
              'CmId': 'c2',
              'Content': '同意',
              'Nick': 'B',
              'PubTime': 1794000001,
              'RepliedComments': [
                {'CmId': 'p1', 'Content': '原话', 'Nick': 'C'},
              ],
            },
          ]),
        ),
      );

      final page = await QqPlatform(api: api).getComments('001fsNdn1zuZnA');

      expect(page.latest, hasLength(2));
      expect(page.latest[0].repliedToText, isNull);
      expect(page.latest[0].hasQuote, isFalse);
      expect(page.latest[1].repliedToText, '原话');
      expect(page.latest[1].repliedToAuthor, 'C');
    });
  });
}

/// 读一个真实响应的裁剪版。fixture 里保留了结构（包装键、ListType、
/// TotalCmNum、PopTime 单位、http 头像），只砍掉无关的批量字段。
dynamic _fixture(String name) {
  final file = File('test/fixtures/comments/$name');
  expect(file.existsSync(), isTrue, reason: '缺少 fixture: ${file.path}');
  return jsonDecode(file.readAsStringSync());
}

/// 一个把请求挡在拦截器里的 Dio：记下 URL 和 body，直接返回 [body]。
Dio _jsonDio(
  dynamic body, {
  List<String>? requests,
  List<Map<String, dynamic>>? bodies,
  bool onBody = false,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        requests?.add(options.uri.toString());
        if (onBody && bodies != null) {
          final data = options.data;
          if (data is Map) {
            bodies.add(Map<String, dynamic>.from(data));
          }
        }
        handler.resolve(
          Response(requestOptions: options, statusCode: 200, data: body),
        );
      },
    ),
  );
  return dio;
}

/// 一个按 URL 分流的 Dio：song detail 请求回 [songDetail]，musicu 请求回
/// [musicu]。平台层的 getComments 会先解析 songmid，再读评论，两次请求都要被
/// 挡住 —— 否则"用的是哪个 id"这种断言就无从验证。
Dio _routedDio({
  required dynamic songDetail,
  required dynamic musicu,
  List<String>? requests,
  List<Map<String, dynamic>>? musicuBodies,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final url = options.uri.toString();
        requests?.add(url);
        final isMusicu = url.contains('musicu.fcg');
        if (isMusicu && musicuBodies != null) {
          final data = options.data;
          if (data is Map) {
            musicuBodies.add(Map<String, dynamic>.from(data));
          }
        }
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: isMusicu ? musicu : songDetail,
          ),
        );
      },
    ),
  );
  return dio;
}

/// 一页只有 `CommentList` 的最小响应（用来验证行级映射的边角情况）。
Map<String, dynamic> _miniPage(List<Map<String, dynamic>> rows) => {
  'code': 0,
  'req_0': {
    'code': 0,
    'data': {
      'TotalCmNum': rows.length,
      'CommentList': {'Comments': rows, 'ListType': 3},
      'CommentList2': {'Comments': <dynamic>[], 'ListType': 1},
    },
  },
};
