import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/motion/app_page_transition.dart';

/// Contract: only the incoming page moves, it is always opaque.
void main() {
  Widget host(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: child,
  );

  Widget build(double value, {required bool reduceMotion}) => host(
    buildAppPageTransition(
      animation: AlwaysStoppedAnimation<double>(value),
      secondaryAnimation: const AlwaysStoppedAnimation<double>(0),
      child: const ColoredBox(color: Color(0xFFFFFFFF), child: SizedBox()),
      reduceMotion: reduceMotion,
    ),
  );

  testWidgets('the transition never fades the page in', (tester) async {
    await tester.pumpWidget(build(0.5, reduceMotion: false));
    expect(find.byType(FadeTransition), findsNothing);
    expect(find.byType(Opacity), findsNothing);
  });

  testWidgets('reduce motion keeps a slide and no fade', (tester) async {
    await tester.pumpWidget(build(0.5, reduceMotion: true));
    final slide = tester.widget<SlideTransition>(find.byType(SlideTransition));
    expect(slide.position.value.dx, greaterThan(0));
    expect(slide.position.value.dx, lessThanOrEqualTo(0.12));
    expect(find.byType(FadeTransition), findsNothing);
  });
}
