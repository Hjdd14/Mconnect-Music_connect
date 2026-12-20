import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/motion_scheme.dart';
import 'package:mconnect/core/motion/app_page_transition.dart';

/// Guards the regression that made every page change a hard cut:
///
/// * the route controller is created by the framework with
///   AnimationBehavior.normal, which jumps to the end when the platform reports
///   "animations off". AppMotionPage overrides createAnimationController with
///   AnimationBehavior.preserve.
/// * popping must animate too — only the incoming page used to be animated.
String _source(String path) => File(path).readAsStringSync();

void main() {
  test('router uses AppMotionPage and never reads the raw OS flag', () {
    final router = _source('lib/core/router/app_router.dart');
    expect(router.contains('CustomTransitionPage'), isFalse);
    expect(router, contains('AppMotionPage'));
    expect(router.contains('MediaQuery.disableAnimationsOf(context)'), isFalse);
    expect(router, contains('prefersReducedMotion(context)'));
  });

  test('the route controller preserves its animation behaviour', () {
    final motion = _source('lib/core/motion/app_page_transition.dart');
    expect(motion, contains('AnimationBehavior.preserve'));
    expect(motion.contains('MCONNECT_SLOW_TRANSITIONS'), isFalse);
  });

  testWidgets('push and pop both animate with OS animations disabled', (
    tester,
  ) async {
    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            hostContext = context;
            return const Scaffold(body: Text('home'));
          },
        ),
      ),
    );
    await tester.pump();

    final route = AppMotionPage<void>(
      key: const ValueKey('pushed'),
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      transitionsBuilder: (context, animation, secondary, child) =>
          buildAppPageTransition(
            animation: animation,
            secondaryAnimation: secondary,
            reduceMotion: false,
            scheme: MotionScheme.forStyle(DesignStyle.flat),
            child: child,
          ),
      child: const ColoredBox(
        key: ValueKey('pushed-page'),
        color: Color(0xFF000000),
        child: SizedBox.expand(),
      ),
    ).createRoute(hostContext);
    Navigator.of(hostContext).push(route);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    double slideDx() => tester
        .widget<SlideTransition>(
          find.ancestor(
            of: find.byKey(const ValueKey('pushed-page')),
            matching: find.byType(SlideTransition),
          ),
        )
        .position
        .value
        .dx;
    expect(slideDx(), greaterThan(0), reason: '推入 80ms 后应仍有偏移');

    await tester.pump(const Duration(milliseconds: 400));
    expect(slideDx(), closeTo(0, 1e-6));

    Navigator.of(hostContext).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(slideDx(), greaterThan(0), reason: '返回 80ms 后也应仍在滑出');

    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('pushed-page')), findsNothing);
  });
}
