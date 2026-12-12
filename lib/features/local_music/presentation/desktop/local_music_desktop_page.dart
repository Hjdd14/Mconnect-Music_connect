import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../core/design/components/app_menu.dart';
import '../../../../core/desktop/desktop_empty_state.dart';
import '../../../../core/desktop/desktop_page_scaffold.dart';
import '../../../../core/desktop/desktop_song_table.dart';
import '../../../../core/desktop/desktop_song_table_skeleton.dart';
import '../../../../core/desktop/desktop_tokens.dart';
import '../../../../core/utils/snackbar_helper.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/inline_notice.dart';
import '../../../../l10n/l10n.dart';
import '../../../../utils/file_opener.dart';
import '../../../library/presentation/providers/likes_provider.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../../data/local_track_store.dart';
import '../../domain/local_library_query.dart';
import '../providers/local_music_provider.dart';

/// 本地音乐桌面页。
///
/// The phone page is a [Scaffold] with an [AppBar], a bottom selection bar and a
/// [ListView] of [ListTile]s. None of that belongs in the desktop shell: the
/// shell already paints the navigation, the player bar and the rounded plate.
/// This page therefore keeps only what a desktop music manager needs — a
/// toolbar, the scan root, and a table.
///
/// The table header, the column geometry, the platform badge and the duration
/// formatter come from the shared desktop song-table kit, so this page lines up
/// pixel-for-pixel with the library/search/queue tables.
class LocalMusicDesktopPage extends ConsumerStatefulWidget {
  const LocalMusicDesktopPage({super.key});

  @override
  ConsumerState<LocalMusicDesktopPage> createState() =>
      _LocalMusicDesktopPageState();
}

class _LocalMusicDesktopPageState extends ConsumerState<LocalMusicDesktopPage> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(localMusicProvider);
    final notifier = ref.read(localMusicProvider.notifier);
    final currentSongId = ref.watch(
      playerProvider.select((player) => player.currentSong?.id),
    );

    // The provider owns the keyword (it is part of the immutable query), so a
    // "清除筛选" — or a state restored from the database — has to flow back into
    // the text field. Comparing first prevents fighting the user's typing.
    ref.listen(localMusicProvider.select((value) => value.query.keyword), (
      previous,
      next,
    ) {
      if (_searchController.text == next) return;
      _searchController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });

    final tracks = state.queriedTracks;

    return DesktopPageScaffold(
      title: '本地音乐',
      subtitle: '共 ${state.tracks.length} 首 · 桌面表格视图',
      actions: [
        IconButton(
          tooltip: '重新扫描（仅读取变化的文件）',
          onPressed: state.isScanning
              ? null
              : () => unawaited(notifier.rescan()),
          icon: const Icon(Icons.refresh, size: 20),
        ),
        FilledButton.icon(
          onPressed: state.isScanning
              ? null
              : () => unawaited(notifier.pickAndScanDirectory()),
          icon: const Icon(Icons.folder_open, size: 18),
          label: const Text('选择文件夹'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LibraryInfoBar(state: state),
          const SizedBox(height: DesktopSpacing.sm),
          _QueryBar(
            state: state,
            notifier: notifier,
            controller: _searchController,
          ),
          if (state.isScanning)
            const Padding(
              padding: EdgeInsets.only(top: DesktopSpacing.sm),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (state.error != null && state.tracks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: DesktopSpacing.sm),
              child: InlineNotice(
                message: state.error!,
                tone: NoticeTone.error,
                onRetry: () => unawaited(notifier.loadFromIndex()),
              ),
            ),
          const SizedBox(height: DesktopSpacing.md),
          Expanded(
            child: _buildBody(context, state, tracks, currentSongId, notifier),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    LocalMusicState state,
    List<LocalTrackEntry> tracks,
    String? currentSongId,
    LocalMusicNotifier notifier,
  ) {
    if (state.isLoading && state.tracks.isEmpty) {
      // The bare spinner used to hold one 20 px circle while the table that
      // replaces it is ~500 px tall, so the page jumped on the swap. The
      // skeleton already uses DesktopSongTableMetrics, so the row heights match.
      return const DesktopSongTableSkeleton(rows: 8);
    }
    if (state.error != null && state.tracks.isEmpty) {
      return DesktopInlineError(
        message: state.error!,
        onRetry: () => unawaited(notifier.loadFromIndex()),
      );
    }
    if (state.tracks.isEmpty) {
      return DesktopEmptyState(
        icon: Icons.folder_open_outlined,
        title: '还没有本地音乐',
        message: '选择一个文件夹，Mconnect 会读取其中的音频文件与同名歌词',
        action: FilledButton.icon(
          onPressed: () => unawaited(notifier.pickAndScanDirectory()),
          icon: const Icon(Icons.folder_open, size: 18),
          label: const Text('选择文件夹'),
        ),
      );
    }
    if (tracks.isEmpty) {
      return DesktopEmptyState(
        icon: Icons.search_off,
        title: '没有匹配的歌曲',
        message: '换一个关键词，或者清除当前的筛选条件',
        action: OutlinedButton(
          onPressed: notifier.clearQuery,
          child: const Text('清除筛选'),
        ),
      );
    }
    return _TrackTable(
      tracks: tracks,
      state: state,
      currentSongId: currentSongId,
      onSort: (key) => _handleHeaderSort(key, state, notifier),
      onReveal: (track) => unawaited(_revealInFolder(track)),
      onPlay: (index) {
        final songs = [for (final track in tracks) track.toSong()];
        unawaited(
          ref
              .read(playerProvider.notifier)
              .playPlaylist(songs, startIndex: index),
        );
      },
    );
  }

  /// Opens the track's containing folder in the OS file manager.
  ///
  /// "Reveal in folder" on the desktop means "show me where this file lives";
  /// the app has no shell-API for selecting the file itself, so the containing
  /// directory is what `FileOpener` opens (same call the download manager uses).
  Future<void> _revealInFolder(LocalTrackEntry track) async {
    final path = track.path.trim();
    if (path.isEmpty) return;
    try {
      await FileOpener.openFolder(p.dirname(path));
    } on FileOpenerException catch (error) {
      if (!mounted) return;
      showErrorSnackBar(context, error.message);
    }
  }

  /// The shared header reports a [DesktopSongColumn] key. Two of the page's
  /// sort fields (最近添加 / 播放次数) have no column, so they are only reachable
  /// from the toolbar dropdown.
  void _handleHeaderSort(
    String key,
    LocalMusicState state,
    LocalMusicNotifier notifier,
  ) {
    final field = switch (key) {
      DesktopSongColumn.artist => LocalSortField.artist,
      DesktopSongColumn.album => LocalSortField.album,
      DesktopSongColumn.duration => LocalSortField.duration,
      _ => LocalSortField.title,
    };
    if (state.query.sort == field) {
      notifier.toggleSortDirection();
    } else {
      notifier.setSort(field);
    }
  }
}

class _LibraryInfoBar extends StatelessWidget {
  const _LibraryInfoBar({required this.state});

  final LocalMusicState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final directory = state.selectedDirectory;
    final scan = state.lastScan;
    final meta = <String>[
      '共 ${state.tracks.length} 首',
      if (scan != null) '本次解析 ${scan.parsedCount}',
      if (scan != null) '复用 ${scan.reusedCount}',
      if (state.skippedFiles.isNotEmpty) '跳过 ${state.skippedFiles.length} 个文件',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesktopSpacing.md,
        vertical: DesktopSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow.withValues(alpha: 0.6),
        borderRadius: DesktopRadii.mdAll,
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.folder_outlined, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: DesktopSpacing.sm),
          Expanded(
            child: Text(
              directory == null || directory.isEmpty ? '尚未选择扫描文件夹' : directory,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DesktopText.caption.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: DesktopSpacing.md),
          Text(
            meta.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DesktopText.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _QueryBar extends StatelessWidget {
  const _QueryBar({
    required this.state,
    required this.notifier,
    required this.controller,
  });

  final LocalMusicState state;
  final LocalMusicNotifier notifier;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final query = state.query;
    return Row(
      children: [
        SizedBox(
          width: 280,
          child: TextField(
            key: const Key('local-desktop-search-field'),
            controller: controller,
            onChanged: notifier.setKeyword,
            style: DesktopText.body.copyWith(color: scheme.onSurface),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索标题、歌手或专辑',
              hintStyle: DesktopText.body.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              prefixIcon: const Icon(Icons.search, size: 18),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 36,
                minHeight: 36,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: DesktopSpacing.md,
                vertical: DesktopSpacing.sm,
              ),
              filled: true,
              fillColor: scheme.surfaceContainerLow,
              border: const OutlineInputBorder(
                borderRadius: DesktopRadii.mdAll,
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: DesktopRadii.mdAll,
                borderSide: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: DesktopRadii.mdAll,
                borderSide: BorderSide(color: scheme.primary, width: 1.4),
              ),
            ),
          ),
        ),
        const SizedBox(width: DesktopSpacing.sm),
        Container(
          height: 40,
          padding: const EdgeInsets.only(
            left: DesktopSpacing.md,
            right: DesktopSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: DesktopRadii.mdAll,
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<LocalSortField>(
              value: query.sort,
              isDense: true,
              borderRadius: DesktopRadii.mdAll,
              style: DesktopText.body.copyWith(color: scheme.onSurface),
              icon: Icon(
                Icons.unfold_more,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              items: [
                for (final field in LocalSortField.values)
                  DropdownMenuItem<LocalSortField>(
                    value: field,
                    child: Text(field.label),
                  ),
              ],
              onChanged: (field) {
                if (field != null) notifier.setSort(field);
              },
            ),
          ),
        ),
        const SizedBox(width: DesktopSpacing.xs),
        IconButton(
          tooltip: query.descending ? '当前降序，点击切换' : '当前升序，点击切换',
          onPressed: notifier.toggleSortDirection,
          icon: Icon(
            query.descending ? Icons.arrow_downward : Icons.arrow_upward,
            size: 18,
          ),
        ),
        const SizedBox(width: DesktopSpacing.sm),
        Expanded(
          child: Wrap(
            spacing: DesktopSpacing.sm,
            runSpacing: DesktopSpacing.xs,
            children: [
              for (final filter in LocalTrackFilter.values)
                FilterChip(
                  key: Key('local-desktop-filter-${filter.name}'),
                  label: Text(filter.label),
                  selected: query.filters.contains(filter),
                  onSelected: (enabled) =>
                      notifier.toggleFilter(filter, enabled),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
            ],
          ),
        ),
        if (state.isQueryActive)
          TextButton(onPressed: notifier.clearQuery, child: const Text('清除筛选')),
      ],
    );
  }
}

class _TrackTable extends ConsumerWidget {
  const _TrackTable({
    required this.tracks,
    required this.state,
    required this.currentSongId,
    required this.onSort,
    required this.onPlay,
    required this.onReveal,
  });

  final List<LocalTrackEntry> tracks;
  final LocalMusicState state;
  final String? currentSongId;
  final void Function(String key) onSort;
  final ValueChanged<int> onPlay;

  /// Opens the file's containing folder; owned by the page so the failure path
  /// can use the page's snackbar.
  final void Function(LocalTrackEntry track) onReveal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final showAlbum =
            constraints.maxWidth >= DesktopSongTableMetrics.albumBreakpoint;
        final sortKey = switch (state.query.sort) {
          LocalSortField.artist => DesktopSongColumn.artist,
          LocalSortField.album => DesktopSongColumn.album,
          LocalSortField.duration => DesktopSongColumn.duration,
          LocalSortField.title => DesktopSongColumn.title,
          LocalSortField.recentlyAdded || LocalSortField.playCount => null,
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopSongTableHeader(
              showAlbum: showAlbum,
              sortKey: sortKey,
              sortAscending: !state.query.descending,
              onSort: onSort,
              actionsLabel: '播放',
            ),
            const Divider(height: 1),
            Expanded(
              child: AppScrollbar(
                builder: (controller) => ListView.builder(
                  controller: controller,
                  padding: const EdgeInsets.symmetric(
                    vertical: DesktopSpacing.xs,
                  ),
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return DesktopSongRow(
                      key: ValueKey(track.path),
                      song: track.toSong(),
                      index: index,
                      showAlbum: showAlbum,
                      albumLabel: track.displayAlbum,
                      isCurrent: currentSongId == track.path,
                      onTap: () => onPlay(index),
                      onSecondaryTapDown: (details) => unawaited(
                        _showRowMenu(
                          context,
                          ref,
                          track: track,
                          index: index,
                          position: details.globalPosition,
                        ),
                      ),
                      leadingCover: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: _LocalCover(path: track.coverPath),
                      ),
                      trailing: [
                        IconButton(
                          tooltip: '播放',
                          onPressed: () => onPlay(index),
                          icon: const Icon(Icons.play_arrow, size: 18),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 32,
                            height: 32,
                          ),
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Desktop context menu for a local row.
  ///
  /// Same five actions as the shared song table (play / play next / add to the
  /// queue / like) plus the one only a local file can offer: open its folder.
  /// Every entry is an existing call — `onPlay`, `playNext`, `addToQueue`,
  /// `toggleLike`, `onReveal` — and the menu surface is the shared
  /// `showAppMenu`.
  Future<void> _showRowMenu(
    BuildContext context,
    WidgetRef ref, {
    required LocalTrackEntry track,
    required int index,
    required Offset position,
  }) async {
    final song = track.toSong();
    final liked = ref
        .read(likesProvider)
        .songs
        .any((item) => item.id == song.id && item.platform == song.platform);

    final selection = await showAppMenu<String>(
      context,
      globalPosition: position,
      items: [
        AppMenuItem(
          value: 'play',
          label: context.l10n.playerPlay,
          icon: Icons.play_arrow,
        ),
        AppMenuItem(
          value: 'next',
          label: context.l10n.commonPlayNext,
          icon: Icons.skip_next,
        ),
        AppMenuItem(
          value: 'queue',
          label: context.l10n.playerAddToQueue,
          icon: Icons.queue_music,
        ),
        AppMenuItem(
          value: 'like',
          label: liked ? context.l10n.commonUnlike : context.l10n.commonLike,
          icon: liked ? Icons.favorite : Icons.favorite_border,
        ),
        AppMenuItem(value: 'reveal', label: '打开所在文件夹', icon: Icons.folder_open),
      ],
    );
    if (selection == null || !context.mounted) return;

    switch (selection) {
      case 'play':
        onPlay(index);
        break;
      case 'next':
        ref.read(playerProvider.notifier).playNext(song);
        showSuccessSnackBar(context, context.l10n.desktopNextAdded);
        break;
      case 'queue':
        ref.read(playerProvider.notifier).addToQueue(song);
        showSuccessSnackBar(context, context.l10n.playerAddedToQueue);
        break;
      case 'like':
        unawaited(ref.read(likesProvider.notifier).toggleLike(song));
        break;
      case 'reveal':
        onReveal(track);
        break;
    }
  }
}

/// Local covers are files on disk, not URLs: the shared [DesktopCoverArt] goes
/// through CachedNetworkImage, which cannot render a Windows path. The row puts
/// this in the shared cover slot, so the column geometry is still the table's.
/// A row without a cover keeps the same slot so columns still line up.
class _LocalCover extends StatelessWidget {
  const _LocalCover({required this.path});

  final String? path;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.music_note, size: 16, color: scheme.onSurfaceVariant),
    );
    final value = path;
    if (value == null || value.isEmpty) return fallback;
    return Image.file(
      File(value),
      fit: BoxFit.cover,
      cacheWidth: 72,
      errorBuilder: (context, error, stackTrace) => fallback,
    );
  }
}
