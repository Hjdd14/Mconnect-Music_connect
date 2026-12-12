import 'package:flutter/material.dart';

import '../../theme/app_text.dart';
import '../design_tokens.dart';
import 'app_button.dart';
import 'app_surface.dart';

/// One action button in an [showAppDialog] dialog.
///
/// [value] is what the dialog's future completes with; a null value closes
/// without a result (the "cancel" case).
@immutable
class AppDialogAction<T> {
  const AppDialogAction({
    required this.label,
    this.value,
    this.isDestructive = false,
    this.isDefault = false,
  });

  final String label;
  final T? value;
  final bool isDestructive;

  /// The single filled action. At most one action per dialog should set this;
  /// the rest render as ghost buttons so the reading order is obvious.
  final bool isDefault;
}

/// Shows the redesign's dialog.
///
/// ## Why this widget exists
///
/// The app's dialogs were four different recipes: `AlertDialog` with the theme's
/// 24 dp radius, `AlertDialog` with a hard-coded 16, a bare `Dialog` with a
/// `Container`, and one that drew its own barrier colour. This wrapper pins the
/// surface (through [AppSurface] + [DesignTokens.dialogRadius]), the title and
/// body type, and the action row — while leaving the *behaviour* to Material.
///
/// ## What differs between the two styles
///
/// * flat — an opaque panel, radius [DesignTokens.dialogRadius], the flat
///   [DesignTokens.scrim] barrier (42 % black).
/// * glass — the same panel shape with the larger glass dialog radius and the
///   glass scrim (35 % light / 55 % dark), so the dialog reads as one more layer
///   above a translucent page rather than a solid sticker.
///
/// ## Invariants
///
/// * Built on [showDialog], so the barrier tap, Escape, focus trap, focus return
///   and the "barrier dismissible" contract stay Material's behaviour.
/// * The action row is an [OverflowBar]: on a narrow phone two long labels stack
///   instead of overflowing.
/// * Actions never drop below the [AppButton] 48 dp target.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required String title,
  String? message,
  Widget? content,
  required List<AppDialogAction<T>> actions,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final tokens = DesignTokens.of(context);
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: tokens.scrim,
    useRootNavigator: useRootNavigator,
    builder: (dialogContext) {
      final dialogTokens = DesignTokens.of(dialogContext);
      final scheme = Theme.of(dialogContext).colorScheme;
      return Dialog(
        // The surface is AppSurface, so the dialog must not paint its own plate —
        // two fills at different alphas is exactly the inconsistency this file
        // exists to remove.
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: AppSurface(
          role: AppSurfaceRole.panel,
          // A dialog is the one surface that must stay readable over the scrim,
          // so it takes the overlay plate rather than the panel tint.
          tint: dialogTokens.overlay,
          radius: dialogTokens.dialogRadius,
          // The dialog sits on a scrim; blurring the scrim adds cost and no
          // readable depth, so it never takes a backdrop slot.
          blur: false,
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppText.h2.copyWith(color: scheme.onSurface),
              ),
              if (message != null && message.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  message,
                  style: AppText.body.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (content != null) ...[
                const SizedBox(height: 16),
                content,
              ],
              const SizedBox(height: 20),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: [
                  for (final action in actions)
                    AppButton(
                      label: action.label,
                      variant: action.isDefault
                          ? AppButtonVariant.filled
                          : AppButtonVariant.ghost,
                      foreground: action.isDestructive ? scheme.error : null,
                      onPressed: () =>
                          Navigator.of(dialogContext).pop(action.value),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
