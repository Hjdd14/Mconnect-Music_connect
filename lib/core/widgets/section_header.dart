import 'package:flutter/material.dart';

import '../theme/app_text.dart';

/// Section heading used inside scrolling pages.
///
/// Six hand-written variants existed: 13/primary, 16/w600, 16/w600 + dot +
/// count, 18/w600, 22/w600, and one that just used `titleMedium`. They differ in
/// font size, weight, colour and bottom padding, so two adjacent sections on
/// different pages never lined up.
class SectionHeader extends StatelessWidget {
  final String title;

  /// Optional second line under the title.
  final String? subtitle;

  /// Right-aligned content (a count, a “more” button, a refresh icon).
  final Widget? trailing;

  /// Optional accent bar colour. When set, a 3 dp vertical bar precedes the
  /// title — the pattern the toplist and new-songs pages already used.
  final Color? accent;

  /// Optional glyph before the title (a scene icon, a platform dot …).
  ///
  /// The scene header used to draw its own title row purely to keep its icon;
  /// a leading slot lets it adopt the shared metric without losing the glyph.
  final Widget? leading;

  /// Large variant for the first section of a tab page.
  final bool large;

  final EdgeInsetsGeometry padding;

  const SectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.accent,
    this.leading,
    this.large = false,
    this.padding = const EdgeInsets.fromLTRB(16, 16, 16, 8),
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = (large ? AppText.h1 : AppText.section).copyWith(
      color: scheme.onSurface,
    );

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 8),
          ],
          if (accent != null) ...[
            Container(
              width: 3,
              height: large ? 20 : 16,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}
