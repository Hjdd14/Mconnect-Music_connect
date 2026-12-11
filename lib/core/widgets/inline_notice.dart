import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme/app_radius.dart';
import '../theme/app_text.dart';

/// Inline banner colour role.
enum NoticeTone { info, warning, error, success }

/// The app's single inline notice / status strip.
///
/// Six pages drew their own 8 dp box with hand-picked colours and alphas
/// (0.35/0.4/0.6/0.92). A notice is a *surface*, so it must follow the shape
/// scale, and an error must be the theme's error colour rather than a
/// hand-mixed red.
class InlineNotice extends StatelessWidget {
  final String message;

  /// Optional second line (a hint or an error detail).
  final String? detail;

  final NoticeTone tone;

  /// When provided, an inline “retry” action is rendered as an [ElevatedButton],
  /// matching the rule the shared page-level error state already follows.
  final VoidCallback? onRetry;

  final VoidCallback? onDismiss;

  final Widget? leading;

  const InlineNotice({
    super.key,
    required this.message,
    this.detail,
    this.tone = NoticeTone.info,
    this.onRetry,
    this.onDismiss,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground, icon) = switch (tone) {
      NoticeTone.info => (
        scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        scheme.onSurfaceVariant,
        Icons.info_outline,
      ),
      NoticeTone.warning => (
        scheme.tertiaryContainer.withValues(alpha: 0.45),
        scheme.onTertiaryContainer,
        Icons.warning_amber_outlined,
      ),
      NoticeTone.error => (
        scheme.errorContainer.withValues(alpha: 0.45),
        scheme.onErrorContainer,
        Icons.error_outline,
      ),
      NoticeTone.success => (
        scheme.primaryContainer.withValues(alpha: 0.45),
        scheme.onPrimaryContainer,
        Icons.check_circle_outline,
      ),
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadius.mdAll,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading ??
              Icon(icon, size: 18, color: foreground.withValues(alpha: 0.9)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  message,
                  style: AppText.subtitle.copyWith(color: foreground),
                ),
                if (detail != null && detail!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail!,
                    style: AppText.caption.copyWith(
                      color: foreground.withValues(alpha: 0.82),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onRetry != null)
            // Repository rule 1 (see async_state_view.dart): a retry is always an
            // ElevatedButton. A text button next to a failure reads as a link.
            ElevatedButton(
              onPressed: onRetry,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
              ),
              child: Text(context.l10n.commonRetry),
            ),
          if (onDismiss != null)
            IconButton(
              onPressed: onDismiss,
              tooltip: context.l10n.commonCloseHint,
              icon: const Icon(Icons.close, size: 16),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}
