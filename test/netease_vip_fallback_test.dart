import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/platform/netease/netease_api.dart';
import 'package:mconnect/platform/netease/netease_platform.dart';

/// 「我有会员却提示需要开通会员」的修复回归（2026-11-18）。
///
/// 现场：网易云会员用户播放会员曲目，全部提示「需要开通网易云音乐会员」。
/// 实测结论：**登录态失效**时，服务端对 `fee>=1` 的曲目回落成试听片段
/// （`freeTrialInfo` 非空）；而**完全不带登录态**时同一首歌反而能拿到
/// 128k–320k 的可用地址。所以平台层在拿到试听片段时，会退一步用匿名设备基线
/// 再要一次。这条测试钉住的就是那个退路：登录态只给试听 → 匿名给真地址 → 播。
class _TrialThenAnonApi extends NeteaseApi {
  _TrialThenAnonApi({required this.anonUrl});

  final String? anonUrl;
  final List<bool> anonymousCalls = <bool>[];

  /// 让平台层认为"已登录"：`isLoggedIn` 只看 `_currentUser`，而它由
  /// `_fetchUserInfo()` 从 `getUserInfo()` 的 profile 里填。
  @override
  Future<Map<String, dynamic>> getUserInfo() async => {
    'profile': {'userId': 1, 'nickname': 'vip-user', 'avatarUrl': null},
  };

  @override
  Future<Map<String, dynamic>> getSongUrl(
    String songId, {
    String level = 'exhigh',
    bool anonymous = false,
  }) async {
    anonymousCalls.add(anonymous);
    if (anonymous) {
      return {
        'data': [
          {
            'code': 200,
            'url': anonUrl,
            'level': 'standard',
            'br': 128000,
            'fee': 8,
          },
        ],
      };
    }
    // 登录态失效：只有试听片段，且 url 指向的也是那段试听。
    return {
      'data': [
        {
          'code': 200,
          'url': 'https://m701.example/trial.mp3',
          'level': 'standard',
          'br': 128000,
          'fee': 8,
          'freeTrialInfo': {'start': 0, 'end': 30000},
        },
      ],
    };
  }
}

void main() {
  test('登录态只给试听片段时，退回匿名取流并成功播放', () async {
    final api = _TrialThenAnonApi(anonUrl: 'https://m701.example/full.mp3');
    final platform = NeteasePlatform(api: api);
    await platform.getUserInfo(); // 置为已登录

    final url = await platform.getSongUrl('42', quality: AudioLevel.low);

    expect(url, 'https://m701.example/full.mp3');
    expect(
      api.anonymousCalls,
      [false, true],
      reason: '必须先试登录态，失败后才用匿名；顺序错了就等于永远匿名',
    );
  });

  test('匿名也拿不到可用地址时，仍然报"需要会员"（不静默吞掉）', () async {
    final api = _TrialThenAnonApi(anonUrl: null);
    final platform = NeteasePlatform(api: api);
    await platform.getUserInfo(); // 置为已登录

    await expectLater(
      platform.getSongUrl('42', quality: AudioLevel.low),
      throwsA(isA<NoVipMembershipException>()),
    );
    expect(api.anonymousCalls, [false, true]);
  });

  test('未登录时不做多余的那一次匿名请求', () async {
    final api = _TrialThenAnonApi(anonUrl: 'https://m701.example/full.mp3');
    final platform = NeteasePlatform(api: api);

    await expectLater(
      platform.getSongUrl('42', quality: AudioLevel.low),
      throwsA(isA<NoVipMembershipException>()),
    );
    expect(
      api.anonymousCalls,
      [false],
      reason: '本来就没登录，"换匿名"没有意义，只会让慢网下多一次往返',
    );
  });
}
