import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/motion_scheme.dart';
import 'package:mconnect/core/motion/app_motion.dart';
import 'package:mconnect/core/motion/app_page_transition.dart';

/// The transition must keep the incoming page **fully opaque** and actually run
/// under a device whose OS animation scale is zero.
void main() {
  Widget host(Widget child) =>
      Directionality(textDirection: TextDirection.ltr, child: child);

  Future<AnimationController> controllerOf(
    WidgetTester tester, {
    bool reduceMotion = false,
    DesignStyle style = DesignStyle.flat,
  }) async {
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 300),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      host(
        buildAppPageTransition(
          animation: controller,
          secondaryAnimation: const AlwaysStoppedAnimation<double>(0),
          reduceMotion: reduceMotion,
          scheme: MotionScheme.forStyle(style),
          child: const SizedBox(width: 100, height: 100),
        ),
      ),
    );
    return controller;
  }

  testWidgets('the incoming page never fades: no opacity is applied at all', (
    tester,
  ) async {
    final controller = await controllerOf(tester);
    controller.value = 0.5;
    await tester.pump();
    expect(find.byType(FadeTransition), findsNothing);
    expect(find.byType(Opacity), findsNothing);
  });

  testWidgets('incoming page starts offset and settles at rest', (
    tester,
  ) async {
    final controller = await controllerOf(tester);
    controller.value = 0;
    await tester.pump();
    expect(find.byType(SlideTransition), findsOneWidget);
    expect(
      tester
          .widget<SlideTransition>(find.byType(SlideTransition))
          .position
          .value
          .dx,
      closeTo(0.12, 1e-6),
    );

    controller.value = 1;
    await tester.pump();
    expect(
      tester
          .widget<SlideTransition>(find.byType(SlideTransition))
          .position
          .value
          .dx,
      closeTo(0, 1e-6),
    );
  });

  testWidgets('reduced motion still slides and never scales or fades', (
    tester,
  ) async {
    final controller = await controllerOf(tester, reduceMotion: true);
    controller.value = 0.5;
    await tester.pump();
    final slide = tester.widget<SlideTransition>(find.byType(SlideTransition));
    expect(slide.position.value.dx, greaterThan(0));
    expect(slide.position.value.dx, lessThanOrEqualTo(0.12));
    expect(find.byType(ScaleTransition), findsNothing);
    expect(find.byType(FadeTransition), findsNothing);
  });

  testWidgets('glass adds a settle scale, flat does not', (tester) async {
    await controllerOf(tester, style: DesignStyle.glass);
    expect(find.byType(ScaleTransition), findsOneWidget);

    await controllerOf(tester, style: DesignStyle.flat);
    expect(find.byType(ScaleTransition), findsNothing);
  });

  test('route timings stay locked to the values existing tests assert', () {
    expect(AppMotion.routeForward, const Duration(milliseconds: 280));
    expect(AppMotion.routeReverse, const Duration(milliseconds: 220));
  });
}
