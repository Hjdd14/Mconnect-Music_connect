import 'package:flutter/foundation.dart';

import '../../../../models/platform_type.dart';
import '../../../../platform/base/music_platform.dart';

/// 把一个 "我们库里的 songId" 换成一个 "评论接口真正认的 target id"。
///
/// 为什么需要这一层：三个平台并不都用同一个 id 说话 —— 网易云直接用歌曲 id、
/// QQ 的评论接口要 `songid`（而不是搜索/播放用的 `songmid`）、酷狗要 `hash`。
/// 换算必须发一次网络请求，所以：
///
/// * **LRU 512**：一次会话里反复打开同一首歌的评论区、或在播放页来回切歌，
///   不应该每次都多打一个换算请求；上限 512 是"一首歌一条"的量级，内存可忽略；
/// * **同 key 单飞**：首屏 load 和用户下拉刷新可能同时落到同一个 songId，
///   只允许一个换算请求在飞，后到的等同一个 Future —— 否则慢网下会看到
///   两条一模一样的换算请求，且其中一条的结果会被另一条覆盖。
///
/// 失败**不**缓存、也不在这里吞掉：调用方（provider）需要知道"换算不出来"，
/// 这样才能显示错误态，而不是拿一个错的 id 去请求评论。
class CommentTargetCache {
  CommentTargetCache({this.maxEntries = 512});

  /// 缓存条数上限（LRU）。
  final int maxEntries;

  /// `platform:songId` -> targetId。`Map` 的插入顺序就是 LRU 顺序：
  /// 命中时先 remove 再 put，把这一条挪到队尾；淘汰从队首开始。
  final Map<String, String> _entries = <String, String>{};

  /// 正在飞的换算（同 key 单飞）。
  final Map<String, Future<String?>> _inFlight = <String, Future<String?>>{};

  static String _key(PlatformType platform, String songId) =>
      '${platform.name}:$songId';

  @visibleForTesting
  int get length => _entries.length;

  @visibleForTesting
  bool contains(PlatformType platform, String songId) =>
      _entries.containsKey(_key(platform, songId));

  /// 当前缓存的 target（测试断言用；命中时同样会刷新 LRU 顺序）。
  @visibleForTesting
  String? value(PlatformType platform, String songId) {
    final key = _key(platform, songId);
    final cached = _entries.remove(key);
    if (cached != null) _entries[key] = cached;
    return cached;
  }

  /// The id [platform] uses for [songId] in its comment endpoints.
  ///
  /// `null` means the platform could not resolve it — the caller must render an
  /// error instead of requesting comments with the wrong id.
  Future<String?> resolve(MusicPlatform platform, String songId) {
    final key = _key(platform.platformType, songId);
    final cached = _entries[key];
    if (cached != null) {
      // LRU 命中：挪到队尾。
      _entries.remove(key);
      _entries[key] = cached;
      return Future<String?>.value(cached);
    }
    final pending = _inFlight[key];
    if (pending != null) return pending;
    // 在飞表用 whenComplete 清理：闭包体不是 async，所以 `remove` 的返回值
    // （被移除的那个 Future）不会被 unawaited_futures 抓；用 finally 写则每次
    // 都要 ignore 一遍。
    final future = _resolveRemote(platform, songId).whenComplete(() {
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  Future<String?> _resolveRemote(MusicPlatform platform, String songId) async {
    final target = await platform.resolveCommentTarget(songId);
    if (target != null && target.isNotEmpty) {
      put(platform.platformType, songId, target);
    }
    return target;
  }

  void put(PlatformType platform, String songId, String targetId) {
    if (targetId.isEmpty) return;
    final key = _key(platform, songId);
    _entries.remove(key);
    _entries[key] = targetId;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() {
    _entries.clear();
    _inFlight.clear();
  }
}
