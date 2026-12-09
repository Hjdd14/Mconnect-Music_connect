import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/platform_http.dart';
import '../../../../core/theme/platform_accent.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/async_state_view.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/platform_type.dart';
import '../../../../models/song.dart';
import '../../../../platform/base/music_platform.dart';
import '../../../../platform/base/platform_registry.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../../../search/presentation/providers/aggregated_search_provider.dart';
import '../../domain/listening_scene.dart';

/// 场景歌单最多展示多少首。
const int sceneSongLimit = 50;

/// 每个关键词、每个平台取多少条搜索结果。
///
/// 3 个关键词 × 3 个平台 × 20 条 ≈ 180 条候选，`Song.dedupeKey` 去重后足够填满
/// [sceneSongLimit]；再多只是把三个平台的搜索接口多打一遍。
const int sceneSearchPageSize = 20;

/// 单次 search 的超时。平台卡住时整页不能一直转圈。
const Duration sceneSearchTimeout = Duration(seconds: 12);

/// 取歌函数签名。页面通过构造参数注入，测试用假实现，生产用 [loadSceneSongs]。
typedef SceneSongsLoader = Future<SceneSongsResult> Function(
  ListeningScene scene,
);

/// 面向用户的英文占位文案。
///
/// 仓库硬性要求：**不许新增硬编码中文**（`test/i18n_budget_test.dart` 只剩 1 处
/// 余量、文件数余量 0），所以这里先放英文占位，由 Lead 统一加 ARB 并生成。
/// 每个常量上方注释里的 `discoveryScene*` 就是它对应的 ARB 键名，中文文案随交付
/// 说明一起给出；接线时把这些常量替换成 `context.l10n.<key>`，本类即可删除。
abstract final class SceneSongsCopy {
  /// ARB: discoverySceneSignedOutTitle / 「先登录一个音乐平台」
  static const String signedOutTitle = 'Sign in to a music platform first';

  /// ARB: discoverySceneSignedOutMessage / 「场景歌单是在已登录平台上用关键词
  /// 搜索拼出来的，登录后才会出现内容。」
  static const String signedOutMessage =
      'Scene playlists are assembled from searches on the platforms you are signed in to.';

  /// ARB: discoverySceneEmptyTitle / 「这个场景暂时没有歌曲」
  static const String emptyTitle = 'Nothing found for this scene';

  /// ARB: discoverySceneEmptyMessage / 「关键词没有搜到结果，换个场景试试。」
  static const String emptyMessage =
      'These keywords returned no songs. Try another scene.';

  /// ARB: discoverySceneLoadFailedTitle / 「场景歌单加载失败」
  static const String loadFailedTitle = 'Could not build this scene playlist';

  /// ARB: discoverySceneLoadFailedMessage / 「已登录的平台都没能返回结果，
  /// 检查网络后重试。」
  static const String loadFailedMessage =
      'Every signed-in platform failed to answer. Check your network and try again.';

  /// ARB: discoveryScenePlayAll / 「播放全部」
  static const String playAll = 'Play all';

  /// ARB: discoverySceneRefresh / 「刷新」
  static const String refresh = 'Refresh';

  /// ARB: discoverySceneSongCount / 「{count} 首」
  static String songCount(int count) => '$count songs';

  /// 只进 `errorsByPlatform` 做诊断，不上屏；不进 ARB。
  static const String searchTimeout = 'search timed out';
}

/// 一次场景加载的结果。
class SceneSongsResult {
  const SceneSongsResult({
    this.songs = const <Song>[],
    this.loggedInPlatforms = const <PlatformType>[],
    this.errorsByPlatform = const <PlatformType, String>{},
  });

  final List<Song> songs;

  /// 本次真正参与搜索的平台（= 已登录）。空列表就是「一个平台都没登录」。
  final List<PlatformType> loggedInPlatforms;

  final Map<PlatformType, String> errorsByPlatform;

  bool get hasSongs => songs.isNotEmpty;

  bool get anyPlatformLoggedIn => loggedInPlatforms.isNotEmpty;

  /// 已登录平台**全部**失败 —— 它和「搜到了但没歌」必须分开：前者该给重试，
  /// 后者给空态。合成一个分支的话，一次真的连不上会被说成「这个场景没歌」。
  bool get everyLoggedInPlatformFailed {
    if (!anyPlatformLoggedIn || hasSongs) return false;
    return loggedInPlatforms.every(errorsByPlatform.containsKey);
  }
}

/// 用**已登录**的平台依次搜索场景关键词，再按 `Song.dedupeKey` 去重，取前
/// [sceneSongLimit] 首。
///
/// 为什么不需要后端接口：场景只是「一组关键词」，平台的 `search` 已经能回答它；
/// 组合出来的结果和人工挑的歌单在体验上是同一件事，但不需要任何服务端配合。
///
/// [platforms] / [platformResolver] 是给单测、以及将来「只搜某个平台」留的注入点。
Future<SceneSongsResult> loadSceneSongs(
  ListeningScene scene, {
  List<PlatformType>? platforms,
  MusicPlatform Function(PlatformType)? platformResolver,
}) async {
  final order = platforms ?? PlatformType.musicServices;
  final resolve = platformResolver ?? PlatformRegistry.get;

  final collected = <Song>[];
  final loggedIn = <PlatformType>[];
  final errors = <PlatformType, String>{};

  for (final type in order) {
    final MusicPlatform impl;
    try {
      impl = resolve(type);
    } catch (_) {
      // 没注册的适配器不算失败：它压根不参与这个场景，报错只会误导用户。
      continue;
    }
    if (!impl.isLoggedIn) continue;
    loggedIn.add(type);

    var succeeded = 0;
    String? lastError;
    for (final keyword in scene.keywords) {
      try {
        final songs = await impl
            .search(keyword, page: 1, limit: sceneSearchPageSize)
            .timeout(sceneSearchTimeout);
        succeeded++;
        collected.addAll(songs);
      } on TimeoutException {
        lastError = SceneSongsCopy.searchTimeout;
      } catch (e) {
        lastError = apiExceptionOf(e).message;
      }
    }
    // 只有「每个关键词都失败」才算这个平台有问题：三个词里搜到一个，就不该让
    // 页面去说「搜索失败」。
    if (succeeded == 0 && lastError != null) errors[type] = lastError;
  }

  // 复用聚合搜索的去重：`Song.dedupeKey` 的归一化（剥掉 (Live) / (feat. X)、
  // 只用主艺人、时长按 4 秒分桶）只有那一份实现，这里再写一遍必然漂移 ——
  // 而「同一首歌在三个平台算几首」是用户一眼能看出来的错。
  final songs = mergeSearchSongs(collected)
      .map((merged) => merged.primary)
      .take(sceneSongLimit)
      .toList();

  return SceneSongsResult(
    songs: songs,
    loggedInPlatforms: loggedIn,
    errorsByPlatform: errors,
  );
}

/// 场景歌单页：点 chip 之后看到的那一屏。
///
/// 路由接线由 Lead 负责（本文件不碰 `app_router.dart`），见交付说明。
class SceneSongsPage extends ConsumerStatefulWidget {
  const SceneSongsPage({super.key, required this.scene, this.loader});

  final ListeningScene scene;

  /// 取歌实现。生产走 [loadSceneSongs]；widget 测试传假实现，绝不联网。
  final SceneSongsLoader? loader;

  @override
  ConsumerState<SceneSongsPage> createState() => _SceneSongsPageState();
}

class _SceneSongsPageState extends ConsumerState<SceneSongsPage> {
  late Future<SceneSongsResult> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<SceneSongsResult> _load() {
    final loader = widget.loader;
    if (loader != null) return loader(widget.scene);
    return loadSceneSongs(widget.scene);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(listeningSceneLabel(context, widget.scene)),
        actions: [
          IconButton(
            tooltip: l.discoverySceneRefresh,
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<SceneSongsResult>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AsyncStateView.loading();
          }
          final result = snapshot.data;
          if (snapshot.hasError || result == null) {
            return AsyncStateView.error(
              title: l.discoverySceneLoadFailedTitle,
              message: l.discoverySceneLoadFailedMessage,
              onRetry: _reload,
            );
          }
          if (!result.anyPlatformLoggedIn) {
            return AsyncStateView.empty(
              title: l.discoverySceneSignedOutTitle,
              message: l.discoverySceneSignedOutMessage,
              icon: Icons.lock_outline,
            );
          }
          if (!result.hasSongs) {
            if (result.everyLoggedInPlatformFailed) {
              return AsyncStateView.error(
                title: l.discoverySceneLoadFailedTitle,
                message: l.discoverySceneLoadFailedMessage,
                onRetry: _reload,
              );
            }
            return AsyncStateView.empty(
              title: l.discoverySceneEmptyTitle,
              message: l.discoverySceneEmptyMessage,
              icon: Icons.music_off_outlined,
            );
          }
          return _songList(result.songs);
        },
      ),
    );
  }

  Widget _songList(List<Song> songs) {
    return AppScrollbar(
      builder: (controller) => ListView.builder(
        controller: controller,
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: songs.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _SceneHeader(
              scene: widget.scene,
              songCount: songs.length,
              onPlayAll: () =>
                  ref.read(playerProvider.notifier).playPlaylist(songs),
            );
          }
          final i = index - 1;
          return _SceneSongTile(
            song: songs[i],
            // 播放调用照抄 discovery / toplists：整份列表交给 playerProvider，
            // 起点是点中的那一行，这样「下一首」落在同一条场景歌单里。
            onTap: () => ref
                .read(playerProvider.notifier)
                .playPlaylist(songs, startIndex: i),
          );
        },
      ),
    );
  }
}

class _SceneHeader extends StatelessWidget {
  const _SceneHeader({
    required this.scene,
    required this.songCount,
    required this.onPlayAll,
  });

  final ListeningScene scene;
  final int songCount;
  final VoidCallback onPlayAll;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(scene.icon, size: 28, color: cs.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      listeningSceneLabel(context, scene),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l.discoverySceneSongCount(songCount),
                      style: TextStyle(fontSize: 12, color: cs.outline),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: onPlayAll,
                icon: const Icon(Icons.play_arrow, size: 18),
                label: Text(l.discoveryScenePlayAll),
              ),
            ],
          ),
          const Divider(height: 24),
        ],
      ),
    );
  }
}

class _SceneSongTile extends StatelessWidget {
  const _SceneSongTile({required this.song, required this.onTap});

  final Song song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = PlatformAccent.colorOf(context, song.platform);
    final placeholder = Container(
      width: 48,
      height: 48,
      color: accent.withValues(alpha: 0.12),
      child: Icon(Icons.music_note, color: accent),
    );
    return ListTile(
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: song.coverUrl == null || song.coverUrl!.isEmpty
            ? placeholder
            : CachedNetworkImage(
                imageUrl: song.coverUrl!,
                width: 48,
                height: 48,
                memCacheWidth: 96,
                fit: BoxFit.cover,
                placeholder: (_, _) => placeholder,
                errorWidget: (_, _, _) => placeholder,
              ),
      ),
      title: Text(
        song.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15),
      ),
      subtitle: Text(
        song.artistNames,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: cs.outline),
      ),
      trailing: Icon(Icons.play_circle_outline, size: 22, color: accent),
    );
  }
}
