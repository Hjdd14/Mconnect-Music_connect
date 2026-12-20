import 'package:flutter/material.dart';

import '../../theme/app_text.dart';
import '../design_tokens.dart';

/// Semantic colour of an [AppBadge].
///
/// Tones are roles, not colours: a "new" marker and a "failed" marker must not be
/// picked by hand per page.
enum AppBadgeTone { neutral, accent, success, warning, danger }

/// A small capsule badge (platform name, quality, rank movement, status).
///
/// ## Why this widget exists
///
/// The same 20 dp capsule was hand-built at least six times with font sizes
/// 10/11/12, three paddings and four background alphas; the platform glyph even
/// appeared as one character on one page and two on the next.
///
/// ## What differs between the two styles
///
/// * flat — a **solid** tonal plate with a [DesignTokens.hairline] border.
/// * glass — the same tone at a lower alpha over [DesignTokens.glassTint], with a
///   [DesignTokens.glassRim] border so the tiny shape keeps an edge on a busy
///   background.
///
/// ## Invariants
///
/// * Non-interactive: a badge is never a tap target, so it must not look like a
///   button (no ink, no elevation).
/// * 11 dp label with a 1.2 line height: any smaller fails at normal phone
///   density, any larger turns a badge into a chip.
class AppBadge extends StatelessWidget {
  const AppBadge({
    super.key,
    required this.label,
    this.tone = AppBadgeTone.neutral,
    this.icon,
  });

  static const double height = 20;
  static const double _horizontalPadding = 6;
  static const double _verticalPadding = 2;
  static const double _iconSize = 12;
  static const double _iconGap = 4;

  final String label;
  final AppBadgeTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);

    final (base, foreground) = switch (tone) {
      AppBadgeTone.neutral => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      AppBadgeTone.accent => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      AppBadgeTone.success => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      AppBadgeTone.warning => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      AppBadgeTone.danger => (scheme.errorContainer, scheme.onErrorContainer),
    };
    final background = base.withValues(alpha: tokens.glass ? 0.55 : 0.95);

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(
        horizontal: AppBadge._horizontalPadding,
        vertical: AppBadge._verticalPadding,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        border: Border.all(
          color: tokens.glass ? tokens.glassRim : tokens.hairline,
          width: tokens.glass ? tokens.rimWidth : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: AppBadge._iconSize, color: foreground),
            const SizedBox(width: AppBadge._iconGap),
          ],
          Text(
            label,
            style: AppText.label.copyWith(color: foreground),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
