import 'dart:async';

import 'package:flutter/widgets.dart';

import '../design/motion_scheme.dart';

/// Broadcasts "the user tapped the tab they are already on" to that tab's page.
///
/// ## Why a scope and not a callback prop
///
/// The tab bar lives in `home_screen.dart` and the pages are built by factories
/// that know nothing about the bar. Threading a `VoidCallback onRetap` through
/// four page constructors would touch every page and every test that builds one;
/// an [InheritedNotifier] lets *only the pages that care* subscribe, and keeps
/// the pages constructible on their own (a page pumped without the scope simply
/// never scrolls to top — see [tickOf] returning 0).
///
/// ## Why a tick instead of a boolean
///
/// "Scroll to top" is an **event**, not a state: two consecutive re-taps must both
/// scroll. A boolean would have to be reset by the listener, which is exactly the
/// kind of handshake that breaks when two pages listen at once. An incrementing
/// counter is idempotent to read and monotonic to compare.
///
/// ## The contract for a page
///
/// 1. mix in [TabScrollToTopListener] (or read [tickOf] in
///    `didChangeDependencies` and compare);
/// 2. make sure the page's scrollable shares the [PrimaryScrollController] the
///    host provides for that tab (either by having no controller of its own, or
///    by passing that controller in, which `AppScrollbar` now supports).
class TabScrollToTopScope extends InheritedNotifier<ValueNotifier<int>> {
  const TabScrollToTopScope({
    super.key,
    required ValueNotifier<int> tick,
    required super.child,
  }) : super(notifier: tick);

  /// Current tick. Reading it here subscribes the caller to future re-taps.
  ///
  /// Returns 0 when no scope is above [context], so a page pumped standalone
  /// (widget tests, previews) behaves exactly as before.
  static int tickOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<TabScrollToTopScope>();
    return scope?.notifier?.value ?? 0;
  }
}

/// Scrolls the page's [PrimaryScrollController] back to the top when the tab bar
/// reports a re-tap.
///
/// The mixin owns two details every page would otherwise get wrong:
/// * the first `didChangeDependencies` (tick 0) must **not** scroll — the page is
///   freshly built, and an animation to 0 there would be visible;
/// * the scroll runs in a post-frame callback, because the notification can
///   arrive while the page is rebuilding (the tab bar rebuilds in the same frame).
mixin TabScrollToTopListener<T extends StatefulWidget> on State<T> {
  int _lastTick = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tick = TabScrollToTopScope.tickOf(context);
    if (tick == _lastTick) return;
    _lastTick = tick;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = PrimaryScrollController.maybeOf(context);
      if (controller == null || !controller.hasClients) return;
      final motion = MotionScheme.of(context);
      unawaited(
        controller.animateTo(
          0,
          duration: motion.tabSwitch,
          curve: motion.curve,
        ),
      );
    });
  }
}
