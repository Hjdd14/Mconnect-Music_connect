import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassContainer, LiquidRoundedSuperellipse;
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/design_tokens.dart';
import 'package:mconnect/core/platform/display_corner_radius.dart';
import 'package:mconnect/core/theme/app_background.dart';
import 'package:mconnect/core/theme/app_theme.dart';

/// The full-screen player's glass rim must follow the physical screen corners;
/// on devices where the radius cannot be read the rim layer is removed instead
/// of being clipped by the display's rounded corners.
void main() {
  Future<void> pumpSurface(
    WidgetTester tester, {
    required AsyncValue<double?> radius,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          displayCornerRadiusProvider.overrideWith((ref) async {
            return radius.valueOrNull;
          }),
        ],
        child: MaterialApp(
          theme: withDesignTokens(AppTheme.light(), DesignStyle.glass),
          home: const PlayerGlassRouteSurface(child: Text('player')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the glass rim uses the display corner radius', (tester) async {
    await pumpSurface(tester, radius: const AsyncValue.data(36.0));
    final container = tester.widget<GlassContainer>(
      find.byKey(const Key('player-glass-liquid-layer')),
    );
    final shape = container.shape as LiquidRoundedSuperellipse;
    expect(shape.borderRadius, 36.0);
  });

  testWidgets('an unknown corner radius removes the rim layer', (tester) async {
    await pumpSurface(tester, radius: const AsyncValue.data(null));
    expect(
      find.byKey(const Key('player-glass-liquid-layer')),
      findsNothing,
      reason: '读不到屏幕圆角时不能留下会被 R 角切掉的高光描边',
    );
    expect(find.text('player'), findsOneWidget);
    expect(find.byKey(const Key('player-glass-route-surface')), findsOneWidget);
  });
}
