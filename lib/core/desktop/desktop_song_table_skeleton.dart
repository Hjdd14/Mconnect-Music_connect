import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import 'desktop_tokens.dart';
import '../design/animation_preference.dart';
import 'desktop_song_table.dart';

/// Loading placeholder for the desktop song table.
///
/// Desktop pages used to jump from a bare `CircularProgressIndicator` to a
/// full table, so the content height changed by several hundred pixels in one
/// frame. The skeleton reuses [DesktopSongTableMetrics], so the placeholder rows
/// have exactly the height of the real rows and the swap is silent.
class DesktopSongTableSkeleton extends StatelessWidget {
  final int rows;
  final bool showHeader;

  const DesktopSongTableSkeleton({
    super.key,
    this.rows = 8,
    this.showHeader = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = prefersReducedMotion(context);
    final base = scheme.surfaceContainerHighest.withValues(alpha: 0.55);

    Widget box(double width, double height, {double radius = 4}) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(radius),
      ),
    );

    final list = ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: DesktopSpacing.xs),
      itemCount: rows,
      itemBuilder: (context, index) => SizedBox(
        height: DesktopSongTableMetrics.rowHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DesktopSongTableMetrics.horizontalPadding,
          ),
          child: Row(
            children: [
              box(14, 12),
              const SizedBox(width: DesktopSpacing.sm),
              box(
                DesktopSongTableMetrics.coverSize,
                DesktopSongTableMetrics.coverSize,
                radius: 8,
              ),
              const SizedBox(width: DesktopSpacing.md),
              Expanded(
                flex: 4,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    box(180, 12),
                    const SizedBox(height: 6),
                    box(110, 10),
                  ],
                ),
              ),
              Expanded(flex: 3, child: box(120, 10)),
              const SizedBox(width: DesktopSpacing.md),
              box(48, 10),
            ],
          ),
        ),
      ),
    );

    final body = reduceMotion
        ? list
        : Shimmer.fromColors(
            baseColor: base,
            highlightColor: scheme.surfaceContainerLow,
            child: list,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader) ...[
          const SizedBox(height: 36),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ],
        Expanded(child: body),
      ],
    );
  }
}
