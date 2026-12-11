import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';

/// One cover widget for the whole phone UI.
///
/// Four different placeholder treatments existed (accent 12 %, surfaceContainer,
/// primaryContainer, AppColors.placeholder), so the same missing cover produced
/// a different colour on each page and the list "flashed" when scrolling between
/// screens. `memCacheWidth` was also passed as 76/96/192/220/600 for covers of
/// identical size.
class SongCover extends StatelessWidget {
  final String? url;
  final double size;
  final double radius;

  /// Tint used for the placeholder and the fallback glyph.
  final Color? accent;

  /// Glyph size factor applied to [size].
  final double iconScale;

  final BorderRadiusGeometry? borderRadius;

  const SongCover({
    super.key,
    required this.url,
    required this.size,
    this.radius = AppRadius.sm,
    this.accent,
    this.iconScale = 0.42,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = accent ?? scheme.primary;
    final shape = borderRadius ?? BorderRadius.circular(radius);
    final placeholder = _Placeholder(
      size: size,
      tint: tint,
      iconScale: iconScale,
    );

    return ClipRRect(
      borderRadius: shape,
      child: SizedBox(
        width: size,
        height: size,
        child: url == null || url!.trim().isEmpty
            ? placeholder
            : CachedNetworkImage(
                imageUrl: url!,
                width: size,
                height: size,
                fit: BoxFit.cover,
                // One rule for every cover: decode at 2x the logical size.
                memCacheWidth: (size * 2).round(),
                placeholder: (_, _) => placeholder,
                errorWidget: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final double size;
  final Color tint;
  final double iconScale;

  const _Placeholder({
    required this.size,
    required this.tint,
    required this.iconScale,
  });

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: tint.withValues(alpha: 0.12),
      child: Icon(
        Icons.music_note,
        size: size * iconScale,
        color: tint,
        // The cover is decorative next to a title that already names the song;
        // labelling it would make TalkBack read the same song twice.
        semanticLabel: null,
      ),
    );
  }
}

/// Square cover with a rounded avatar look (artists).
class ArtistAvatar extends StatelessWidget {
  final String? url;
  final double size;

  const ArtistAvatar({super.key, required this.url, required this.size});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url == null || url!.trim().isEmpty
            ? ColoredBox(
                color: AppColors.placeholder(context),
                child: Icon(Icons.person, size: size * 0.5),
              )
            : CachedNetworkImage(
                imageUrl: url!,
                width: size,
                height: size,
                fit: BoxFit.cover,
                memCacheWidth: (size * 2).round(),
                placeholder: (_, _) =>
                    ColoredBox(color: AppColors.placeholder(context)),
                errorWidget: (_, _, _) => ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: Icon(Icons.person, size: size * 0.5),
                ),
              ),
      ),
    );
  }
}
