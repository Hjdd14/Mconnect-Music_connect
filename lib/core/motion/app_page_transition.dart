import 'package:flutter/widgets.dart';

import '../design/design_style.dart';
import '../design/motion_scheme.dart';

/// Builds the shared secondary-page route transition.
///
/// ## Why this owns its own controller
///
/// The route's own animation is unusable on a device whose "animator duration
/// scale" is 0 (a common vendor/battery default). Flutter's [AnimationController]
/// defaults to [AnimationBehavior.normal], which **jumps straight to the end**
/// when accessibility reports that animations are disabled — and route
/// animations are created by the framework, so their behaviour cannot be
/// changed from here. That is why a 2.8 s transition completed in 8 ms on the
/// emulator while every duration in our code read 2800 ms.
///
/// This widget therefore runs a local controller with
/// [AnimationBehavior.preserve], so the transition always plays. The user's
/// "Motion" setting decides the distance (full vs reduced), and the reduced
/// branch still slides (a hard cut is what reads as a flash).
///
/// ## Masking contract
///
/// Only the incoming page moves; the outgoing page stays exactly where it is.
/// The incoming page is fully opaque for the whole animation — no fade-in, which
/// is what let two pages of text composite over each other in an earlier
/// version. The distance only changes how much of the previous page is visible
/// at the start; it can never make the two translucent.
class AppPageTransition extends StatefulWidget {
  const AppPageTransition({
    super.key,
    required this.child,
    required this.scheme,
    required this.reduceMotion,
  });

  final Widget child;
  final MotionScheme scheme;
  final bool reduceMotion;

  @override
  State<AppPageTransition> createState() => _AppPageTransitionState();
}

class _AppPageTransitionState extends State<AppPageTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curved;

  @override
  void initState() {
    super.initState();
    final base = widget.scheme.forward;
    _controller = AnimationController(
      vsync: this,
      duration: base,
      // The whole point: do not let the OS "remove animations" flag collapse
      // this into an instant swap.
      animationBehavior: AnimationBehavior.preserve,
    );
    _curved = _controller.drive(
      CurveTween(
        curve: widget.reduceMotion ? Curves.easeOut : widget.scheme.curve,
      ),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final distance = widget.reduceMotion ? 0.10 : widget.scheme.enterSlide;
    final scale = widget.reduceMotion ? 1.0 : widget.scheme.enterScale;

    return AnimatedBuilder(
      animation: _curved,
      child: widget.child,
      builder: (context, child) {
        final t = 1 - _curved.value.clamp(0.0, 1.0);
        Widget result = FractionalTranslation(
          translation: Offset(distance * t, 0),
          transformHitTests: true,
          child: child,
        );
        if (scale != 1) {
          result = Transform.scale(
            scale: 1 + (scale - 1) * t,
            child: result,
          );
        }
        return result;
      },
    );
  }
}

/// Kept for call sites and tests: builds the same widget from the old inputs.
///
/// [animation] is accepted for source compatibility but is intentionally not
/// used to drive the entrance (see [AppPageTransition]); the route's controller
/// is the one that collapses on reduced-motion devices.
Widget buildAppPageTransition({
  required Animation<double> animation,
  required Animation<double> secondaryAnimation,
  required Widget child,
  required bool reduceMotion,
  MotionScheme? scheme,
}) {
  return AppPageTransition(
    scheme: scheme ?? MotionScheme.forStyle(DesignStyle.flat),
    reduceMotion: reduceMotion,
    child: child,
  );
}
