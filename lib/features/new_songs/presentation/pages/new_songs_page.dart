import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/share/song_actions.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/theme/platform_accent.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/async_state_view.dart';
import '../../../../core/widgets/inline_notice.dart';
import '../../../../core/widgets/section_header.dart';
import '../../../../core/widgets/song_row.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/platform_type.dart';
import '../../../../models/song.dart';
import '../../../../platform/base/music_platform.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../providers/new_songs_provider.dart';

/// 新歌速递 — new releases per platform and region.
///
/// A platform that cannot serve the selected region says so in place of the
/// list (该地区暂不支持 / 暂不支持新歌速递), because an empty list is
/// indistinguishable from "no new songs today".
class NewSongsPage extends ConsumerStatefulWidget {
  const NewSongsPage({super.key});

  @override
  ConsumerState<NewSongsPage> createState() => _NewSongsPageState();
}

class _NewSongsPageState extends ConsumerState<NewSongsPage> {
  @override
  void initState() {
    super.initState();
    final state = ref.read(newSongsProvider);
    if (!state.hasAnyData && !state.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(newSongsProvider.notifier).load();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(newSongsProvider);
    final l = context.l10n;
    final platforms = PlatformType.musicServices.where((platform) {
      return state.songsForPlatform(platform).isNotEmpty ||
          state.noticeForPlatform(platform) != null ||
          state.errorForPlatform(platform) != null;
    }).toList();

    // 首屏还没有任何数据时的 loading 用共享骨架屏（原来是列表里塞一个转圈，
    // 数据到位时整屏跳一下）。
    final firstLoad = state.isLoading && !state.hasAnyData;

    return Scaffold(
      appBar: AppBar(
        title: Text(l.discoveryNewSongs),
        actions: [
          IconButton(
            tooltip: l.discoverySceneRefresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(newSongsProvider.notifier).refresh(),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              itemCount: NewSongRegionLabels.ordered.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final region = NewSongRegionLabels.ordered[index];
                return ChoiceChip(
                  label: Text(newSongRegionLabels[region]!),
                  selected: state.region == region,
                  onSelected: (_) =>
                      ref.read(newSongsProvider.notifier).load(region: region),
                );
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(newSongsProvider.notifier).refresh(),
              child: firstLoad
                  ? const AsyncStateView.loading(skeleton: true)
                  : platforms.isEmpty
                  ? _emptyState()
                  : AppScrollbar(
                      builder: (controller) => ListView(
                        controller: controller,
                        padding: const EdgeInsets.only(bottom: 24),
                        children: [
                          for (final platform in platforms)
                            _PlatformNewSongsSection(
                              platform: platform,
                              songs: state.songsForPlatform(platform),
                              notice: state.noticeForPlatform(platform),
                              error: state.errorForPlatform(platform),
                              onRetry: () =>
                                  ref.read(newSongsProvider.notifier).refresh(),
                              onPlay: (index, songs) => ref
                                  .read(playerProvider.notifier)
                                  .playPlaylist(songs, startIndex: index),
                            ),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// 一个平台都没有可展示内容：走共享空态，而不是页面自己的 Centered Text。
  ///
  /// 仍然可下拉刷新 —— 空态被放进一个总能滚动的 sliver 里，否则
  /// RefreshIndicator 在空白页上不响应手势，而空态文案正是在让用户下拉。
  Widget _emptyState() {
    return const CustomScrollView(
      physics: AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: AsyncStateView.empty(
            title: '暂无新歌数据，下拉刷新重试',
            icon: Icons.music_off_outlined,
          ),
        ),
      ],
    );
  }
}

/// Region order for the chips (the enum's declaration order is the display
/// order; kept here so the page does not depend on that by accident).
class NewSongRegionLabels {
  NewSongRegionLabels._();

  static const List<NewSongRegion> ordered = [
    NewSongRegion.all,
    NewSongRegion.chinese,
    NewSongRegion.western,
    NewSongRegion.japanese,
    NewSongRegion.korean,
    NewSongRegion.hongKongTaiwan,
  ];
}

class _PlatformNewSongsSection extends StatelessWidget {
  const _PlatformNewSongsSection({
    required this.platform,
    required this.songs,
    required this.notice,
    required this.error,
    required this.onRetry,
    required this.onPlay,
  });

  final PlatformType platform;
  final List<Song> songs;
  final String? notice;
  final String? error;
  final VoidCallback onRetry;
  final void Function(int index, List<Song> songs) onPlay;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final accent = PlatformAccent.colorOf(context, platform);
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 平台分组标题：原来是 16/w600 + 自画圆点 + 手写计数，现在走共享
        // SectionHeader（竖条 accent + 16/w700 + trailing 计数）。
        SectionHeader(
          platform.displayName,
          accent: accent,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          trailing: songs.isEmpty
              ? null
              : Text(
                  l.librarySongCount(songs.length),
                  style: AppText.caption.copyWith(color: cs.onSurfaceVariant),
                ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: InlineNotice(
              message: error!,
              tone: NoticeTone.error,
              onRetry: onRetry,
            ),
          ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: InlineNotice(
              key: ValueKey('new-songs-notice-${platform.name}'),
              message: notice!,
            ),
          ),
        for (var i = 0; i < songs.length; i++)
          _NewSongTile(song: songs[i], onTap: () => onPlay(i, songs)),
      ],
    );
  }
}

class _NewSongTile extends ConsumerWidget {
  const _NewSongTile({required this.song, required this.onTap});

  final Song song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 行是共享 SongRow：封面（accent@12% 占位 + 2x 解码）、标题/副标题字阶、
    // 下载按钮都由组件统一；专辑名放在 secondaryLabel，副标题仍是歌手。
    return SongRow(
      song: song,
      coverSize: 48,
      secondaryLabel: song.album?.name,
      trailing: songRowDownloadTrailing(context, song),
      onTap: onTap,
      onLongPress: () => showSongActionsMenu(context, ref, song: song),
    );
  }
}
