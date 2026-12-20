import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

import 'support/content_page_fakes.dart';

/// 「继续播放相似歌曲」的队列追加语义。
///
/// 这个功能的产品判断是：**宁可用"主艺术家搜索"这种笨办法，也不要一个有时空手
/// 的智能推荐**（三家的相似歌曲端点匿名基本拿不到数据）。所以测试要钉住三件事：
/// 追加到末尾、按 dedupeKey 去重、加不进去时返回 0 而不是抛。
class _SearchPlatform extends FakeContentPlatform {
  _SearchPlatform(this._results) : super(type: PlatformType.netease);

  final List<Song> _results;
  String? lastKeyword;

  @override
  Future<List<Song>> search(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    lastKeyword = keyword;
    return _results;
  }
}

Song _s(String id, String name, {String artist = '周杰伦'}) => Song(
  id: id,
  platform: PlatformType.netease,
  name: name,
  artists: [Artist(id: 'ar', name: artist)],
  duration: const Duration(seconds: 269),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PlayerNotifier playerFor(_SearchPlatform platform, {Song? current}) {
    final player = PlayerNotifier(
      audioController: IdleAudioController(),
      platformResolver: (_) => platform,
      notificationController: const NoopPlaybackNotificationController(),
      keepAliveController: const NoopPlaybackKeepAliveController(),
      stuckWatchdogInterval: Duration.zero,
    );
    if (current != null) {
      player.state = player.state.copyWith(
        currentSong: current,
        playlist: [current],
        currentIndex: 0,
      );
    }
    return player;
  }

  test('按主艺术家搜索并把结果追加到队列末尾', () async {
    final seed = _s('seed', '晴天');
    final platform = _SearchPlatform([_s('a', '稻香'), _s('b', '七里香')]);
    final player = playerFor(platform, current: seed);

    final added = await player.extendQueueWithSimilar();

    expect(added, 2);
    expect(platform.lastKeyword, '周杰伦', reason: '种子歌的主艺术家，不是歌名');
    expect(player.state.playlist.map((s) => s.id).toList(), ['seed', 'a', 'b']);
    expect(player.state.currentIndex, 0, reason: '追加不能改变当前播放位置');
  });

  test('已在队列里的歌不会重复加入（dedupeKey 与 id 双重去重）', () async {
    final seed = _s('seed', '晴天');
    final platform = _SearchPlatform([
      _s('seed', '晴天'),
      _s('a', '稻香'),
      _s('a', '稻香'),
    ]);
    final player = playerFor(platform, current: seed);

    final added = await player.extendQueueWithSimilar();

    expect(added, 1);
    expect(player.state.playlist.length, 2);
  });

  test('want 上限生效，不会一次灌满整个搜索结果', () async {
    final seed = _s('seed', '晴天');
    final platform = _SearchPlatform(
      List.generate(20, (i) => _s('t$i', '歌$i')),
    );
    final player = playerFor(platform, current: seed);

    final added = await player.extendQueueWithSimilar(want: 3);

    expect(added, 3);
    expect(player.state.playlist.length, 4);
  });

  test('没有当前歌 / 艺人为空时直接返回 0，且不发搜索', () async {
    final platform = _SearchPlatform([_s('a', '稻香')]);
    final player = playerFor(platform);
    expect(await player.extendQueueWithSimilar(), 0);
    expect(platform.lastKeyword, isNull, reason: '没有种子就不该发搜索请求');

    final noArtist = Song(
      id: 'x',
      platform: PlatformType.netease,
      name: '无艺人',
      artists: const [],
      duration: Duration.zero,
    );
    final player2 = playerFor(platform, current: noArtist);
    expect(await player2.extendQueueWithSimilar(), 0);
    expect(platform.lastKeyword, isNull, reason: '没有种子就不该发搜索请求');
  });
}
