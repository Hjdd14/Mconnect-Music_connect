import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../l10n/platform_labels.dart';
import '../../models/platform_type.dart';
import '../theme/app_radius.dart';
import '../theme/app_text.dart';
import '../theme/platform_accent.dart';

/// Platform chip used wherever a list mixes services.
///
/// Three truncation rules existed at once: a single character
/// (`substring(0,1)`), two characters (`substring(0,2)`), and the full name —
/// and the single-character one could throw on a shorter label. This widget
/// renders the label from the shared l10n table and lets [compact] decide
/// whether to shorten it, so adding a new service cannot break a substring.
class PlatformBadge extends StatelessWidget {
  final PlatformType platform;

  /// Compact renders a one-line chip with an 11 dp label.
  final bool compact;

  /// Filled style used inside a row's leading slot.
  final bool filled;

  const PlatformBadge({
    super.key,
    required this.platform,
    this.compact = false,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = PlatformAccent.colorOf(context, platform);
    final label = platform.label(context.l10n);
    final text = compact && label.characters.length > 2
        ? label.characters.take(2).toString()
        : label;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: filled
            ? accent.withValues(alpha: 0.16)
            : accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadius.xs),
        border: filled
            ? Border.all(color: accent.withValues(alpha: 0.4))
            : null,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: (compact ? AppText.label : AppText.caption).copyWith(
          color: accent == scheme.primary ? scheme.primary : accent,
        ),
      ),
    );
  }
}
