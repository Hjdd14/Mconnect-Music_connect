import 'package:flutter/material.dart';

import '../design/design_tokens.dart';
import '../design/glass_surface.dart' show DefaultShadow;

class DesktopPageSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const DesktopPageSurface({super.key, required this.child, this.padding});

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    // Radius, fill, stroke and shadow all come from the token bundle, so this
    // plate follows the style switch instead of holding the pre-redesign
    // 20 dp / 0.82 alpha pair. Glass keeps it translucent but **does not blur**:
    // it is a content layer, and the two backdrops the app allows belong to the
    // navigation capsule and the mini player.
    //
    // Deliberately a `DecoratedBox` and not `AppSurface`: `AppSurface` clips its
    // child to the radius, and this child is the nested Navigator — a clip here
    // would also clip popup menus and dialogs rendered in that navigator's
    // overlay. The rounded decoration alone is enough for the transparent
    // desktop pages; legacy pages that paint an opaque square corner are a
    // Phase-2 migration item, not a reason to break popups.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.glass ? tokens.glassTint : tokens.surface,
        borderRadius: BorderRadius.circular(tokens.sheetRadius),
        border: Border.all(
          color: tokens.glass ? tokens.glassRim : tokens.hairline,
          width: tokens.glass ? tokens.rimWidth : 1,
        ),
        boxShadow: DefaultShadow.forStyle(tokens),
      ),
      child: RepaintBoundary(
        child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
      ),
    );
  }
}
