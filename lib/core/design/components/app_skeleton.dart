import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../design_tokens.dart';

/// A single placeholder plate.
///
/// ## Why this widget exists
///
/// [AsyncStateView] already ships a six-row skeleton, but pages that need a
/// different row shape (a grid of covers, a two-line header) hand-rolled their own
/// `Shimmer.fromColors` with a different base/highlight pair. This is the one
/// plate every such layout composes from.
///
/// ## What differs between the two styles
///
/// Both styles use the token colours for the plate ([DesignTokens.overlay] base,
/// [DesignTokens.raised] highlight). The difference is *contrast*: glass's base is
/// already translucent, so the highlight sits closer to the base — the shimmer
/// animation carries the motion instead of a colour step.
///
/// ## Invariants
///
/// * A skeleton is **not** a progress indicator: it must not animate on a reduced
///   motion setting. [shimmer] lets a caller draw the static plate instead
///   (set it to false inside a shared [Shimmer] whose child is the whole list).
/// * Never put real text inside a skeleton — the shimmer shader would recolour it.
class AppSkeleton extends StatelessWidget {
  const AppSkeleton({
    super.key,
    required this.height,
    this.width,
    this.radius,
    this.shimmer = true,
  });

  final double height;
  final double? width;

  /// Defaults to [DesignTokens.tileRadius].
  final double? radius;

  final bool shimmer;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    final plate = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: tokens.overlay,
        borderRadius: BorderRadius.circular(radius ?? tokens.tileRadius),
      ),
    );
    if (!shimmer) return plate;
    return Shimmer.fromColors(
      baseColor: tokens.overlay,
      highlightColor: tokens.raised,
      child: plate,
    );
  }
}

/// The shared list skeleton: cover plate + two text plates per row.
///
/// One [Shimmer] wraps the whole list (not one per row): each shimmer owns a
/// shader mask, and six of them is a measurable cost on a low-end phone.
class AppSkeletonList extends StatelessWidget {
  const AppSkeletonList({
    super.key,
    this.rows = 6,
    this.showLeading = true,
    this.leadingSize = 44,
  });

  static const double _horizontalPadding = 16;
  static const double _rowPadding = 8;
  static const double _leadingGap = 12;
  static const double _titleHeight = 14;
  static const double _subtitleHeight = 12;
  static const double _lineGap = 8;
  static const double _titleWidth = 180;
  static const double _subtitleWidth = 110;

  final int rows;
  final bool showLeading;
  final double leadingSize;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    return Shimmer.fromColors(
      baseColor: tokens.overlay,
      highlightColor: tokens.raised,
      child: ListView.builder(
        key: const Key('app-skeleton-list'),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: _rowPadding),
        itemCount: rows,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _horizontalPadding,
            vertical: _rowPadding,
          ),
          child: Row(
            children: [
              if (showLeading) ...[
                AppSkeleton(
                  width: leadingSize,
                  height: leadingSize,
                  shimmer: false,
                ),
                const SizedBox(width: _leadingGap),
              ],
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSkeleton(
                      width: _titleWidth,
                      height: _titleHeight,
                      shimmer: false,
                    ),
                    SizedBox(height: _lineGap),
                    AppSkeleton(
                      width: _subtitleWidth,
                      height: _subtitleHeight,
                      shimmer: false,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
