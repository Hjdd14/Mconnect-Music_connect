import 'package:flutter/material.dart';

import '../../theme/app_text.dart';
import '../design_tokens.dart';

/// A capsule filter / choice chip.
///
/// ## Why this widget exists
///
/// The app renders "pick one of these" in three unrelated ways: a raw
/// `ChoiceChip` row (new songs), a `SegmentedButton` (local music) and
/// `ActionChip` (search suggestions). Their heights (32/40/48), radii (8/pill)
/// and selected colours never matched. [AppChip] is the capsule form for the
/// "a row of these filters the list below" case; [AppButton] stays the action
/// form.
///
/// ## What differs between the two styles
///
/// * flat — a solid [DesignTokens.raised] plate with a [DesignTokens.hairline]
///   border; the selected state swaps in the scheme's primary container.
/// * glass — a translucent [DesignTokens.glassTint] plate with a
///   [DesignTokens.glassRim] border, so the chip reads as a thin pane instead of
///   a solid sticker on the wallpaper.
///
/// ## Invariants
///
/// * The pill is 32 dp tall but the **hit target is 48 dp**: chips sit in dense
///   rows where a 32 dp target is a miss waiting to happen.
/// * Selected state is never colour-only: [Semantics.selected] carries it too.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.onTap,
    this.semanticLabel,
  });

  /// Painted pill height.
  static const double visualHeight = 32;

  /// Minimum touch target.
  static const double minTouchTarget = 48;

  static const double _horizontalPadding = 12;
  static const double _iconSize = 16;
  static const double _iconGap = 6;

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    final radius = BorderRadius.circular(tokens.pillRadius);

    final background = selected
        ? (tokens.glass
              ? scheme.primaryContainer.withValues(alpha: 0.78)
              : scheme.primaryContainer)
        : (tokens.glass ? tokens.glassTint : tokens.raised);
    final foreground = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurface;
    final border = tokens.glass ? tokens.glassRim : tokens.hairline;

    final pill = Container(
      height: AppChip.visualHeight,
      padding: const EdgeInsets.symmetric(
        horizontal: AppChip._horizontalPadding,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: radius,
        border: Border.all(
          color: border,
          width: tokens.glass ? tokens.rimWidth : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: AppChip._iconSize, color: foreground),
            const SizedBox(width: AppChip._iconGap),
          ],
          Text(
            label,
            style: AppText.caption.copyWith(
              color: foreground,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );

    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        selected: selected,
        label: semanticLabel,
        child: SizedBox(
          height: AppChip.minTouchTarget,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: radius,
              child: Center(child: pill),
            ),
          ),
        ),
      ),
    );
  }
}
