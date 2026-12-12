import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/motion/app_page_transition.dart';

/// Contract: only the incoming page moves, it is always opaque, and the
/// transition plays even when the platform reports that animations are off.
void main() {
  Widget host(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: child,
  );

  Widget build({required bool reduceMotion}) => host(
    buildAppPageTransition(
      animation: const AlwaysStoppedAnimation<double>(1),
      secondaryAnimation: const AlwaysStoppedAnimation<double>(0),
      child: const ColoredBox(color: Color(0xFFFFFFFF), child: SizedBox()),
      reduceMotion: reduceMotion,
    ),
  );

  testWidgets('the transition never fades the page in', (tester) async {
    await tester.pumpWidget(build(reduceMotion: false));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(FadeTransition), findsNothing);
    expect(find.byType(Opacity), findsNothing);
  });

  testWidgets('reduce motion keeps a slide and no fade', (tester) async {
    await tester.pumpWidget(build(reduceMotion: true));
    await tester.pump(const Duration(milliseconds: 60));
    final fraction = tester.widget<FractionalTranslation>(
      find.byType(FractionalTranslation),
    );
    expect(fraction.translation.dx, greaterThan(0));
    expect(fraction.translation.dx, lessThanOrEqualTo(0.12));
    expect(find.byType(FadeTransition), findsNothing);
  });
}
