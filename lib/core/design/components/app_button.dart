import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_text.dart';
import '../design_tokens.dart';

/// The four button weights the redesign ships.
///
/// The set is closed on purpose: a page that needs "some other button" is a page
/// that has not decided what the action *means*. Filled = the one primary action
/// on a screen; tonal = a secondary action that still carries weight; outline =
/// an action next to a filled one that must not compete; ghost = a low-priority
/// or dismissive action (cancel, "not now").
enum AppButtonVariant { filled, tonal, outline, ghost }

/// The redesign's button.
///
/// ## Why this widget exists
///
/// The app used `FilledButton` / `OutlinedButton` / `TextButton` /
/// `ElevatedButton` interchangeably, at four different heights (32/36/40/44) and
/// radii (8/12/16), with no shared pressed state. [AppButton] pins the shape, the
/// height and the feedback in one place while keeping the semantics of a button
/// (label + icon are one announcement, 48 dp hit target, keyboard activation).
///
/// ## What differs between the two styles
///
/// * flat — the fill is the scheme's own container colour, opaque, with the
///   outline variant drawing a [DesignTokens.hairline] border.
/// * glass — the *shape* changes (the radius comes from [DesignTokens.tileRadius],
///   which is larger in glass) and the outline variant uses
///   [DesignTokens.glassRim], while the fill stays **opaque on purpose**. A
///   translucent button would make its label contrast depend on the wallpaper,
///   and controls are not layers: the blur budget belongs to navigation, bars and
///   sheets, not to every button on screen.
///
/// ## Invariants
///
/// * 44 dp visual height, **48 dp hit target** — the extra 2 dp top and bottom are
///   the touch slop, so the button looks compact without being hard to press.
/// * Press/hover/focus overlays are derived from the *foreground* colour, so the
///   feedback is visible on every variant without a second colour table.
/// * Keyboard focus is a real focus ring (painted outside the fill) plus
///   Enter/Space activation, because a keyboard or TV-remote user has no pointer.
/// * Disabled is a colour change only; the layout does not move.
class AppButton extends StatefulWidget {
  const AppButton({
    super.key,
    required this.label,
    this.onPressed,
    this.variant = AppButtonVariant.filled,
    this.icon,
    this.expand = false,
    this.autofocus = false,
    this.focusNode,
    this.foreground,
    this.semanticLabel,
  });

  /// Visual height of the painted button (the hit target is [minTouchTarget]).
  static const double visualHeight = 44;

  /// Minimum touch target: Material's interactive-dimension rule.
  static const double minTouchTarget = 48;

  /// Width of the focus ring drawn outside the fill.
  static const double focusRingWidth = 2;

  static const double _horizontalPadding = 18;
  static const double _iconSize = 18;
  static const double _iconGap = 8;

  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final IconData? icon;

  /// Stretch to the parent's width. The visual fill then spans it too.
  final bool expand;

  final bool autofocus;
  final FocusNode? focusNode;

  /// Overrides the foreground colour. The one current use is a destructive
  /// dialog action, which keeps its variant but takes the theme's error colour.
  final Color? foreground;

  /// Overrides the announced label (defaults to [label]).
  final String? semanticLabel;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  bool _focused = false;

  bool get _enabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    final radius = BorderRadius.circular(tokens.tileRadius);
    final colors = _resolveColors(scheme, tokens);

    final overlay = WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.pressed)) {
        return colors.foreground.withValues(alpha: 0.14);
      }
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return colors.foreground.withValues(alpha: 0.08);
      }
      return null;
    });

    final fill = AnimatedContainer(
      duration: tokens.fast,
      curve: tokens.standardCurve,
      width: widget.expand ? double.infinity : null,
      height: AppButton.visualHeight,
      padding: const EdgeInsets.symmetric(
        horizontal: AppButton._horizontalPadding,
      ),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: radius,
        border: colors.borderWidth == 0
            ? null
            : Border.all(
                color: colors.border,
                width: colors.borderWidth,
              ),
        boxShadow: _focused
            ? <BoxShadow>[
                BoxShadow(
                  color: colors.foreground.withValues(alpha: 0.55),
                  spreadRadius: AppButton.focusRingWidth,
                  blurRadius: 0,
                ),
              ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.icon != null) ...[
            Icon(
              widget.icon,
              size: AppButton._iconSize,
              color: colors.foreground,
            ),
            const SizedBox(width: AppButton._iconGap),
          ],
          Text(
            widget.label,
            style: AppText.body.copyWith(
              color: colors.foreground,
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );

    final button = SizedBox(
      height: AppButton.minTouchTarget,
      width: widget.expand ? double.infinity : null,
      child: FocusableActionDetector(
        enabled: _enabled,
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onPressed,
            // The FocusableActionDetector above owns focus; a second focus node
            // inside the InkWell would give the button two tab stops.
            canRequestFocus: false,
            borderRadius: radius,
            overlayColor: overlay,
            child: Center(child: fill),
          ),
        ),
      ),
    );

    // `MergeSemantics` + a non-container `Semantics` produces ONE node: the
    // visible label already comes from the Text, so the override is only passed
    // when the caller needs different wording ("删除" vs "删除这首歌"). A second
    // `container: true` node here would make TalkBack announce the button twice.
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: _enabled,
        label: widget.semanticLabel,
        child: button,
      ),
    );
  }

  /// Resolves fill / foreground / border for the variant.
  ///
  /// Disabled colours are Material's own 12 % / 38 % pair so a disabled control
  /// keeps its recognisable "greyed" reading in both styles.
  _ButtonColors _resolveColors(ColorScheme scheme, DesignTokens tokens) {
    if (!_enabled) {
      return _ButtonColors(
        background: scheme.onSurface.withValues(alpha: 0.12),
        foreground: scheme.onSurface.withValues(alpha: 0.38),
      );
    }
    final variant = widget.variant;
    final background = switch (variant) {
      AppButtonVariant.filled => scheme.primary,
      AppButtonVariant.tonal => scheme.secondaryContainer,
      AppButtonVariant.outline || AppButtonVariant.ghost => Colors.transparent,
    };
    final foreground = switch (variant) {
      AppButtonVariant.filled => scheme.onPrimary,
      AppButtonVariant.tonal => scheme.onSecondaryContainer,
      AppButtonVariant.outline || AppButtonVariant.ghost => scheme.primary,
    };
    final border = variant == AppButtonVariant.outline
        ? (tokens.glass ? tokens.glassRim : tokens.hairline)
        : Colors.transparent;
    final borderWidth = switch (variant) {
      AppButtonVariant.outline => tokens.glass ? tokens.rimWidth : 1.0,
      _ => 0.0,
    };
    return _ButtonColors(
      background: background,
      foreground: widget.foreground ?? foreground,
      border: border,
      borderWidth: borderWidth,
    );
  }
}

class _ButtonColors {
  const _ButtonColors({
    required this.background,
    required this.foreground,
    this.border = Colors.transparent,
    this.borderWidth = 0,
  });

  final Color background;
  final Color foreground;
  final Color border;
  final double borderWidth;
}
