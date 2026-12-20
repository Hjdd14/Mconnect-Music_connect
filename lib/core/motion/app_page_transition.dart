import 'package:flutter/widgets.dart';

import '../design/design_style.dart';
import '../design/motion_scheme.dart';

/// Page whose route animation always plays.
///
/// Flutter's [AnimationController] defaults to [AnimationBehavior.preserve], which
/// **jumps straight to the end** when the platform reports that animations
/// should be disabled (Android "Remove animations" / animator duration scale 0).
/// Route controllers are created by the framework, so neither the enter nor the
/// pop animation can be fixed from a transitions builder alone — that is why the
/// incoming page was animated by a local controller while popping still flashed.
///
/// This page creates its own route and overrides [TransitionRoute.createAnimationController]
/// with [AnimationBehavior.preserve]. Both directions now share one controller:
/// pushing slides the new page in, popping slides it back out.
class AppMotionPage<T> extends Page<T> {
  const AppMotionPage({
    super.key,
    required this.child,
    required this.transitionsBuilder,
    required this.transitionDuration,
    required this.reverseTransitionDuration,
    super.name,
    super.arguments,
    super.restorationId,
    this.fullscreenDialog = false,
  });

  final Widget child;
  final Widget Function(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) transitionsBuilder;
  final Duration transitionDuration;
  final Duration reverseTransitionDuration;
  final bool fullscreenDialog;

  @override
  Route<T> createRoute(BuildContext context) => _AppMotionRoute<T>(this);
}

class _AppMotionRoute<T> extends PageRoute<T> {
  _AppMotionRoute(AppMotionPage<T> page) : super(settings: page);

  AppMotionPage<T> get _page => settings as AppMotionPage<T>;

  @override
  Duration get transitionDuration => _page.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _page.reverseTransitionDuration;

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  bool get fullscreenDialog => _page.fullscreenDialog;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  /// The single place that keeps the OS "animations off" flag from turning a
  /// push or a pop into a hard cut.
  @override
  AnimationController createAnimationController() {
    return AnimationController(
      duration: transitionDuration,
      reverseDuration: reverseTransitionDuration,
      debugLabel: _page.name ?? 'AppMotionPage',
      vsync: navigator!,
      animationBehavior: AnimationBehavior.preserve,
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: _page.child,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _page.transitionsBuilder(
    context,
    animation,
    secondaryAnimation,
    child,
  );
}

/// Shared slide transition for the app's routes.
///
/// Driven by the route animation itself (forward on push, reverse on pop) so the
/// exit moves in the opposite direction instead of disappearing. Only the
/// incoming page moves while popping/pushing, and it stays fully opaque for the
/// whole animation — no fade-in, which is what let two pages of text composite
/// over each other in an earlier version.
Widget buildAppPageTransition({
  required Animation<double> animation,
  required Animation<double> secondaryAnimation,
  required Widget child,
  required bool reduceMotion,
  MotionScheme? scheme,
}) {
  final resolved = scheme ?? MotionScheme.forStyle(DesignStyle.flat);
  // Reduce motion keeps a visible slide (a hard cut reads as a flash) and only
  // drops the scale settle.
  final distance = reduceMotion ? 0.10 : resolved.enterSlide;
  final scale = reduceMotion ? 1.0 : resolved.enterScale;
  final curved = animation.drive(
    CurveTween(curve: reduceMotion ? Curves.easeOut : resolved.curve),
  );

  Widget result = SlideTransition(
    position: Tween<Offset>(
      begin: Offset(distance, 0),
      end: Offset.zero,
    ).animate(curved),
    child: child,
  );
  if (scale != 1) {
    result = ScaleTransition(
      scale: Tween<double>(begin: scale, end: 1).animate(curved),
      child: result,
    );
  }
  return result;
}
