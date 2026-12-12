import 'dart:ui';

import 'package:flutter/material.dart';

import 'design_style.dart';
import 'design_tokens.dart';

/// A functional-layer glass surface.
///
/// ## Why this widget exists
///
/// Before the 2026-12-11 redesign, every glass surface hand-rolled its own
/// `ClipRRect + BackdropFilter` with its own sigma, tint alpha and shadow, so
/// the mini player, the nav capsule and the player page each looked slightly
/// different and nobody could answer "how many backdrops are on screen".
///
/// This widget owns the three rules that keep glass usable:
///
/// 1. **Budget** — at most [maxBackdrops] blurred surfaces are mounted at once;
///    later ones quietly fall back to a tinted fill (no blur). Impeller has to
///    sample the whole backdrop per surface, so three or four of them is where
///    low-end Android starts dropping frames.
/// 2. **Degradation** — flat style, "reduce motion", a platform without shader
///    support (Windows takes the opaque path on purpose) and the budget being
///    exhausted all produce the *same* opaque/tinted look, so a screenshot can
///    never show a half-applied material.
/// 3. **Containment** — the blur is always clipped to [borderRadius] (an
///    unclipped `BackdropFilter` filters the whole parent) and the content is
///    wrapped in a `RepaintBoundary`, so a 60 fps child (progress ring, lyrics)
///    does not force the backdrop to be re-sampled every frame.
class GlassSurface extends StatefulWidget {
  final Widget child;
  final BorderRadiusGeometry borderRadius;

  /// Blur radius. Defaults to the token value for the active style.
  final double? sigma;

  /// Fill drawn *inside* the filter. Defaults to the token tint.
  final Color? tint;

  /// 1 dp rim + inner highlight. Defaults to `tokens.rimWidth > 0`.
  final bool? rim;

  /// Shadow under the surface.
  final List<BoxShadow>? shadows;

  /// Test seam: force the blurred path on/off.
  final bool? blurOverride;

  /// Stable key for the blurred branch (tests assert its absence when the
  /// budget or the platform degrades the surface).
  final Key? blurredKey;

  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.sigma,
    this.tint,
    this.rim,
    this.shadows,
    this.blurOverride,
    this.blurredKey,
  });

  /// Hard budget from the redesign plan: the navigation capsule plus one more
  /// surface (mini player, sheet or command bar). Everything else is tinted.
  static const int maxBackdrops = 2;

  /// Number of currently mounted *blurred* surfaces. Public for tests so the
  /// budget can be asserted without inspecting the layer tree.
  static int mountedBlurredSurfaces = 0;

  @visibleForTesting
  static void resetBudgetForTest() => mountedBlurredSurfaces = 0;

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  bool _reserved = false;
  bool _useBlur = false;

  // NOTE (2026-12-11, component suite): no `initState` override.
  //
  // [_resolve] reads `DesignTokens.of(context)` (i.e. `Theme.of`) and
  // `MediaQuery.maybeDisableAnimationsOf`. Calling it from `initState` triggers
  // "dependOnInheritedWidgetOfExactType was called before initState completed"
  // — a real exception in debug/profile, thrown on *every* mount of every glass
  // surface. The framework calls [didChangeDependencies] immediately after
  // `initState` and before the first build, so moving the call there reserves the
  // budget at exactly the same moment without touching inherited widgets too early.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(GlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolve();
  }

  void _resolve() {
    final tokens = DesignTokens.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final requested =
        widget.blurOverride ??
        (tokens.glass && !reduceMotion && _supportsShader);
    if (requested && !_reserved) {
      if (GlassSurface.mountedBlurredSurfaces < GlassSurface.maxBackdrops) {
        GlassSurface.mountedBlurredSurfaces++;
        _reserved = true;
        _useBlur = true;
      } else {
        _useBlur = false;
      }
    } else if (!requested) {
      if (_reserved) {
        GlassSurface.mountedBlurredSurfaces--;
        _reserved = false;
      }
      _useBlur = false;
    }
  }

  /// `ImageFilter.isShaderFilterSupported` is false on the Windows embedder,
  /// which is exactly where the project already renders an opaque fallback.
  static bool get _supportsShader {
    try {
      return ImageFilter.isShaderFilterSupported;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    if (_reserved) {
      GlassSurface.mountedBlurredSurfaces--;
      _reserved = false;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    final radius = widget.borderRadius;
    final tint = widget.tint ?? tokens.glassTint;
    final showRim = widget.rim ?? tokens.rimWidth > 0;

    Widget content = DecoratedBox(
      decoration: BoxDecoration(
        color: tint,
        borderRadius: radius,
        border: showRim && _useBlur
            ? Border.all(color: tokens.glassRim, width: tokens.rimWidth)
            : null,
      ),
      child: widget.child,
    );

    if (_useBlur) {
      content = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          key: widget.blurredKey,
          filter: ImageFilter.blur(
            sigmaX: widget.sigma ?? tokens.backdropSigma,
            sigmaY: widget.sigma ?? tokens.backdropSigma,
            tileMode: TileMode.clamp,
          ),
          child: content,
        ),
      );
    }

    content = RepaintBoundary(child: content);

    final shadows = widget.shadows ?? DefaultShadow.forStyle(tokens);
    if (shadows.isEmpty) return content;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
      child: content,
    );
  }
}

/// Shadow presets shared by the two styles.
abstract final class DefaultShadow {
  DefaultShadow._();

  static List<BoxShadow> forStyle(DesignTokens tokens) {
    if (tokens.glass) {
      return <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.18),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ];
    }
    return const <BoxShadow>[
      BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2)),
    ];
  }
}

/// Small helper so a caller can branch on the active style without importing
/// the provider (widgets stay testable in isolation).
bool isGlassStyle(BuildContext context) => DesignTokens.of(context).glass;

/// Same as [isGlassStyle] but usable where only a [DesignStyle] is available.
bool isGlass(DesignStyle style) => style == DesignStyle.glass;
