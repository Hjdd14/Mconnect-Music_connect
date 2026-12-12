import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/motion_scheme.dart';
import 'package:mconnect/core/motion/app_page_transition.dart';

/// Guards the two ways "there is no page animation" came back after the
/// redesign:
///
/// * the router read the OS flag directly, so a device with the animator scale
///   at zero got a hard cut no matter what the user chose in settings;
/// * the route's own AnimationController jumps to the end under that flag, so
///   the transition now owns a controller with AnimationBehavior.preserve.
///
/// The router is asserted at the source level: booting it constructs the player
/// (and Hive), which would make this a flaky integration test.
void main() {
  final routerSource = File('lib/core/router/app_router.dart').readAsStringSync();

  test('the router honours the user preference, not the raw OS flag', () {
    expect(routerSource, contains('prefersReducedMotion(context)'));
    expect(
      routerSource.contains('MediaQuery.disableAnimationsOf(context)'),
      isFalse,
      reason: '路由不应直接读系统开关（会让"完整动画"失效）',
    );
  });

  test('the transition preserves its animation behaviour', () {
    // The literal is what makes the OS flag unable to collapse the transition.
    final source =
        File('lib/core/motion/app_page_transition.dart').readAsStringSync();
    expect(source, contains('AnimationBehavior.preserve'));
    // Ship builds must not carry the diagnostic switch that multiplied every
    // transition by ten.
    expect(source.contains('MCONNECT_SLOW_TRANSITIONS'), isFalse);
  });

  testWidgets('the transition moves in the first frames', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: buildAppPageTransition(
          animation: const AlwaysStoppedAnimation<double>(1),
          secondaryAnimation: const AlwaysStoppedAnimation<double>(0),
          reduceMotion: false,
          scheme: MotionScheme.forStyle(DesignStyle.glass),
          child: const SizedBox(width: 10, height: 10),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      tester
          .widget<FractionalTranslation>(find.byType(FractionalTranslation))
          .translation
          .dx,
      greaterThan(0),
    );
  });
}
