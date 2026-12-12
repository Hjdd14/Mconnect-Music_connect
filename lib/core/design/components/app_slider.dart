import 'package:flutter/material.dart';

import '../design_tokens.dart';

/// The redesign's slider.
///
/// ## Why this widget exists
///
/// Every page called `Slider` directly, so the app had three track heights
/// (2/3/4), two thumb sizes and no consistent 48 dp row height. This wrapper
/// keeps [Slider]'s gesture handling, semantics and value-indicator behaviour
/// untouched and only applies the shared skin.
///
/// ## What differs between the two styles
///
/// * flat — the inactive track is the [DesignTokens.hairline] stroke colour, i.e.
///   a thin line on an opaque page.
/// * glass — the same structure, but the 48 dp row guarantees the control has a
///   real target on a translucent layer where the track itself is only a few
///   pixels tall.
///
/// ## Invariants
///
/// * **Never re-implements the gesture**: the child is a real [Slider], so drag,
///   tap-to-seek, keyboard arrows and screen-reader increase/decrease all keep
///   working, including the platform's own value indicator.
/// * The row is 48 dp tall even though the track is 4 dp.
class AppSlider extends StatelessWidget {
  const AppSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.onChangeStart,
    this.onChangeEnd,
    this.semanticFormatterCallback,
  });

  static const double minTouchTarget = 48;
  static const double trackHeight = 4;
  static const double thumbRadius = 9;
  static const double overlayRadius = 18;

  final double value;
  final ValueChanged<double>? onChanged;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final String Function(double)? semanticFormatterCallback;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    final enabled = onChanged != null;

    return SizedBox(
      height: minTouchTarget,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: trackHeight,
          activeTrackColor: scheme.primary,
          inactiveTrackColor: tokens.hairline,
          disabledActiveTrackColor: scheme.onSurface.withValues(alpha: 0.38),
          disabledInactiveTrackColor: tokens.hairline.withValues(alpha: 0.38),
          thumbColor: scheme.primary,
          disabledThumbColor: scheme.onSurface.withValues(alpha: 0.38),
          overlayColor: scheme.primary.withValues(alpha: 0.12),
          thumbShape: RoundSliderThumbShape(
            enabledThumbRadius: thumbRadius,
            disabledThumbRadius: thumbRadius,
          ),
          overlayShape: RoundSliderOverlayShape(overlayRadius: overlayRadius),
          trackShape: const RoundedRectSliderTrackShape(),
          showValueIndicator: ShowValueIndicator.onlyForDiscrete,
        ),
        child: Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: label,
          onChanged: onChanged,
          onChangeStart: onChangeStart,
          onChangeEnd: onChangeEnd,
          semanticFormatterCallback: semanticFormatterCallback,
          // The height is owned by the SizedBox above; letting the Slider also
          // claim a minimum would double the row height.
          allowedInteraction: enabled
              ? SliderInteraction.tapAndSlide
              : SliderInteraction.tapOnly,
        ),
      ),
    );
  }
}
