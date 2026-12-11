import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/share/song_actions.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/async_state_view.dart';
import '../../../../core/widgets/song_row.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/platform_type.dart';
import '../../../../models/song.dart';
import '../../../download/domain/entities/download_task.dart';
import '../../../download/presentation/providers/download_provider.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../providers/likes_provider.dart';

class LikesPage extends ConsumerWidget {
  const LikesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(likesProvider);
    final notifier = ref.read(likesProvider.notifier);
    final l = context.l10n;

    return Scaffold(
      appBar: AppBar(
        title: Text(l.libraryLikesWithCount(state.filteredSongs.length)),
        actions: [
          if (state.songs.isNotEmpty)
            PopupMenuButton<PlatformType?>(
              icon: const Icon(Icons.filter_list),
              tooltip: l.libraryLikesFilter,
              onSelected: (platform) => notifier.setFilter(platform),
              itemBuilder: (context) => [
                PopupMenuItem(value: null, child: Text(l.commonAllPlatforms)),
                ...PlatformType.values.map(
                  (p) => PopupMenuItem(value: p, child: Text(p.displayName)),
                ),
              ],
            ),
        ],
      ),
      // Three states, one widget — see `AsyncStateView`. The list is read on
      // every app open, so its loading state is the shimmer skeleton rather
      // than a spinner (no layout jump when the rows arrive).
      body: state.isLoading
          ? const AsyncStateView.loading(skeleton: true)
          : state.error != null
          ? AsyncStateView.error(
              title: l.commonLoadFailed,
              message: state.error!,
              onRetry: () => ref.read(likesProvider.notifier).loadLikes(),
            )
          : state.songs.isEmpty
          ? AsyncStateView.empty(
              title: l.libraryLikesEmpty,
              message: l.libraryLikesEmptyHint,
              icon: Icons.favorite_border,
            )
          : state.filteredSongs.isEmpty
          ? AsyncStateView.empty(
              title: l.libraryLikesEmptyForPlatform,
              icon: Icons.filter_alt_off_outlined,
            )
          : _buildSongList(context, ref, state),
    );
  }

  Widget _buildSongList(BuildContext context, WidgetRef ref, LikesState state) {
    final songs = state.filteredSongs;
    return AppScrollbar(
      builder: (controller) => ListView.builder(
        controller: controller,
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: songs.length,
        itemBuilder: (context, index) {
          final song = songs[index];
          // 行本身交给共享 SongRow：序号、封面、平台角标、喜欢按钮都是它的参数，
          // 这一页不再自己拼 ListTile + 心形 IconButton（判定已喜欢是组件内部的
          // `SongRowLikeButton`，页面不再写一遍）。
          return SongRow(
            key: ValueKey('${song.platform.name}_${song.id}'),
            song: song,
            index: index + 1,
            showPlatformBadge: true,
            showLikeButton: true,
            onTap: () {
              ref
                  .read(playerProvider.notifier)
                  .playPlaylist(songs, startIndex: index);
            },
            // Long-press opens the shared song menu, so the gesture means the
            // same thing here as it does on the other song lists. `isLiked` is
            // true by definition (this page lists the liked songs); the download
            // flag is read once per long-press instead of watched, so a
            // downloading song does not rebuild the whole list.
            onLongPress: () => showSongActionsMenu(
              context,
              ref,
              song: song,
              isLiked: true,
              isDownloaded: _hasCompletedDownload(
                ref.read(downloadProvider),
                song,
              ),
              isLocal: false,
            ),
          );
        },
      ),
    );
  }
}

/// Whether [song] has a finished download, at any quality.
///
/// Scans the queue state instead of `DownloadNotifier.isDownloaded`, which
/// needs an [AudioLevel] the row does not know: the menu only uses the flag to
/// stop offering 下载 for a song the user already has.
bool _hasCompletedDownload(DownloadState state, Song song) {
  return state.tasks.any(
    (task) =>
        task.song.id == song.id &&
        task.song.platform == song.platform &&
        task.status == DownloadStatus.completed,
  );
}
