import 'package:flutter/material.dart';

import '../../widgets/inline_notice.dart';

export '../../widgets/inline_notice.dart' show NoticeTone;

/// An inline notice (status strip, warning, per-platform failure).
///
/// ## Why this widget exists
///
/// [InlineNotice] already owns the four tones, the icon pairing, the optional
/// detail line and the rule that a retry is an `ElevatedButton`. What it does not
/// own is the *decoration set* the redesign introduced, so [AppNotice] is the
/// name pages should use from now on: it keeps the tone semantics in one place
/// and gives the redesign a single import surface.
///
/// This is deliberately a **thin wrapper, not a copy**: re-implementing the tone
/// table here is how the app ended up with six hand-mixed reds in the first
/// place.
///
/// ## What differs between the two styles
///
/// The tone palette (container / on-container pairs) is shared, because an error
/// must read as an error in both styles. A page that wants the notice framed
/// wraps it in [AppSurface], which gives the flat style a hairline plate and the
/// glass style a translucent rimmed one; the notice itself stays a strip, because
/// an inline notice that looks like a card competes with the content around it.
///
/// ## Invariants
///
/// * Retry stays an `ElevatedButton` (repository rule 1) — inherited, not
///   re-chosen here.
/// * A notice never becomes the only way to see an error: it supplements the
///   page's state view, it does not replace it.
class AppNotice extends StatelessWidget {
  const AppNotice({
    super.key,
    required this.message,
    this.detail,
    this.tone = NoticeTone.info,
    this.onRetry,
    this.onDismiss,
    this.leading,
  });

  /// Convenience for the most common tone; keeps call sites short without
  /// inventing a second widget.
  const AppNotice.error({
    super.key,
    required this.message,
    this.detail,
    this.onRetry,
    this.onDismiss,
    this.leading,
  }) : tone = NoticeTone.error;

  final String message;
  final String? detail;
  final NoticeTone tone;
  final VoidCallback? onRetry;
  final VoidCallback? onDismiss;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return InlineNotice(
      message: message,
      detail: detail,
      tone: tone,
      onRetry: onRetry,
      onDismiss: onDismiss,
      leading: leading,
    );
  }
}
