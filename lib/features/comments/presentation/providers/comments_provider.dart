import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../models/music_comment.dart';
import '../../../../models/platform_type.dart';
import '../../../../platform/base/music_platform.dart';
import '../../../../platform/base/platform_registry.dart';
import '../../data/comment_target_cache.dart';

/// 一首歌的评论身份：平台 + 平台内的歌曲 id。
typedef CommentKey = ({PlatformType platform, String songId});

/// 时钟 seam。
///
/// 60 s 首屏节流、300 ms 翻页节流、发送节流都靠它；测试 override 成可控时钟，
/// 才能在不用 `await Future.delayed` 的前提下断言"第二次调用没有发请求"。
final commentClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// 进程内共享的 target id 缓存（LRU 512 + 同 key 单飞）。
final commentTargetCacheProvider = Provider<CommentTargetCache>((ref) {
  final cache = CommentTargetCache();
  ref.onDispose(cache.clear);
  return cache;
});

/// 平台没能给出评论接口要求的 id（见 [MusicPlatform.resolveCommentTarget]）。
class CommentTargetUnresolvedException implements Exception {
  const CommentTargetUnresolvedException();

  @override
  String toString() => 'CommentTargetUnresolvedException';
}

/// 客户端侧的发送节流。
///
/// 平台也会用错误码（网易云 -460、酷狗限流）拦，但一次误触连点能少打三个请求
/// 就少打三个；UI 需要区分它和"发送失败"的文案，所以是个独立类型。
class CommentPostThrottledException implements Exception {
  const CommentPostThrottledException(this.retryAfter);

  final Duration retryAfter;

  @override
  String toString() => 'CommentPostThrottledException($retryAfter)';
}

@immutable
class CommentsState {
  /// 平台自己的"热门"排序，只有首屏有。
  final List<MusicComment> hot;

  /// 最新评论，按平台顺序（通常新→旧），翻页往尾部追加。
  final List<MusicComment> latest;

  final int total;
  final bool hasMore;

  /// 首屏是否已经成功拉过一次。
  ///
  /// 与 [isEmpty] 分开：一个真的没有评论的歌，首屏成功后 [latest] 也是空的，
  /// 但 UI 该显示"还没有评论"而不是转圈或错误态。
  final bool loaded;

  final bool loading;
  final bool loadingMore;

  /// 读取失败的原因。**失败不清已加载的数据** —— 网络抖一下不该把用户已经
  /// 看到的评论整块清掉。
  final Object? error;

  final bool posting;

  /// 发送失败的原因（可能是 [CommentPostThrottledException] 或平台抛的
  /// [ApiException]，后者由 UI 用 apiErrorText 渲染成当前语言）。
  final Object? postError;

  const CommentsState({
    this.hot = const [],
    this.latest = const [],
    this.total = 0,
    this.hasMore = false,
    this.loaded = false,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.posting = false,
    this.postError,
  });

  bool get isEmpty => hot.isEmpty && latest.isEmpty;
  bool get hasError => error != null;

  /// 首屏读失败且一条都没有 ⇒ 整块错误态；已经有数据时只提示、不清列表。
  bool get showBlockingError => hasError && isEmpty;

  CommentsState copyWith({
    List<MusicComment>? hot,
    List<MusicComment>? latest,
    int? total,
    bool? hasMore,
    bool? loaded,
    bool? loading,
    bool? loadingMore,
    Object? error,
    bool clearError = false,
    bool? posting,
    Object? postError,
    bool clearPostError = false,
  }) {
    return CommentsState(
      hot: hot ?? this.hot,
      latest: latest ?? this.latest,
      total: total ?? this.total,
      hasMore: hasMore ?? this.hasMore,
      loaded: loaded ?? this.loaded,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      error: clearError ? null : (error ?? this.error),
      posting: posting ?? this.posting,
      postError: clearPostError ? null : (postError ?? this.postError),
    );
  }
}

final commentsProvider =
    StateNotifierProvider.family<CommentsNotifier, CommentsState, CommentKey>((
      ref,
      key,
    ) {
      return CommentsNotifier(
        key: key,
        now: ref.watch(commentClockProvider),
        cache: ref.read(commentTargetCacheProvider),
      );
    });

class CommentsNotifier extends StateNotifier<CommentsState> {
  CommentsNotifier({
    required this.key,
    required this.now,
    required this.cache,
    this.platform,
  }) : super(const CommentsState());

  /// 同一首歌两次"拉首屏"的最小间隔。
  ///
  /// 关掉评论区再打开、或播放页重建都会重新触发 load；60 s 内重复打同一个接口
  /// 既浪费流量也更容易被平台限流。
  static const Duration firstPageThrottle = Duration(seconds: 60);

  /// 翻页最小间隔（滚到底时 ScrollNotification 会连续触发）。
  static const Duration loadMoreThrottle = Duration(milliseconds: 300);

  /// 两次发送之间的最小间隔（客户端兜底，平台侧还有自己的限流）。
  static const Duration postThrottle = Duration(seconds: 5);

  static const int pageSize = 20;

  final CommentKey key;
  final DateTime Function() now;
  final CommentTargetCache cache;

  /// 测试注入；生产走 [PlatformRegistry]。
  final MusicPlatform? platform;

  DateTime? _lastLoadedAt;
  DateTime? _lastMoreAt;
  DateTime? _lastPostAt;
  bool _loadInFlight = false;
  String? _resolvedTarget;

  MusicPlatform get _impl => platform ?? PlatformRegistry.get(key.platform);

  Future<String?> _targetFor(MusicPlatform impl) async {
    final cached = _resolvedTarget;
    if (cached != null) return cached;
    final target = await cache.resolve(impl, key.songId);
    if (target != null && target.isNotEmpty) _resolvedTarget = target;
    return target;
  }

  /// 拉首屏（热门 + 最新）。
  ///
  /// [force] 用于"重试"按钮和下拉刷新：跳过 60 s 节流，但**仍然单飞** ——
  /// 连点重试不该生成三个并发请求。
  Future<void> load({bool force = false}) async {
    if (_loadInFlight) return;
    final at = now();
    if (!force &&
        state.loaded &&
        _lastLoadedAt != null &&
        at.difference(_lastLoadedAt!) < firstPageThrottle) {
      return;
    }
    _loadInFlight = true;
    if (!mounted) {
      _loadInFlight = false;
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final impl = _impl;
      if (!impl.supportsComments) {
        throw UnsupportedActionException(impl.platformName);
      }
      final target = await _targetFor(impl);
      if (target == null) throw const CommentTargetUnresolvedException();
      final page = await impl.getComments(
        target,
        offset: 0,
        limit: pageSize,
      );
      if (!mounted) return;
      state = state.copyWith(
        hot: page.hot,
        latest: page.latest,
        total: page.effectiveTotal,
        hasMore: page.hasMore,
        loaded: true,
        loading: false,
        clearError: true,
      );
      _lastLoadedAt = at;
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: error);
    } finally {
      _loadInFlight = false;
    }
  }

  /// 下拉/按钮刷新：跳过首屏节流。
  Future<void> refresh() => load(force: true);

  /// 翻下一页，往 [CommentsState.latest] 尾部追加。
  ///
  /// 三道闸门：平台说没有更多了、请求已在飞、或距上次翻页不足
  /// [loadMoreThrottle] —— 最后一页的 footer 会被反复 build，没有节流就会刷请求。
  Future<void> loadMore() async {
    if (state.loading || state.loadingMore || !state.hasMore) return;
    final at = now();
    final last = _lastMoreAt;
    if (last != null && at.difference(last) < loadMoreThrottle) return;
    _lastMoreAt = at;
    state = state.copyWith(loadingMore: true, clearError: true);
    try {
      final impl = _impl;
      final target = await _targetFor(impl);
      if (target == null) throw const CommentTargetUnresolvedException();
      final page = await impl.getComments(
        target,
        offset: state.latest.length,
        limit: pageSize,
      );
      if (!mounted) return;
      // 跨页按 id 去重：平台在翻页边界上重复吐同一条评论是常态（新增评论会把
      // 后面的整页往后推一格），不去重就会看到两条一模一样的。
      final seen = <String>{for (final c in state.latest) c.id};
      final merged = <MusicComment>[...state.latest];
      for (final comment in page.latest) {
        if (seen.add(comment.id)) merged.add(comment);
      }
      state = state.copyWith(
        latest: merged,
        total: page.total > 0
            ? page.total
            : (page.hasMore ? state.total : merged.length),
        hasMore: page.hasMore,
        loadingMore: false,
        clearError: true,
      );
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(loadingMore: false, error: error);
    }
  }

  /// 发一条评论。
  ///
  /// 成功时把新评论前插到 [CommentsState.latest]（用户点完立刻看到，不等下一次
  /// 拉取）。[authorName] / [authorAvatar] 由 UI 从当前登录用户带进来 —— 平台
  /// 的发评论接口只回一个布尔，拿不到作者信息。
  Future<bool> post(
    String content, {
    String authorName = '',
    String? authorAvatar,
  }) async {
    final text = content.trim();
    if (text.isEmpty || state.posting) return false;
    final at = now();
    final lastPost = _lastPostAt;
    if (lastPost != null && at.difference(lastPost) < postThrottle) {
      if (mounted) {
        state = state.copyWith(
          postError: CommentPostThrottledException(postThrottle),
        );
      }
      return false;
    }
    if (!mounted) return false;
    state = state.copyWith(posting: true, clearPostError: true);
    try {
      final impl = _impl;
      if (!impl.supportsCommentPosting) {
        throw UnsupportedActionException(impl.platformName);
      }
      final target = await _targetFor(impl) ?? key.songId;
      final accepted = await impl.postComment(target, text);
      if (!mounted) return accepted;
      if (!accepted) {
        state = state.copyWith(posting: false);
        return false;
      }
      final posted = MusicComment(
        id: 'local-${at.microsecondsSinceEpoch}',
        content: text,
        createdAt: at,
        authorName: authorName,
        authorAvatar: authorAvatar,
      );
      state = state.copyWith(
        posting: false,
        loaded: true,
        latest: <MusicComment>[posted, ...state.latest],
        total: state.total + 1,
        clearPostError: true,
      );
      _lastPostAt = at;
      return true;
    } on Object catch (error) {
      if (mounted) {
        state = state.copyWith(posting: false, postError: error);
      }
      return false;
    }
  }
}