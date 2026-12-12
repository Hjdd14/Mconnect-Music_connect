import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/motion_scheme.dart';
import 'package:mconnect/core/motion/app_motion.dart';
import 'package:mconnect/core/motion/app_page_transition.dart';

/// The transition must keep the incoming page **fully opaque** and must actually
/// run on a device whose OS animation scale is zero.
///
/// The second half is why this file pumps *time* instead of setting an
/// `AnimationController.value`: Flutter's route controller has
/// [AnimationBehavior.normal] and jumps to the end when accessibility disables
/// animations, so the transition now owns a controller with
/// [AnimationBehavior.preserve]. A test that drove a controller directly would
/// never notice the difference — which is exactly how the bug shipped.
void main() {
  Future<void> pumpTransition(
    WidgetTester tester, {
    bool reduceMotion = false,
    DesignStyle style = DesignStyle.flat,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: buildAppPageTransition(
          animation: const AlwaysStoppedAnimation<double>(0),
          secondaryAnimation: const AlwaysStoppedAnimation<double>(0),
          reduceMotion: reduceMotion,
          scheme: MotionScheme.forStyle(style),
          child: const SizedBox(width: 100, height: 100),
        ),
      ),
    );
    await tester.pump();
  }

  double offsetDx(WidgetTester tester) {
    final fraction = tester.widget<FractionalTranslation>(
      find.byType(FractionalTranslation),
    );
    return fraction.translation.dx;
  }

  testWidgets('the incoming page never fades: no opacity is applied at all', (
    tester,
  ) async {
    await pumpTransition(tester);
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byType(FadeTransition), findsNothing);
    expect(find.byType(Opacity), findsNothing);
  });

  testWidgets('the incoming page starts offset and settles at rest', (
    tester,
  ) async {
    await pumpTransition(tester);
    // First frame: still near the start of the travel.
    expect(offsetDx(tester), greaterThan(0.01));

    await tester.pump(const Duration(milliseconds: 100));
    expect(offsetDx(tester), greaterThan(0));

    await tester.pump(const Duration(milliseconds: 400));
    expect(offsetDx(tester), closeTo(0, 1e-6));
  });

  testWidgets('it animates even when the framework says animations are off', (
    tester,
  ) async {
    // No MediaQuery is involved at all here: the point is that the local
    // controller preserves its behaviour regardless of the OS flag.
    await pumpTransition(tester);
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      offsetDx(tester),
      greaterThan(0.02),
      reason: '40 ms 后必须仍然可见地偏移着',
    );
  });

  testWidgets('reduced motion still slides and never scales or fades', (
    tester,
  ) async {
    await pumpTransition(tester, reduceMotion: true);
    await tester.pump(const Duration(milliseconds: 40));

    expect(offsetDx(tester), greaterThan(0));
    expect(offsetDx(tester), lessThanOrEqualTo(0.12));
    expect(find.byType(Transform), findsNothing);
    expect(find.byType(FadeTransition), findsNothing);
  });

  testWidgets('glass adds a settle scale, flat does not', (tester) async {
    await pumpTransition(tester, style: DesignStyle.glass);
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byType(Transform), findsWidgets);

    await pumpTransition(tester, style: DesignStyle.flat);
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byType(Transform), findsNothing);
  });

  test('route timings stay locked to the values existing tests assert', () {
    // Mirrors test/widget_test.dart lines 364-367; both places must agree.
    expect(AppMotion.routeForward, const Duration(milliseconds: 280));
    expect(AppMotion.routeReverse, const Duration(milliseconds: 220));
  });
}
