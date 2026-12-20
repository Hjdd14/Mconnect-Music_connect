import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/platform/kugou/kugou_api.dart';
import 'package:mconnect/platform/kugou/kugou_platform.dart';

/// 酷狗读评论（POST /mcomment/v1/cmtlist）有两条不能靠「读代码觉得没问题」的性质，
/// 这里都写成可执行断言：
///
/// 1. **mid 必须是 39 位十进制串**。KugouApi 里原本是 _mid ?? 'mid'，占位值
///    'mid' 在取流接口能过（服务端不校验），但评论接口直接判非法——评论能不能
///    打开全靠这一步。mid 的推导是 BigInt('0x' + md5(guid)).toString()，天然 39 位，
///    这里锁住位数与纯数字，避免有人改回占位串或把 guid 原样发出去。
/// 2. **signature 必须覆盖实际发送的全部参数**。实测少一个 clienttime、或多带一个
///    不发送的参数，服务端都是 err_code=20006 invalid signature。所以测试现场复算
///    签名并与请求参数比对，而不是相信组参代码「应该没漏」。
void main() {
  test('cmtlist 用 POST 打到 gateway.kugou.com 的评论路由', () async {
    final adapter = _CapturingAdapter(_commentPage(page: 1));
    final api = KugouApi(dio: _dioWith(adapter));

    final res = await api.songComments(32100650);

    expect(res['status'], 1);
    expect(adapter.last.uri.host, 'gateway.kugou.com');
    expect(adapter.last.uri.path, '/mcomment/v1/cmtlist');
    expect(adapter.last.method, 'POST');
  });

  test('mid 不再是占位字面量，而是 39 位十进制串且同一实例内稳定', () async {
    final adapter = _CapturingAdapter(_commentPage(page: 1));
    final api = KugouApi(dio: _dioWith(adapter));

    await api.songComments(32100650);
    final first = adapter.last.queryParameters['mid'];

    expect(first, isNot('mid'));
    expect(
      first,
      matches(RegExp(r'^\d{39}$')),
      reason: 'mid = BigInt(0x + md5(guid)).toString() —— 39 位十进制',
    );
    // 生成的 mid 要落回实例，否则同一会话里设备指纹会漂移，
    // 服务端会把它当成一台新设备（风控上的典型信号）。
    expect(api.mid, first);

    await api.songComments(32100650);
    expect(adapter.last.queryParameters['mid'], first);
  });

  test('signature 覆盖实际发送的全部参数（多一个少一个都会 20006）', () async {
    final adapter = _CapturingAdapter(_commentPage(page: 1));
    final api = KugouApi(dio: _dioWith(adapter));

    await api.songComments(32100650);

    final sent = Map<String, dynamic>.from(adapter.last.queryParameters);
    final signature = sent.remove('signature');

    expect(signature, _recomputeSignature(sent));
  });

  test('cmtlist 业务参数与实测契约一致', () async {
    final adapter = _CapturingAdapter(_commentPage(page: 2));
    final api = KugouApi(dio: _dioWith(adapter));

    await api.songComments(32100650, page: 2);

    final sent = adapter.last.queryParameters;
    expect(sent['mixsongid'], 32100650);
    expect(sent['p'], 2);
    expect(sent['pagesize'], 30);
    expect(sent['code'], 'fc4be23b4e972707f36b8a828a93ba8a');
    expect(sent['ver'], 6);
    expect(sent['need_show_image'], 1);
    expect(sent['show_classify'], 1);
    expect(sent['show_hotword_list'], 1);
    expect(sent['extdata'], '0');
  });

  test('pagesize 超过服务端上限时被夹到 50，下界夹到 1', () async {
    final adapter = _CapturingAdapter(_commentPage(page: 1));
    final api = KugouApi(dio: _dioWith(adapter));

    await api.songComments(32100650, pageSize: 100);
    expect(
      adapter.last.queryParameters['pagesize'],
      50,
      reason: '实测 pagesize=100 仍只回 50 条（服务端静默截断）；本地夹紧让分页可预期',
    );

    await api.songComments(32100650, pageSize: 0);
    expect(adapter.last.queryParameters['pagesize'], 1);
  });

  group('KugouPlatform', () {
    test('能力位：能读评论；写接口本轮未接，所以 supportsCommentPosting 保持 false', () async {
      final platform = KugouPlatform(api: _FakeCommentApi());

      expect(platform.supportsComments, isTrue);
      expect(
        platform.supportsCommentPosting,
        isFalse,
        reason:
            '写接口（commentsv3/add）需要登录态且被风控会连带影响登录态，本轮只接读；'
            '保持 false 时 UI 不渲染输入区，不会出现「能打字但发不出去」的假入口',
      );
      expect(await platform.postComment('HASH', '你好'), isFalse);
    });

    test('getComments 用 album_audio_id 当 mixsongid，total 来自响应 count', () async {
      final api = _FakeCommentApi();
      final platform = KugouPlatform(api: api);

      final page = await platform.getComments(
        'B3A52A7A958BF0AED0EBFBA2E9A818B7',
      );

      expect(
        api.lastMixSongId,
        32100650,
        reason: '评论按 mixsongid 索引，hash 传进去会 err_code=10002',
      );
      expect(api.lastPage, 1);
      expect(page.total, 711849, reason: 'total 直接取 count，不做本地估算');
      expect(page.latest, hasLength(3));
      expect(page.hot, isEmpty, reason: '酷狗没有独立热评池');

      final first = page.latest.first;
      expect(first.id, '1723639894');
      expect(first.content, '听《晴天》已听3000多遍了，想要这个');
      expect(first.authorName, '用户A');
      expect(first.likeCount, 39643);
      expect(first.likedByMe, isFalse);
      expect(
        first.createdAt,
        DateTime(2025, 12, 26, 19, 46, 4),
        reason: 'addtime 是北京时间字符串，要换成 DateTime',
      );
    });

    test('offset>0 的翻页请求不重发热门，offset 换算成页码', () async {
      final api = _FakeCommentApi();
      final platform = KugouPlatform(api: api);

      await platform.getComments('H', limit: 20);
      final second = await platform.getComments('H', offset: 20, limit: 20);

      expect(second.hot, isEmpty, reason: '否则 UI 每翻一页都会重复插入同一批热门');
      expect(api.lastPage, 2);
      expect(api.lastPageSize, 20);
    });

    test('hasMore：满页且未到 maxPage 为 true，短页为 false', () async {
      final shortPage = _FakeCommentApi(
        pages: {1: _kugouPage(list: _comments(2), maxPage: 5000)},
      );
      final short = await KugouPlatform(api: shortPage)
          .getComments('H', limit: 20);
      expect(short.hasMore, isFalse, reason: '本页不满 = 最后一页');

      final fullPage = _FakeCommentApi(
        pages: {1: _kugouPage(list: _comments(20), maxPage: 5000)},
      );
      final full = await KugouPlatform(api: fullPage)
          .getComments('H', limit: 20);
      expect(full.hasMore, isTrue);
    });

    test('err_code=10002 抛 ApiException，不返回空页装作没评论', () async {
      final api = _FakeCommentApi(
        pages: {
          1: {'status': 0, 'err_code': 10002, 'msg': '参数错误', 'list': const []},
        },
      );

      await expectLater(
        KugouPlatform(api: api).getComments('H'),
        throwsA(isA<ApiException>()),
      );
    });

    test('hash 反查不到 mixsongid 时抛 ApiException，不拿 hash 去试', () async {
      final api = _FakeCommentApi(
        songInfo: {'status': 0, 'error': 'not found'},
      );

      await expectLater(
        KugouPlatform(api: api).getComments('DEADBEEF'),
        throwsA(isA<ApiException>()),
      );
      expect(api.lastMixSongId, isNull, reason: '反查失败就不该发评论请求');
    });

    test('同一个 songId 只反查一次 getSongInfo', () async {
      final api = _FakeCommentApi();
      final platform = KugouPlatform(api: api);

      await platform.getComments('H');
      await platform.getComments('H', offset: 20);

      expect(api.songInfoCalls, 1);
    });
  });

  group('fixture', () {
    test('p1 / p2 的评论 id 零重叠，且总数来自服务端 count', () {
      final p1 = _loadFixture('kugou_p1.json');
      final p2 = _loadFixture('kugou_p2.json');

      final ids1 = _commentIds(p1);
      final ids2 = _commentIds(p2);

      expect(ids1, isNotEmpty);
      expect(ids2, isNotEmpty);
      expect(
        ids1.intersection(ids2),
        isEmpty,
        reason: '实测 p=1 与 p=2 不重叠；出现重叠说明页码或拼接逻辑错了',
      );
      expect(p1['count'], isA<int>());
      expect(p1['count'], p2['count']);
      expect(p1['current_page'], 1);
      expect(p2['current_page'], 2);
      // 展示串由服务端给出，客户端不要自行格式化
      expect(p1['str_count'], '71w');
    });
  });
}

const String _androidSalt = 'OIlwieks28dk2k092lksi2UIkp';

/// 复写 KugouApi._androidSignature：
/// md5(salt + 按 key 排序的 "k=v" 串接 + data + salt)。
String _recomputeSignature(Map<String, dynamic> params, {String data = ''}) {
  final keys = params.keys.toList()..sort();
  final body = keys.map((key) {
    final value = params[key];
    final rendered = value is Map || value is List ? jsonEncode(value) : value;
    return '$key=$rendered';
  }).join();
  return md5
      .convert(utf8.encode('$_androidSalt$body$data$_androidSalt'))
      .toString();
}

Map<String, dynamic> _loadFixture(String name) {
  final file = File('test/fixtures/comments/$name');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

Set<Object?> _commentIds(Map<String, dynamic> page) =>
    ((page['list'] as List?) ?? const [])
        .map((item) => (item as Map)['id'])
        .toSet();

/// 裁剪过的真实响应骨架：只保留 cmtlist 里会被解析的顶层字段。
String _commentPage({required int page}) => jsonEncode({
  'status': 1,
  'err_code': 0,
  'msg': 'success',
  'count': 711849,
  'str_count': '71w',
  'childrenid': '20505418',
  'current_page': page,
  'maxPage': 5000,
  'list': [
    {
      'id': 1723639894,
      'content': '听《晴天》已听3000多遍了，想要这个',
      'user_name': '用户A',
      'addtime': '2025-12-26 19:46:04',
      'like': {'count': 39643, 'likenum': 39643},
      'reply_num': 491,
      'location': '山东',
    },
  ],
});

Dio _dioWith(HttpClientAdapter adapter) => Dio()..httpClientAdapter = adapter;

class _CapturedRequest {
  _CapturedRequest(this.uri, this.method, this.queryParameters);

  final Uri uri;
  final String method;
  final Map<String, dynamic> queryParameters;
}

class _CapturingAdapter implements HttpClientAdapter {
  _CapturingAdapter(this.body);

  final String body;
  late _CapturedRequest last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = _CapturedRequest(
      options.uri,
      options.method,
      Map<String, dynamic>.from(options.queryParameters),
    );
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 只负责"服务端会回什么"的假 API：KugouApi 的签名/参数构造由真实代码路径覆盖，
/// 这里测的是平台层把响应映射成 CommentPage 的行为。
class _FakeCommentApi extends KugouApi {
  _FakeCommentApi({this.pages = const {}, Map<String, dynamic>? songInfo})
    : songInfo = songInfo ?? const {'album_audio_id': 32100650},
      super(dio: Dio());

  final Map<int, Map<String, dynamic>> pages;
  final Map<String, dynamic> songInfo;

  int songInfoCalls = 0;
  int? lastMixSongId;
  int? lastPage;
  int? lastPageSize;

  @override
  Future<Map<String, dynamic>> getSongInfo(String hash) async {
    songInfoCalls++;
    return Map<String, dynamic>.from(songInfo);
  }

  @override
  Future<Map<String, dynamic>> songComments(
    num mixSongId, {
    int page = 1,
    int pageSize = 30,
  }) async {
    lastMixSongId = mixSongId.toInt();
    lastPage = page;
    lastPageSize = pageSize;
    return pages[page] ?? _kugouPage();
  }
}

List<Map<String, dynamic>> _comments(int count) => List.generate(
  count,
  (index) => {
    'id': 900000000 + index,
    'content': '第 $index 条',
    'user_name': 'user$index',
    'addtime': '2025-12-26 19:46:04',
    'like': {'count': index},
    'reply_num': 0,
  },
);

/// 裁剪过的真实响应：顶层字段与线上一致，list 可注入。
Map<String, dynamic> _kugouPage({
  int page = 1,
  int count = 711849,
  int maxPage = 5000,
  List<Map<String, dynamic>>? list,
}) => {
  'status': 1,
  'err_code': 0,
  'msg': 'success',
  'count': count,
  'str_count': '71w',
  'childrenid': '20505418',
  'current_page': page,
  'maxPage': maxPage,
  'list':
      list ??
      [
        {
          'id': 1723639894,
          'content': '听《晴天》已听3000多遍了，想要这个',
          'user_name': '用户A',
          'user_pic': 'http://imge.kugou.com/a.jpg',
          'addtime': '2025-12-26 19:46:04',
          'like': {'count': 39643, 'haslike': false, 'likenum': 39643},
          'reply_num': 491,
          'location': '山东',
        },
        {
          'id': 1007907405,
          'content': '奶奶在一个晴天消失了。',
          'user_name': '用户B',
          'addtime': '2024-02-06 11:58:35',
          'like': {'count': 54045, 'likenum': 54045},
          'reply_num': 1664,
        },
        {
          'id': 1168471301,
          'content': '嘿！bro！今天你也很帅，别往下滑了，接着！',
          'user_name': '用户C',
          'addtime': '2026-04-09 21:45:43',
          'like': {'count': 7590, 'likenum': 7590},
          'reply_num': 271,
        },
      ],
};
