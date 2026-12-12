import 'package:flutter/material.dart';

import '../design_tokens.dart';

/// The redesign's switch.
///
/// ## Why this widget exists
///
/// Settings pages mix `Switch` and `SwitchListTile` at three densities. This is
/// the standalone control; the row wrapper stays the page's business.
///
/// ## What differs between the two styles
///
/// * flat — the on-track is the scheme's primary, the off-track is a raised
///   plate with a hairline outline.
/// * glass — the off-track outline becomes [DesignTokens.glassRim] so the "off"
///   state stays visible on a translucent panel instead of dissolving into it.
///
/// ## Invariants
///
/// * **Never re-implements the gesture**: this wraps a real [Switch], so drag,
///   tap, keyboard toggle and the platform's announcement are unchanged.
/// * The row is 48 dp tall (the Material switch's own target height) so a
///   standalone switch in a dense row is still reachable.
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.semanticLabel,
  });

  static const double minTouchTarget = 48;

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    final enabled = onChanged != null;

    final control = SwitchTheme(
      data: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.disabled)) {
            return scheme.onSurface.withValues(alpha: 0.38);
          }
          return states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.disabled)) {
            return tokens.raised.withValues(alpha: 0.55);
          }
          return states.contains(WidgetState.selected)
              ? scheme.primary
              : tokens.raised;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return tokens.glass ? tokens.glassRim : tokens.hairline;
        }),
        overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.pressed)) {
            return scheme.primary.withValues(alpha: 0.12);
          }
          return null;
        }),
      ),
      child: Switch(
        value: value,
        onChanged: onChanged,
        // The parent row/SizedBox owns the target; the switch itself keeps its
        // standard geometry so the thumb travel is unchanged.
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
    );

    return SizedBox(
      height: minTouchTarget,
      child: semanticLabel == null
          ? control
          : MergeSemantics(
              child: Semantics(
                toggled: value,
                enabled: enabled,
                label: semanticLabel,
                child: control,
              ),
            ),
    );
  }
}
