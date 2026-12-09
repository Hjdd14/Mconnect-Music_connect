import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/music_comment.dart';
import '../../../../models/song.dart';
import '../providers/comments_provider.dart';
import 'comment_composer.dart';
import 'comment_tile.dart';

/// 打开评论弹层。播放页、长按菜单、桌面正在播放面板都走这一个入口。
Future<void> showCommentsSheet(BuildContext context, Song song) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    enableDrag: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => CommentsSheet(song: song),
  );
}

/// 评论弹层：热门 / 最新 两个 tab。
class CommentsSheet extends ConsumerStatefulWidget {
  const CommentsSheet({super.key, required this.song});

  final Song song;

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);

  /// 热门为空时自动切到"最新"只做一次：用户手动切回热门时不该被再拽回去。
  bool _autoSwitched = false;

  CommentKey get _key =>
      (platform: widget.song.platform, songId: widget.song.id);

  @override
  void initState() {
    super.initState();
    // 首帧之后再拉：build 期间改 provider 状态会触发 Riverpod 的断言。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(commentsProvider(_key).notifier).load());
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(commentsProvider(_key));
    final notifier = ref.read(commentsProvider(_key).notifier);
    final l10n = context.l10n;
    final height = MediaQuery.of(context).size.height * 0.78;

    if (!_autoSwitched && state.loaded && state.hot.isEmpty) {
      _autoSwitched = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _tabs.animateTo(1);
      });
    }

    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    state.total > 0
                        ? '${l10n.commentsTitle} · ${l10n.commentsCount(state.total)}'
                        : l10n.commentsTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
          CommentComposer(song: widget.song),
          if (state.hasError && !state.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.commentsReadFailed,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => unawaited(notifier.refresh()),
                    child: Text(l10n.commentsRetry),
                  ),
                ],
              ),
            ),
          Expanded(child: _buildBody(context, state, notifier)),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CommentsState state,
    CommentsNotifier notifier,
  ) {
    final l10n = context.l10n;
    if (state.loading && state.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.showBlockingError) {
      return Center(
        child: Column(
          key: const ValueKey('comments_error'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off,
              size: 40,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(l10n.commentsReadFailed),
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('comments_retry'),
              onPressed: () => unawaited(notifier.load(force: true)),
              child: Text(l10n.commentsRetry),
            ),
          ],
        ),
      );
    }
    if (state.loaded && state.isEmpty) {
      return Center(child: Text(l10n.commentsEmpty));
    }
    return Column(
      children: [
        TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: l10n.commentsHot),
            Tab(text: l10n.commentsLatest),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _CommentList(
                key: const ValueKey('comments_hot_list'),
                comments: state.hot,
                emptyText: l10n.commentsNoHot,
                paginated: false,
              ),
              _CommentList(
                key: const ValueKey('comments_latest_list'),
                comments: state.latest,
                emptyText: l10n.commentsEmpty,
                paginated: true,
                hasMore: state.hasMore,
                loadingMore: state.loadingMore,
                onLoadMore: () => unawaited(notifier.loadMore()),
                onRefresh: () => notifier.refresh(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 一个 tab 的列表。
///
/// 滚到底自动翻页：footer 一旦被 build 出来就说明用户已经滑到了这里，用
/// post-frame 回调触发一次 loadMore（provider 侧还有 300 ms 节流兜住滚动抖动）。
class _CommentList extends StatelessWidget {
  const _CommentList({
    super.key,
    required this.comments,
    required this.emptyText,
    required this.paginated,
    this.hasMore = false,
    this.loadingMore = false,
    this.onLoadMore,
    this.onRefresh,
  });

  final List<MusicComment> comments;
  final String emptyText;
  final bool paginated;
  final bool hasMore;
  final bool loadingMore;
  final VoidCallback? onLoadMore;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (comments.isEmpty) {
      return Center(child: Text(emptyText, textAlign: TextAlign.center));
    }
    final list = ListView.builder(
      itemCount: comments.length + (paginated ? 1 : 0),
      itemBuilder: (context, index) {
        if (index < comments.length) {
          return CommentTile(comment: comments[index]);
        }
        if (loadingMore) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        if (hasMore) {
          // 看到 footer 就自动翻页；同时保留手动按钮，弱网下用户也能自己再点。
          if (onLoadMore != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) => onLoadMore!());
          }
          return Center(
            child: TextButton(
              key: const ValueKey('comments_load_more'),
              onPressed: onLoadMore,
              child: Text(l10n.commentsLoadMore),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              l10n.commentsNoMore,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        );
      },
    );
    if (onRefresh == null) return list;
    return RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}
