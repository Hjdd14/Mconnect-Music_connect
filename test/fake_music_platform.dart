import 'dart:async';

import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/music_comment.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/playlist.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/models/user.dart';
import 'package:mconnect/platform/base/music_platform.dart';

/// 一次评论请求的参数快照（断言"发了几次、offset 对不对"用）。
class CommentRequest {
  const CommentRequest(this.songId, this.offset, this.limit);

  final String songId;
  final int offset;
  final int limit;

  @override
  String toString() => 'CommentRequest($songId, offset: $offset)';
}

/// 测试用平台实现。
///
/// 只覆盖评论相关的能力，其余一律留给 [MusicPlatform] 的默认实现（基类默认
/// "不支持"），因为本仓库的约定就是"默认不支持"而不是"默认返回空" —— 一个
/// 手写的假平台如果连搜索都假装成功，测试就会在别人真正关心的路径上给出假绿。
///
/// 抽象成员无法省略，所以下面那些 `throw UnimplementedError()` 是**测试专用**
/// 的：任何走到它们的调用都说明被测代码碰了不该碰的东西。
class FakeMusicPlatform extends MusicPlatform {
  FakeMusicPlatform({
    this.type = PlatformType.netease,
    this.platformNameOverride = 'FakePlatform',
    this.commentSupport = true,
    this.postingSupport = true,
    this.loggedIn = true,
  });

  final PlatformType type;
  final String platformNameOverride;
  final bool commentSupport;
  final bool postingSupport;
  final bool loggedIn;

  /// 每一次 getComments 的参数。
  final List<CommentRequest> requests = <CommentRequest>[];

  /// 每一次 postComment 的 (songId, content)。
  final List<({String songId, String content})> posts =
      <({String songId, String content})>[];

  /// 按请求返回分页数据；null ⇒ [CommentPage.empty]。
  CommentPage Function(CommentRequest request)? pageBuilder;

  /// 非空 ⇒ getComments 抛它。
  Object? readError;

  /// 非空 ⇒ postComment 抛它。
  Object? postError;

  /// postComment 的返回值（postError 为 null 时生效）。
  bool postResult = true;

  /// 非空 ⇒ resolveCommentTarget 返回它（模拟 QQ/酷狗的 id 换算）。
  String? resolvedTarget;

  /// true ⇒ resolveCommentTarget 返回 null（模拟换算不出来）。
  bool targetUnresolvable = false;

  /// 非空 ⇒ getUserPlaylists 返回它（null 仍然抛 UnimplementedError：默认
  /// "这个假平台不提供歌单"，避免测试意外依赖一个假实现）。
  List<Playlist>? userPlaylists;

  int resolveCalls = 0;

  /// 非空 ⇒ getComments 挂在这个 Completer 上（测并发单飞/加载态）。
  Completer<CommentPage>? gate;

  /// 非空 ⇒ postComment 挂在这个 Completer 上（测"提交中禁用按钮"）。
  Completer<bool>? postGate;

  @override
  PlatformType get platformType => type;

  @override
  String get platformName => platformNameOverride;

  @override
  bool get supportsComments => commentSupport;

  @override
  bool get supportsCommentPosting => postingSupport;

  @override
  bool get isLoggedIn => loggedIn;

  @override
  Future<CommentPage> getComments(
    String songId, {
    int offset = 0,
    int limit = 20,
  }) async {
    final request = CommentRequest(songId, offset, limit);
    requests.add(request);
    final pending = gate;
    if (pending != null) return pending.future;
    final error = readError;
    if (error != null) throw error;
    final builder = pageBuilder;
    if (builder == null) return CommentPage.empty;
    return builder(request);
  }

  @override
  Future<bool> postComment(String songId, String content) async {
    posts.add((songId: songId, content: content));
    final pending = postGate;
    if (pending != null) return pending.future;
    final error = postError;
    if (error != null) throw error;
    return postResult;
  }

  @override
  Future<String?> resolveCommentTarget(String songId) async {
    resolveCalls++;
    if (targetUnresolvable) return null;
    return resolvedTarget ?? songId;
  }

  // ---------------------------------------------------------------------------
  // 下面全是"测试里不该被调用"的抽象成员。
  // ---------------------------------------------------------------------------

  @override
  Future<QrLoginResult> getQrCode() => throw UnimplementedError();

  @override
  Stream<QrLoginStatus> pollQrStatus(String key) => throw UnimplementedError();

  @override
  Future<LoginResult> loginByPhone(String phone, String code) =>
      throw UnimplementedError();

  @override
  Future<User?> getUserInfo() async => null;

  @override
  Future<void> logout() async {}

  @override
  Future<List<Song>> search(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) => throw UnimplementedError();

  @override
  Future<String> getSongUrl(
    String songId, {
    AudioLevel quality = AudioLevel.low,
  }) => throw UnimplementedError();

  @override
  Future<List<AudioQuality>> getAvailableQualities(String songId) =>
      throw UnimplementedError();

  @override
  Future<String?> getLyrics(String songId) async => null;

  @override
  Future<List<Playlist>> getUserPlaylists() async {
    final playlists = userPlaylists;
    if (playlists == null) throw UnimplementedError();
    return playlists;
  }

  @override
  Future<List<Song>> getPlaylistDetail(String playlistId) =>
      throw UnimplementedError();

  @override
  Future<List<Song>> getLikedSongs() => throw UnimplementedError();

  @override
  Future<bool> likeSong(String songId, {bool like = true}) =>
      throw UnimplementedError();

  @override
  Future<List<Song>> getDailyRecommendations() => throw UnimplementedError();

  @override
  Future<List<Song>> getRankingList() => throw UnimplementedError();

  @override
  Future<VipLevel> getVipStatus() async => VipLevel.free;

  @override
  Future<Playlist?> parseShareLink(String url) async => null;
}
