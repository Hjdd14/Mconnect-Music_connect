import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design/components/app_notice.dart';
import '../../../../core/network/api_error_l10n.dart';
import '../../../../core/network/platform_http.dart';
import '../../../../core/share/song_actions.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/theme/platform_accent.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/async_state_view.dart';
import '../../../../core/widgets/section_header.dart';
import '../../../../core/widgets/song_cover.dart';
import '../../../../core/widgets/song_row.dart';
import '../../../../models/album.dart';
import '../../../../models/artist.dart';
import '../../../../models/platform_type.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../providers/artist_provider.dart';

/// Artist page: avatar, bio, counts, 热门歌曲 和 专辑列表.
class ArtistPage extends ConsumerStatefulWidget {
  const ArtistPage({
    super.key,
    required this.platform,
    required this.artistId,
    this.artistName,
  });

  final PlatformType platform;
  final String artistId;
  final String? artistName;

  @override
  ConsumerState<ArtistPage> createState() => _ArtistPageState();
}

class _ArtistPageState extends ConsumerState<ArtistPage> {
  ArtistKey get _key => (platform: widget.platform, artistId: widget.artistId);

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(artistPageProvider(_key));
    final accent = PlatformAccent.colorOf(context, widget.platform);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.artistName ?? '歌手'),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(artistPageProvider(_key)),
          ),
        ],
      ),
      body: async.when(
        // The page's first frame is a grid + a list, so the skeleton (not a
        // centred spinner) is what matches the content that is coming.
        loading: () => const AsyncStateView.loading(skeleton: true),
        error: (error, _) {
          final typed = apiExceptionOf(error);
          return AsyncStateView.error(
            title: apiErrorText(context, typed),
            message: typed.details,
            onRetry: () => ref.invalidate(artistPageProvider(_key)),
          );
        },
        data: (data) {
          if (data.isEmpty) {
            // Nothing to show is not a failure. The `artistError` reason (e.g.
            // the platform answered but every section came back empty) is still
            // surfaced, but no retry is offered because there is nothing to
            // retry — the shared contract draws that line.
            return AsyncStateView.empty(
              title: '暂无艺人信息',
              message: data.artistError,
              icon: Icons.person_off_outlined,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(artistPageProvider(_key)),
            child: AppScrollbar(
              builder: (controller) => ListView(
                controller: controller,
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  _ArtistHeader(
                    artist: data.artist,
                    fallbackName: widget.artistName ?? '歌手',
                    platform: widget.platform,
                    error: data.artistError,
                    onPlayAll: data.topSongs.isEmpty
                        ? null
                        : () => ref
                              .read(playerProvider.notifier)
                              .playPlaylist(data.topSongs),
                  ),
                  const SectionHeader('专辑'),
                  if (data.albums.isNotEmpty)
                    SizedBox(
                      height: 172,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: data.albums.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, index) => _AlbumCard(
                          album: data.albums[index],
                          platform: widget.platform,
                          accent: accent,
                        ),
                      ),
                    )
                  else if (data.albumsError != null)
                    _InlineError(message: data.albumsError!)
                  else
                    const _InlineHint(text: '暂无专辑信息'),
                  const SectionHeader('热门歌曲'),
                  if (data.topSongsError != null)
                    _InlineError(message: data.topSongsError!)
                  else if (data.topSongs.isEmpty)
                    const _InlineHint(text: '暂无热门歌曲')
                  else
                    // Shared song row: this list was a hand-built ListTile with
                    // its own 28 dp rank gutter, so the rank column did not line
                    // up with the album page's track numbers.
                    for (var i = 0; i < data.topSongs.length; i++)
                      SongRow(
                        song: data.topSongs[i],
                        index: i + 1,
                        coverSize: 40,
                        // The album under the artist: two versions of the same
                        // song differ by album, and the rank list is where the
                        // user compares them.
                        secondaryLabel: data.topSongs[i].album?.name,
                        onTap: () => ref
                            .read(playerProvider.notifier)
                            .playPlaylist(data.topSongs, startIndex: i),
                        onLongPress: () => showSongActionsMenu(
                          context,
                          ref,
                          song: data.topSongs[i],
                        ),
                        trailing: songRowDownloadTrailing(
                          context,
                          data.topSongs[i],
                        ),
                      ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ArtistHeader extends StatelessWidget {
  const _ArtistHeader({
    required this.artist,
    required this.fallbackName,
    required this.platform,
    required this.error,
    required this.onPlayAll,
  });

  final Artist? artist;
  final String fallbackName;
  final PlatformType platform;
  final String? error;
  final VoidCallback? onPlayAll;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final counts = <String>[
      if (artist?.songCount != null) '${artist!.songCount} 首歌曲',
      if (artist?.albumCount != null) '${artist!.albumCount} 张专辑',
      if (artist?.fansCount != null) '${artist!.fansCount} 粉丝',
    ];
    final brief = artist?.briefDesc?.trim();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Avatar(url: artist?.avatarUrl),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      artist?.name ?? fallbackName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.h2,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      platform.displayName,
                      style: AppText.caption.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (counts.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        counts.join(' · '),
                        style: AppText.caption.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: onPlayAll,
                      icon: const Icon(Icons.play_arrow, size: 18),
                      label: const Text('播放全部'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (error != null) ...[
            const SizedBox(height: 8),
            _InlineError(message: error!),
          ],
          if (brief != null && brief.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              brief,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url});

  final String? url;

  static const double size = 96;

  @override
  Widget build(BuildContext context) {
    // Same pattern as the album cover (`album_page.dart`): a **role-only** label,
    // no artist name (the name is read as adjacent text, so repeating it here
    // would make a screen reader say it twice), and `container: true` so the
    // artwork gets its OWN node — a non-container `Semantics` merges upward into
    // the nearest enclosing node instead.
    //
    // The whole slot is wrapped (placeholder included, no `avatarUrl` in the
    // fixture) because the role is the same whether or not the image loaded —
    // which also keeps the network image out of the widget test entirely.
    return Semantics(
      container: true,
      image: true,
      label: '歌手头像',
      // One round avatar for the app (`song_cover.dart`): the local size,
      // placeholder colour and `memCacheWidth` used to be re-derived here.
      child: ArtistAvatar(url: url, size: size),
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({
    required this.album,
    required this.platform,
    required this.accent,
  });

  static const double _coverSize = 110;

  final Album album;
  final PlatformType platform;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: _coverSize,
      child: InkWell(
        onTap: () => context.push(
          '/album/${platform.name}/${Uri.encodeComponent(album.id)}'
          '?name=${Uri.encodeComponent(album.name)}',
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SongCover(
              url: album.coverUrl,
              size: _coverSize,
              radius: AppRadius.sm,
              accent: accent,
            ),
            const SizedBox(height: 6),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption,
            ),
            Text(
              album.releaseDate == null ? '' : '${album.releaseDate!.year}',
              style: AppText.caption.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineHint extends StatelessWidget {
  const _InlineHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        text,
        // Contract rule 2: body copy uses the theme's secondary-text role.
        // `outline` is a *border* colour and fails contrast as copy.
        style: AppText.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    // The shared notice surface (radius, tone colours, icon) instead of a
    // hand-drawn row: the section errors looked different from the page-level
    // error and from the same notice on any other page. No retry here — a
    // section that failed has nothing of its own to retry, the page header's
    // refresh covers it.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: AppNotice(message: message, tone: NoticeTone.error),
    );
  }
}
