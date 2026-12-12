import 'package:flutter/material.dart';

import '../../widgets/async_state_view.dart';
import 'app_surface.dart';

/// An empty state placed on an [AppSurface].
///
/// ## Why this widget exists
///
/// [AsyncStateView.empty] is the single source of the "nothing here" copy,
/// icon size and contrast rules, and it is correct on a full page. Section-level
/// empty states (a sub-list inside a scrolling page) need the same content on a
/// bounded plate, and four pages had each grown their own `Container + Column +
/// Text` for that, with the outline-coloured copy the shared widget exists to
/// remove.
///
/// This is a **thin wrapper**: it does not re-implement the empty state, it gives
/// [AsyncStateView.empty] a box and a material.
///
/// ## What differs between the two styles
///
/// Only the plate (see [AppSurface]): opaque hairline panel when flat, a
/// translucent rimmed panel when glass. The copy, the glyph and the retry rules
/// are unchanged, because an empty state is information, not decoration.
///
/// ## Invariants
///
/// * The content still comes from [AsyncStateView], so the M-73 rules
///   (`onSurfaceVariant` body copy, no `outline` paragraphs) cannot drift here.
/// * The plate is optional ([surface]); inside a card that already provides one,
///   pass `surface: false` instead of nesting two materials.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_outlined,
    this.action,
    this.height = defaultHeight,
    this.surface = true,
  });

  /// Height of the bounded content area.
  ///
  /// A section-level empty state must not claim the whole viewport, or the
  /// content above it becomes unreachable. 240 is measured, not guessed: the
  /// shared empty state's glyph (64) + gaps + a two-line message is ~130, and a
  /// [AppButton] action adds 48 + its 12 dp gap — a 200 dp box overflows as soon
  /// as the copy wraps.
  static const double defaultHeight = 240;

  final String title;
  final String? message;
  final IconData icon;

  /// Optional action under the copy (for example a "pick a folder" button).
  /// [AsyncStateView.empty] intentionally offers no retry, so this is the only
  /// way an empty state carries an affordance.
  final Widget? action;

  final double height;
  final bool surface;

  @override
  Widget build(BuildContext context) {
    final content = SizedBox(
      height: height,
      child: Column(
        children: [
          Expanded(
            child: AsyncStateView.empty(
              title: title,
              message: message,
              icon: icon,
            ),
          ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: action,
            ),
        ],
      ),
    );

    if (!surface) return content;
    return AppSurface(
      role: AppSurfaceRole.panel,
      padding: EdgeInsets.zero,
      // A placeholder plate is decoration, not a functional layer: blurring the
      // backdrop behind "nothing here yet" would spend one of the two app-wide
      // slots on a surface the user reads once and leaves.
      blur: false,
      child: content,
    );
  }
}
