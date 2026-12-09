import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/platform_type.dart';

import 'support/content_page_fakes.dart';

/// 断网时"取不到流"不等于"这首歌坏了"——不许自动跳曲。
///
/// 现场：地铁/电梯里断网，失败链会把队列连跳最多 3 首，用户看到的是"它自己跳歌"，
/// 而真正的原因（没有网络）从头到尾没说过一句。修复是在
/// `_canSkipAfterPlaybackFailure()` 最前面加"离线不跳"的短路。
///
/// 这两条是 A/B 成对的：同一个失败场景，只翻转 `isOnline`，结论必须不同——
/// 否则"没跳"也可能只是失败链根本没跑起来（那样测试就是假绿）。
class _UrlFailingPlatform extends FakeContentPlatform {
  _UrlFailingPlatform() : super(type: PlatformType.qq);

  @override
  Future<String> getSongUrl(
    String songId, {
    AudioLevel quality = AudioLevel.low,
  }) async =>
      throw NetworkException();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PlayerNotifier notifier({required bool online}) => PlayerNotifier(
    audioController: IdleAudioController(),
    platformResolver: (_) => _UrlFailingPlatform(),
    notificationController: const NoopPlaybackNotificationController(),
    keepAliveController: const NoopPlaybackKeepAliveController(),
    isOnline: () => online,
  );

  final tracks = [
    song('s0', PlatformType.qq, name: '第一首'),
    song('s1', PlatformType.qq, name: '第二首'),
    song('s2', PlatformType.qq, name: '第三首'),
  ];

  test('离线：播放失败后停在原曲，不跳下一首', () async {
    final player = notifier(online: false);
    await player.playPlaylist(tracks, startIndex: 0);

    expect(player.state.currentIndex, 0, reason: '离线时跳曲只会让用户以为播放器发疯');
    expect(player.state.error, isNotNull, reason: '必须给出可见的错误，否则就是静默失败');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('在线（对照组）：同一场景会跳到下一首，证明失败链确实跑起来了', () async {
    final player = notifier(online: true);
    await player.playPlaylist(tracks, startIndex: 0);

    expect(
      player.state.currentIndex,
      greaterThan(0),
      reason: '在线时失败链应正常跳曲；若这里也是 0，说明测试根本没触发失败链',
    );
  }, timeout: const Timeout(Duration(seconds: 60)));
}
