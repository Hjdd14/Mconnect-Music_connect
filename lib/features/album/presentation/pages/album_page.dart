import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_error_l10n.dart';
import '../../../../core/network/platform_http.dart';
import '../../../../core/share/song_actions.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/theme/platform_accent.dart';
import '../../../../core/utils/snackbar_helper.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/async_state_view.dart';
import '../../../../core/widgets/song_cover.dart';
import '../../../../core/widgets/song_row.dart';
import '../../../../models/album.dart';
import '../../../../models/audio_quality.dart';
import '../../../../models/platform_type.dart';
import '../../../../models/song.dart';
import '../../../download/presentation/providers/download_provider.dart';
import '../../../download/presentation/widgets/download_button.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../providers/album_provider.dart';

/// Album detail: cover, release metadata and the track list.
///
/// Replaces the Wave 0 placeholder. Failure paths stay honest: a platform that
/// does not implement album pages reports `暂不支持`, and an empty track list
/// says so instead of rendering a blank page.
class AlbumPage extends ConsumerStatefulWidget {
  const AlbumPage({
    super.key,
    required this.platform,
    required this.albumId,
    this.albumName,
  });

  final PlatformType platform;
  final String albumId;
  final String? albumName;

  @override
  ConsumerState<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends ConsumerState<AlbumPage> {
  AlbumKey get _key => (platform: widget.platform, albumId: widget.albumId);

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(albumDetailProvider(_key));
    final accent = PlatformAccent.colorOf(context, widget.platform);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.albumName ?? '专辑'),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(albumDetailProvider(_key)),
          ),
        ],
      ),
      body: async.when(
        // First frame is a song list: a skeleton keeps the row rhythm instead of
        // collapsing to a centred spinner.
        loading: () => const AsyncStateView.loading(skeleton: true),
        error: (error, _) {
          final typed = apiExceptionOf(error);
          return AsyncStateView.error(
            title: apiErrorText(context, typed),
            message: typed.details,
            onRetry: () => ref.invalidate(albumDetailProvider(_key)),
          );
        },
        data: (data) {
          if (data.isEmpty) {
            // An album with no tracks is not a failure: there is nothing to
            // retry, so this is an `empty` state rather than an `error` one
            // (the shared contract keeps the two apart).
            return const AsyncStateView.empty(
              title: '暂无专辑信息',
              icon: Icons.album_outlined,
            );
          }
          final songs = data.songs;
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(albumDetailProvider(_key)),
            child: AppScrollbar(
              builder: (controller) => ListView.builder(
                controller: controller,
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: songs.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _AlbumHeader(
                      platform: widget.platform,
                      fallbackName: widget.albumName,
                      album: data.album,
                      songCount: songs.length,
                      accent: accent,
                      onPlayAll: songs.isEmpty
                          ? null
                          : () => ref
                                .read(playerProvider.notifier)
                                .playPlaylist(songs),
                      onCacheAll: songs.isEmpty ? null : () => _cacheAll(songs),
                      onOpenArtist: data.album?.artistId == null
                          ? null
                          : () => context.push(
                              '/artist/${widget.platform.name}/'
                              '${Uri.encodeComponent(data.album!.artistId!)}'
                              '?name=${Uri.encodeComponent(data.album!.artistName ?? '')}',
                            ),
                    );
                  }
                  final i = index - 1;
                  return _AlbumTrackTile(
                    song: songs[i],
                    index: i,
                    onTap: () => ref
                        .read(playerProvider.notifier)
                        .playPlaylist(songs, startIndex: i),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _cacheAll(List<Song> songs) async {
    final report = await ref
        .read(downloadProvider.notifier)
        .cacheSongs(songs, quality: AudioLevel.low);
    if (!mounted) return;
    final started = report.started + report.queued;
    // Goes through the shared helper (not a bare `ScaffoldMessenger` SnackBar):
    // the bare form was not `floating`, so the bottom navigation capsule and
    // the mini player covered it, and it carried no success/error colour.
    showSuccessSnackBar(
      context,
      '已加入离线缓存 $started 首'
      '${report.skipped > 0 ? '，跳过 ${report.skipped} 首' : ''}',
    );
  }
}

class _AlbumHeader extends StatelessWidget {
  const _AlbumHeader({
    required this.platform,
    required this.fallbackName,
    required this.album,
    required this.songCount,
    required this.accent,
    required this.onPlayAll,
    required this.onCacheAll,
    required this.onOpenArtist,
  });

  final PlatformType platform;
  final String? fallbackName;
  final Album? album;
  final int songCount;
  final Color accent;
  final VoidCallback? onPlayAll;
  final VoidCallback? onCacheAll;
  final VoidCallback? onOpenArtist;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final chips = <String>[
      '$songCount 首',
      if (album?.releaseDate != null) _formatDate(album!.releaseDate!),
      if (album?.company != null && album!.company!.isNotEmpty) album!.company!,
      if (album?.genre != null && album!.genre!.isNotEmpty) album!.genre!,
      if (album?.language != null && album!.language!.isNotEmpty)
        album!.language!,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _AlbumCover(coverUrl: album?.coverUrl, accent: accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      album?.name ?? fallbackName ?? '专辑',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.h2,
                    ),
                    const SizedBox(height: 6),
                    if (album?.artistName != null &&
                        album!.artistName!.isNotEmpty)
                      InkWell(
                        onTap: onOpenArtist,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.person_outline, size: 16),
                              const SizedBox(width: 4),
                              Text(
                                album!.artistName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.subtitle.copyWith(color: accent),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      platform.displayName,
                      style: AppText.caption.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final chip in chips)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.12),
                              borderRadius: AppRadius.xsAll,
                            ),
                            child: Text(
                              chip,
                              style: AppText.label.copyWith(color: accent),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (album?.description != null &&
              album!.description!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              album!.description!.trim(),
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton.icon(
                onPressed: onPlayAll,
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('播放全部'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: onCacheAll,
                icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                label: const Text('整张缓存'),
              ),
            ],
          ),
          const Divider(height: 24),
        ],
      ),
    );
  }

  static String _formatDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }
}

class _AlbumTrackTile extends ConsumerWidget {
  const _AlbumTrackTile({
    required this.song,
    required this.index,
    required this.onTap,
  });

  final Song song;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    // One row widget for the whole app (`core/widgets/song_row.dart`): this was
    // a hand-built ListTile with its own 32 dp index gutter and 15/12 text, so
    // an album track and the same track on a playlist page never lined up.
    return SongRow(
      song: song,
      // The album's own track number wins over the list position: a bonus track
      // keeps the number printed on the disc.
      index: song.trackNumber ?? index + 1,
      coverSize: 40,
      onTap: onTap,
      onLongPress: () => showSongActionsMenu(context, ref, song: song),
      trailing: [
        if (song.duration > Duration.zero)
          Text(
            _formatDuration(song.duration),
            style: AppText.caption.copyWith(color: cs.onSurfaceVariant),
          ),
        const SizedBox(width: 4),
        DownloadButton(song: song, size: 22),
      ],
    );
  }

  static String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _AlbumCover extends StatelessWidget {
  const _AlbumCover({required this.coverUrl, required this.accent});

  static const double size = 120;

  final String? coverUrl;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    // **Role label, without the album name.** The cover is meaningful artwork,
    // not decoration, so it is announced as an image — but the album's name is
    // already read as adjacent text, and putting it in here too would make a
    // screen reader say it twice. The label therefore describes the *role* only.
    //
    // Wrapping the whole slot (placeholder included) is deliberate: the role is
    // the same whether or not the artwork loaded, and it keeps the semantics
    // test off the network — `SongCover` never builds an image for a
    // cover-less fixture.
    return Semantics(
      // `container: true` gives the artwork its **own** node. Without it a
      // non-container `Semantics` merges upward into the nearest enclosing node,
      // so the label would be absorbed by an ancestor (the header list) instead
      // of describing the image itself — the same merge rule that made a
      // `Semantics` wrapper around an AppBar action the wrong fix.
      container: true,
      image: true,
      label: '专辑封面',
      // One cover widget for the whole app: the 120 dp album art used to be a
      // bespoke 10 dp-clipped image with an `Icons.album` placeholder, so the
      // same album looked different here and on the artist page.
      child: SongCover(
        url: coverUrl,
        size: size,
        radius: AppRadius.lg,
        accent: accent,
      ),
    );
  }
}
