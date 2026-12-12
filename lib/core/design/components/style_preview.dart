import 'package:flutter/material.dart';

import '../design_style.dart';
import '../design_tokens.dart';

/// A selectable card that *previews* one [DesignStyle] instead of only naming it.
///
/// The old control was two `ListTile`s whose text said "扁平化" / "液态玻璃" and
/// nothing else: the user had to apply a style, leave the page and come back to
/// judge the result. This card draws a 96 × 64 miniature of the app chrome —
/// a navigation capsule, one song row and one button — in the style it sells,
/// so the choice can be made without switching.
///
/// ## Why the preview is painted, not materialised
///
/// The miniature is an *illustration*, so it paints the tint and the rim
/// directly instead of mounting the app's glass surface widget:
///
/// * the settings page must not spend backdrop budget (the whole app allows two
///   blurred layers, and a settings page is not where the third one belongs),
/// * a 96 × 64 sample of a 12 dp blur is invisible anyway — what reads at this
///   size is the translucency and the rim, not the blur, and
/// * a painted sample looks identical on Windows, in widget tests and on a
///   device that degrades glass to opaque, which is what a *preview* has to do:
///   show the style even where it currently cannot run.
///
/// The miniature therefore paints a colourful backdrop underneath the tint, so
/// the glass card's transparency is visible against something, and strokes its
/// own 1 dp rim.
///
/// ## Selection feedback
///
/// The check badge and the card surface both cross-fade over
/// [crossFade] (200 ms), the same duration `MaterialApp`'s own `AnimatedTheme`
/// uses for the rest of the app — so the badge and the page's new tokens settle
/// together instead of the badge snapping while everything else fades.
class StylePreviewCard extends StatelessWidget {
  const StylePreviewCard({
    super.key,
    required this.style,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  /// The style this card depicts and applies.
  final DesignStyle style;

  /// Localised style name (「扁平化」/「液态玻璃」).
  final String title;

  /// Localised one-line explanation of what the style does.
  final String description;

  final bool selected;
  final VoidCallback onTap;

  /// Size of the miniature interface drawn inside the card.
  static const double previewWidth = 96;
  static const double previewHeight = 64;

  /// Cross-fade used for the selection feedback.
  static const Duration crossFade = Duration(milliseconds: 200);

  /// Tappable card. Tests locate a card (and tap it) through this key.
  static Key keyFor(DesignStyle style) => Key('style-preview-${style.name}');

  /// The selected badge; absent (findsNothing) when the card is unselected.
  static Key checkKeyFor(DesignStyle style) =>
      Key('style-preview-check-${style.name}');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // The card's own chrome follows the style it depicts (the glass card has
    // the larger glass radius), which is part of what the card is teaching.
    final tokens = _tokensFor(theme, style);
    final radius = BorderRadius.circular(tokens.cardRadius);

    // One semantics node per card: MergeSemantics folds the two texts, the
    // badge and the InkWell's own button/tap action into a single focusable
    // node, and this Semantics adds the one property InkWell cannot express
    // (whether the card is the current choice). Without the merge a screen
    // reader would walk the title and the description as separate stops.
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: keyFor(style),
            onTap: onTap,
            borderRadius: radius,
            focusColor: scheme.primary.withValues(alpha: 0.14),
            hoverColor: scheme.primary.withValues(alpha: 0.06),
            child: AnimatedContainer(
              duration: crossFade,
              curve: tokens.standardCurve,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: selected
                    ? scheme.primary.withValues(alpha: 0.07)
                    : Colors.transparent,
                borderRadius: radius,
                border: Border.all(
                  color: selected ? scheme.primary : tokens.hairline,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MiniInterface(style: style),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            // w700, not w600: the CJK faces this app ships with
                            // only have w400/w700, and a w600 request is either
                            // synthesised or snapped to bold (see DesktopText).
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      AnimatedSwitcher(
                        duration: crossFade,
                        switchInCurve: Curves.easeOut,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, animation) =>
                            FadeTransition(opacity: animation, child: child),
                        child: selected
                            ? Icon(
                                Icons.check_circle,
                                key: checkKeyFor(style),
                                size: 16,
                                color: scheme.primary,
                              )
                            : SizedBox(
                                // Same footprint so the row does not jump when the
                                // badge fades in.
                                key: Key(
                                  'style-preview-check-empty-${style.name}',
                                ),
                                width: 16,
                                height: 16,
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.25,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The 96 × 64 miniature: navigation capsule + one song row + one button.
///
/// Everything is positioned, so the drawing is identical at every text scale —
/// it is an illustration, not a layout that has to reflow.
class _MiniInterface extends StatelessWidget {
  const _MiniInterface({required this.style});

  final DesignStyle style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Render the *depicted* style's tokens rather than the ambient ones: the
    // flat card must still look flat while the app is in glass mode (and the
    // glass card must still look like glass while the app is flat).
    final tokens = _tokensFor(theme, style);
    return Theme(
      data: theme.copyWith(extensions: <ThemeExtension<dynamic>>[tokens]),
      child: SizedBox(
        width: StylePreviewCard.previewWidth,
        height: StylePreviewCard.previewHeight,
        child: Builder(builder: (context) => _buildSample(context, tokens)),
      ),
    );
  }

  Widget _buildSample(BuildContext context, DesignTokens tokens) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(tokens.cardRadius * 0.5);
    final isGlass = style == DesignStyle.glass;

    // Flat: an opaque plate with a hairline. Glass: a translucent tint with its
    // rim, over the backdrop above — so the sample reads as a pane rather than
    // a rectangle of flat colour.
    final Widget plate = DecoratedBox(
      decoration: BoxDecoration(
        color: isGlass ? tokens.glassTint : tokens.raised,
        borderRadius: radius,
        border: Border.all(color: isGlass ? tokens.glassRim : tokens.hairline),
      ),
      child: const SizedBox.expand(),
    );

    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    scheme.primary.withValues(alpha: isGlass ? 0.55 : 1),
                    scheme.tertiary.withValues(alpha: isGlass ? 0.5 : 1),
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(child: plate),
          _songRow(scheme),
          _button(scheme, tokens),
          _navCapsule(scheme, tokens),
        ],
      ),
    );
  }

  Widget _songRow(ColorScheme scheme) {
    return Positioned(
      left: 6,
      top: 6,
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 3),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _bar(scheme, width: 26, height: 3, alpha: 0.55),
              const SizedBox(height: 2),
              _bar(scheme, width: 16, height: 2, alpha: 0.3),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bar(
    ColorScheme scheme, {
    required double width,
    required double height,
    required double alpha,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: alpha),
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );
  }

  Widget _button(ColorScheme scheme, DesignTokens tokens) {
    return Positioned(
      right: 6,
      top: 7,
      child: Container(
        width: 20,
        height: 9,
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
        ),
      ),
    );
  }

  Widget _navCapsule(ColorScheme scheme, DesignTokens tokens) {
    return Positioned(
      left: 9,
      right: 9,
      bottom: 5,
      height: 12,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.overlay,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
          border: Border.all(color: tokens.hairline),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: <Widget>[
            for (var i = 0; i < 4; i++)
              Container(
                width: 3,
                height: 3,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == 0
                      ? scheme.primary
                      : scheme.onSurfaceVariant.withValues(alpha: 0.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Side-by-side (wide) or stacked (narrow) pair of [StylePreviewCard]s.
///
/// Stacking is a width decision, not a platform one: two cards plus their gap
/// need ~360 logical px, and a 2.0 text scale consumes that budget on a phone.
class StylePreviewPicker extends StatelessWidget {
  const StylePreviewPicker({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.flatTitle,
    required this.flatDescription,
    required this.glassTitle,
    required this.glassDescription,
    this.stackBelow = 360,
  });

  final DesignStyle selected;
  final ValueChanged<DesignStyle> onSelected;

  final String flatTitle;
  final String flatDescription;
  final String glassTitle;
  final String glassDescription;

  /// Width below which the cards stack instead of sitting side by side.
  final double stackBelow;

  @override
  Widget build(BuildContext context) {
    final flat = StylePreviewCard(
      style: DesignStyle.flat,
      title: flatTitle,
      description: flatDescription,
      selected: selected == DesignStyle.flat,
      onTap: () => onSelected(DesignStyle.flat),
    );
    final glass = StylePreviewCard(
      style: DesignStyle.glass,
      title: glassTitle,
      description: glassDescription,
      selected: selected == DesignStyle.glass,
      onTap: () => onSelected(DesignStyle.glass),
    );

    // A 2.0 text scale eats the same horizontal budget as a narrow window, and
    // two cards side by side would ellipsise both titles to one character.
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < stackBelow || textScale > 1.3) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[flat, const SizedBox(height: 8), glass],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: flat),
              const SizedBox(width: 12),
              Expanded(child: glass),
            ],
          ),
        );
      },
    );
  }
}

/// The token bundle for [style], independent of the app's current style.
DesignTokens _tokensFor(ThemeData theme, DesignStyle style) =>
    style == DesignStyle.glass
    ? DesignTokens.glass(theme.colorScheme)
    : DesignTokens.flat(theme.colorScheme);
