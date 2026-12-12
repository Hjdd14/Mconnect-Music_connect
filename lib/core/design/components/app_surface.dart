import 'package:flutter/material.dart';

import '../design_tokens.dart';
import '../glass_surface.dart';

/// Which object a [AppSurface] is standing in for.
///
/// The three roles exist because a card, a page-level panel and a bottom sheet
/// are *different kinds of layer* even though all three are "a rounded box":
///
/// * [card] — a compact object stacked in a list. It sits **on** the page, so it
///   is the only role that gets the raised fill.
/// * [panel] — a page-level block (a grouped section, an error plate). It uses
///   the page surface, so a stack of panels does not read as a stack of cards.
/// * [sheet] — content anchored to the bottom edge. It uses the overlay fill
///   because it can sit above a scrim and must stay legible there.
enum AppSurfaceRole { card, panel, sheet }

/// The redesign's single rounded surface.
///
/// ## Why this widget exists
///
/// Before the redesign every page built its own `Container(decoration: …)`: the
/// same "card" was 16/12/8 dp, filled with `surface`, `surfaceContainerLow`,
/// `surfaceContainerHighest` or a hand-mixed alpha, with or without a border,
/// with three different shadows. [AppSurface] is the one place that answers
/// "what does a rounded box look like in this style".
///
/// ## What differs between the two styles
///
/// * flat — an **opaque** fill ([DesignTokens.raised] / [DesignTokens.surface] /
///   [DesignTokens.overlay]) with a [DesignTokens.hairline] border and the small
///   [DefaultShadow] preset.
/// * glass — the same roles, but the fill is translucent and the box is backed by
///   [GlassSurface] (blur + tint), with a [DesignTokens.glassRim] 1 dp rim and the
///   deeper glass shadow. The rim is drawn **outside** the blur clip, so it is
///   still visible when [GlassSurface] degrades to a tinted fill (budget spent,
///   reduce-motion, or a platform without shader support) — a degraded surface
///   must not lose its outline and become an unidentifiable smudge.
///
/// ## Invariants (do not trade these for looks)
///
/// * The box never sets its own size: layout belongs to the caller.
/// * The inner [Material] is transparent and only exists so a caller's [InkWell]
///   paints its splash **on this surface** instead of on the page behind it.
/// * No radius here is a literal: card/panel/sheet map onto
///   [DesignTokens.cardRadius] / [DesignTokens.sheetRadius], and [radius] is an
///   override for the one-off cases (dialog, sheet header).
/// * Children are clipped to the same radius, so a cover image can never square
///   off a rounded corner.
class AppSurface extends StatelessWidget {
  const AppSurface({
    super.key,
    this.role = AppSurfaceRole.card,
    this.child,
    this.padding = defaultPadding,
    this.radius,
    this.tint,
    this.shadows,
    this.blurredKey,
    this.blur = true,
  });

  /// The padding a card/panel uses when the caller does not say otherwise.
  ///
  /// Kept as a named constant rather than an inline `EdgeInsets.all(16)` so the
  /// one place that answers "how tight is a surface" is greppable.
  static const EdgeInsets defaultPadding = EdgeInsets.all(16);

  /// Test seam: the flat branch's decorated container.
  ///
  /// The glass branch deliberately does **not** build this node — that absence is
  /// what the style test asserts (a glass surface must go through
  /// [GlassSurface], otherwise the backdrop budget is unenforceable).
  static const Key flatDecorationKey = ValueKey<String>('app-surface-flat');

  final AppSurfaceRole role;
  final Widget? child;
  final EdgeInsetsGeometry padding;

  /// Overrides the role's radius. Used by the dialog ([DesignTokens.dialogRadius])
  /// and by sheets that need their own top radius.
  final double? radius;

  /// Overrides the role's fill. Used when a surface must sit on a tonal plate.
  final Color? tint;

  /// Overrides the shadow preset. Pass `const <BoxShadow>[]` for a flat layer
  /// that is already inside another raised surface.
  final List<BoxShadow>? shadows;

  /// Forwarded to [GlassSurface] so a test can find the blurred branch.
  final Key? blurredKey;

  /// Whether a *glass* surface may spend a backdrop slot.
  ///
  /// Leave it true for the one or two functional layers a screen owns. **Pass
  /// false for a list of cards**: the app-wide budget is two blurred surfaces
  /// ([GlassSurface.maxBackdrops]), so a page that mounts twenty cards would
  /// blur the first two and tint the other eighteen — the cards would visibly
  /// disagree with each other. With `blur: false` every card gets the same
  /// translucent tinted plate, and the budget stays available for the navigation
  /// capsule and the player.
  final bool blur;

  double _resolvedRadius(DesignTokens tokens) {
    final explicit = radius;
    if (explicit != null) return explicit;
    return switch (role) {
      AppSurfaceRole.card => tokens.cardRadius,
      AppSurfaceRole.panel || AppSurfaceRole.sheet => tokens.sheetRadius,
    };
  }

  Color _resolvedFill(DesignTokens tokens) {
    final explicit = tint;
    if (explicit != null) return explicit;
    return switch (role) {
      AppSurfaceRole.card => tokens.raised,
      // `tokens.surface` is deliberately opaque in both token sets (it is the
      // page plate). A glass *panel* must still be a translucent layer, so it
      // takes the tint instead — otherwise "glass" would render an opaque plate
      // in the middle of a translucent page.
      AppSurfaceRole.panel => tokens.glass ? tokens.glassTint : tokens.surface,
      AppSurfaceRole.sheet => tokens.overlay,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    final shape = BorderRadius.circular(_resolvedRadius(tokens));
    final fill = _resolvedFill(tokens);
    final shadow = shadows ?? DefaultShadow.forStyle(tokens);

    // The transparent Material is the ink plane: a caller's InkWell needs a
    // Material ancestor to paint on, and it must be *inside* the surface so the
    // splash is clipped by the same radius.
    Widget body = Padding(padding: padding, child: child);
    body = Material(
      type: MaterialType.transparency,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: body,
    );
    body = ClipRRect(borderRadius: shape, child: body);

    if (!tokens.glass) {
      return Container(
        key: flatDecorationKey,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: shape,
          border: Border.all(color: tokens.hairline),
          boxShadow: shadow,
        ),
        child: body,
      );
    }

    // The rim is a **foreground** decoration on purpose: a `DecoratedBox`
    // border is painted before the child, and the child is the glass fill itself
    // (semi-transparent), so a background border would be tinted over and read as
    // a muddy edge. Painting it on top also keeps it visible when `GlassSurface`
    // degrades to a plain tint (budget spent / reduce motion / no shader).
    return Container(
      decoration: BoxDecoration(borderRadius: shape, boxShadow: shadow),
      foregroundDecoration: BoxDecoration(
        borderRadius: shape,
        border: Border.all(color: tokens.glassRim, width: tokens.rimWidth),
      ),
      child: GlassSurface(
        borderRadius: shape,
        tint: fill,
        // The rim is painted above, outside the blur clip, so it survives the
        // degraded (non-blurred) path. Letting GlassSurface draw it too would put
        // two concentric 1 dp lines on screen whenever blur *is* active.
        rim: false,
        shadows: const <BoxShadow>[],
        blurredKey: blurredKey,
        // `null` keeps GlassSurface's own auto-decision (style + reduce-motion +
        // shader support); `false` forces the tinted, non-blurred path.
        blurOverride: blur ? null : false,
        child: body,
      ),
    );
  }
}
