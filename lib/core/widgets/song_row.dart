import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/download/presentation/widgets/download_button.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../models/song.dart';
import '../../l10n/l10n.dart';
import '../theme/app_radius.dart';
import '../theme/app_text.dart';
import '../theme/platform_accent.dart';
import 'platform_badge.dart';
import 'song_cover.dart';

/// The phone app's song row.
///
/// Fourteen pages had grown their own copy: leading index 28/32/34/40, cover
/// 40/46/48, title 14/15/16, trailing "download / more / nothing", and only some
/// of them offered a long-press menu. The differences were never intentional.
///
/// This widget owns the *layout*; the caller owns behaviour ([onTap],
/// [onLongPress]) and may replace the trailing area. Everything visual comes
/// from the shared tokens, so a future restyle is one edit.
class SongRow extends StatelessWidget {
  final Song song;

  /// 1-based position shown before the cover. Null hides the column entirely
  /// (search results, queue previews).
  final int? index;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Right-hand actions. Defaults to nothing — a row with no actions should not
  /// look different from one that has them.
  final List<Widget> trailing;

  /// Replaces the network cover (local files render from disk).
  final Widget? leadingCover;

  /// 44 dp by default; list pages that show more text use 40.
  final double coverSize;

  /// Highlight for "this is the track that is playing".
  final bool isCurrent;

  /// Multi-select / batch highlight.
  final bool selected;

  /// When true a leading selection box is shown instead of the index.
  final bool selectionMode;
  final bool checkValue;
  final ValueChanged<bool?>? onChecked;

  /// Extra line under the artist (album name, listened time …).
  final String? secondaryLabel;

  /// Small glyph drawn right after the cover (an "equalizer" marker for the
  /// currently playing row, a pin, an offline badge …).
  ///
  /// The queue page used to place its equalizer glyph at the row's leading
  /// edge; keeping a slot here lets it stay next to the cover instead of being
  /// pushed to the trailing cluster.
  final Widget? leadingBadge;

  /// Shows the platform chip in the subtitle line. Search mixes services so it
  /// turns this on; library pages do not need it.
  final bool showPlatformBadge;

  /// Adds a heart toggle at the end of the trailing area.
  final bool showLikeButton;

  const SongRow({
    super.key,
    required this.song,
    this.index,
    this.onTap,
    this.onLongPress,
    this.trailing = const <Widget>[],
    this.leadingCover,
    this.coverSize = 44,
    this.isCurrent = false,
    this.selected = false,
    this.selectionMode = false,
    this.checkValue = false,
    this.onChecked,
    this.secondaryLabel,
    this.leadingBadge,
    this.showPlatformBadge = false,
    this.showLikeButton = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = _accentOf(context, song);
    final cover =
        leadingCover ??
        SongCover(
          url: song.coverUrl,
          size: coverSize,
          radius: AppRadius.sm,
          accent: accent,
        );

    final subtitle = Row(
      children: [
        if (showPlatformBadge) ...[
          PlatformBadge(platform: song.platform, compact: true),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            song.artistNames,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // `onSurfaceVariant` is the theme's secondary-text role; the app used
            // to paint artist names with `outline` (a border colour) on many
            // pages, which is why the most useful line in a row was the faintest.
            style: AppText.subtitle.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );

    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.12)
          : isCurrent
          ? scheme.primary.withValues(alpha: 0.08)
          : Colors.transparent,
      borderRadius: AppRadius.smAll,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: AppRadius.smAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              if (selectionMode) ...[
                Checkbox(
                  value: checkValue,
                  onChanged: onChecked,
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 4),
              ] else if (index != null) ...[
                SizedBox(
                  width: 20,
                  child: Text(
                    '$index',
                    textAlign: TextAlign.right,
                    style: AppText.caption.copyWith(
                      color: isCurrent
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              cover,
              if (leadingBadge != null) ...[
                const SizedBox(width: 6),
                leadingBadge!,
              ],
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      song.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.title.copyWith(
                        color: isCurrent ? scheme.primary : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    subtitle,
                    if (secondaryLabel != null &&
                        secondaryLabel!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        secondaryLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ...trailing,
              if (showLikeButton) SongRowLikeButton(song: song),
            ],
          ),
        ),
      ),
    );
  }
}

/// Platform tint for the cover placeholder, so a missing cover still tells the
/// user which service the song came from.
Color _accentOf(BuildContext context, Song song) =>
    PlatformAccent.neutralColorOf(song.platform);

/// Convenience trailing builder: download button sized for a row.
List<Widget> songRowDownloadTrailing(BuildContext context, Song song) => [
  DownloadButton(song: song, size: 22),
];

/// Kept for pages that need the like toggle inline.
class SongRowLikeButton extends ConsumerWidget {
  final Song song;

  const SongRowLikeButton({super.key, required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liked = ref.watch(
      likesProvider.select(
        (state) => state.songs.any(
          (item) => item.id == song.id && item.platform == song.platform,
        ),
      ),
    );
    return IconButton(
      tooltip: liked ? context.l10n.commonUnlike : context.l10n.commonLike,
      onPressed: () => ref.read(likesProvider.notifier).toggleLike(song),
      icon: Icon(
        liked ? Icons.favorite : Icons.favorite_border,
        size: 20,
        color: liked ? Theme.of(context).colorScheme.error : null,
      ),
      visualDensity: VisualDensity.compact,
    );
  }
}
