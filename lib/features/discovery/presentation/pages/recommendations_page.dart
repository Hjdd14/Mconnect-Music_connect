import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/share/song_actions.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/async_state_view.dart';
import '../../../../core/widgets/song_row.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/platform_type.dart';
import '../../../../models/song.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../providers/recommendations_provider.dart';

class RecommendationsPage extends ConsumerStatefulWidget {
  const RecommendationsPage({super.key});

  @override
  ConsumerState<RecommendationsPage> createState() =>
      _RecommendationsPageState();
}

class _RecommendationsPageState extends ConsumerState<RecommendationsPage>
    with SingleTickerProviderStateMixin {
  TabController? _tabController;
  int _lastTabCount = 0;

  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider.select((s) => s.loggedUsers), (
      previous,
      next,
    ) {
      if (!mounted || previous == next) return;
      ref.read(recommendationsProvider.notifier).loadRecommendations();
    });
    final state = ref.read(recommendationsProvider);
    if (state.songsByPlatform.isEmpty && !state.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(recommendationsProvider.notifier).loadRecommendations();
      });
    }
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  void _syncTabController(int length) {
    if (length <= 0) {
      _tabController?.dispose();
      _tabController = null;
      _lastTabCount = 0;
      return;
    }
    if (_lastTabCount != length) {
      final previousIndex = _tabController?.index ?? 0;
      _tabController?.dispose();
      _tabController = TabController(length: length, vsync: this);
      // Preserve index if still valid
      if (previousIndex < length) {
        _tabController!.index = previousIndex;
      }
      _lastTabCount = length;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(recommendationsProvider);
    final l = context.l10n;
    final platforms = state.songsByPlatform.keys.toList();
    _syncTabController(platforms.length);

    return Scaffold(
      appBar: AppBar(
        title: Text(l.discoveryDaily),
        actions: [
          // `tooltip` is what an icon-only button needs, and it is also the
          // mechanism this page's accessibility case asserts.
          //
          // **Two semantic channels — do not confuse them.** `IconButton
          // (tooltip:)` publishes through `Tooltip`, which builds
          // `Semantics(tooltip: message)`: the text lands in the semantics
          // **tooltip** field, NOT in **label**. That mismatch is why the first
          // version of the audit test failed: it asserted
          // `find.bySemanticsLabel('刷新')` (label channel) and found 0 while the
          // button was perfectly fine. The test now reads `getSemantics(...)`
          // and asserts the field the tooltip actually writes to.
          //
          // Deliberately NOT wrapped in `Semantics(label: '刷新')`: a
          // non-container `Semantics` does not create its own node, it merges
          // into the nearest *enclosing* node — which for an `AppBar` action is
          // an app-bar-level ancestor, so the label would end up describing the
          // wrong node. If the label channel is wanted here later, the right
          // mechanism is the icon's own `Icon(semanticLabel: ...)`, which merges
          // upward into the button; that needs its own verified round.
          IconButton(
            tooltip: l.discoverySceneRefresh,
            // **Controlled experiment (W3-B).** `Icon(semanticLabel:)` is
            // supposed to put the text into the **label** channel — what a screen
            // reader announces as the button's content description — unlike
            // `tooltip`, which lands in the **tooltip** channel. Whether it
            // survives `IconButton`'s own semantics (i.e. actually reaches the
            // button's node) is what the audit test measures. If that assertion
            // fails, this `semanticLabel` is inert and gets removed again rather
            // than left in as a guess.
            icon: Icon(Icons.refresh, semanticLabel: l.discoverySceneRefresh),
            onPressed: () => ref
                .read(recommendationsProvider.notifier)
                .loadRecommendations(),
          ),
        ],
        bottom: _tabController != null
            ? TabBar(
                controller: _tabController!,
                tabs: platforms.map((p) => Tab(text: p.displayName)).toList(),
              )
            : null,
      ),
      body: state.isLoading
          ? const AsyncStateView.loading()
          : platforms.isEmpty
          ? state.error != null
                ? AsyncStateView.error(
                    title: l.commonLoadFailed,
                    message: state.error!,
                    onRetry: () => ref
                        .read(recommendationsProvider.notifier)
                        .loadRecommendations(),
                  )
                : const AsyncStateView.empty(
                    title: '请先登录平台账号',
                    icon: Icons.wb_sunny_outlined,
                  )
          : TabBarView(
              controller: _tabController!,
              children: platforms.map((platform) {
                final songs = state.songsForPlatform(platform);
                return _PlatformRecommendations(
                  platform: platform,
                  songs: songs,
                  error: state.errorsByPlatform[platform],
                  onRetry: () => ref
                      .read(recommendationsProvider.notifier)
                      .loadRecommendations(),
                );
              }).toList(),
            ),
    );
  }
}

class _PlatformRecommendations extends StatelessWidget {
  final PlatformType platform;
  final List<Song> songs;
  final String? error;

  /// Retries the recommendation load. The provider has no per-platform entry
  /// point, so a failed platform is reloaded together with the others.
  final VoidCallback onRetry;

  const _PlatformRecommendations({
    required this.platform,
    required this.songs,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (songs.isNotEmpty) {
      return _SongList(songs: songs);
    }

    // A failed platform used to render as an error with no way out. Rule 3 of
    // `AsyncStateView` is exactly this case: an error state must offer a retry.
    if (error != null && error!.isNotEmpty) {
      return AsyncStateView.error(
        title: '${platform.displayName}每日推荐加载失败',
        message: error,
        onRetry: onRetry,
      );
    }

    return AsyncStateView.empty(
      title: '${platform.displayName}暂无每日推荐',
      icon: Icons.music_note_outlined,
    );
  }
}

class _SongList extends ConsumerWidget {
  final List<Song> songs;

  const _SongList({required this.songs});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppScrollbar(
      builder: (controller) => ListView.builder(
        controller: controller,
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: songs.length,
        itemBuilder: (context, index) {
          final song = songs[index];
          // 每日推荐的行也是共享 SongRow（序号 + 封面 + 下载按钮），
          // 不再自己拼 ListTile。
          return SongRow(
            song: song,
            index: index + 1,
            trailing: songRowDownloadTrailing(context, song),
            onTap: () {
              ref
                  .read(playerProvider.notifier)
                  .playPlaylist(songs, startIndex: index);
            },
            // 长按菜单位置和其它歌曲列表一致（这一页以前没有）。
            onLongPress: () => showSongActionsMenu(context, ref, song: song),
          );
        },
      ),
    );
  }
}
