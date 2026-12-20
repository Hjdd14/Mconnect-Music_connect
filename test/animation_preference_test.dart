import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/animation_preference.dart';
import 'package:mconnect/features/settings/presentation/pages/settings_page.dart';

/// The animation preference is the user's override of the OS "remove animations"
/// switch, so both directions are pinned: "full" must animate even when the OS
/// asks for reduced motion, and "reduced" must reduce even when it does not.
void main() {
  test('persisted names round-trip and unknown values fall back to system', () {
    expect(animationPreferenceFromName('full'), AnimationPreference.full);
    expect(animationPreferenceFromName('reduced'), AnimationPreference.reduced);
    expect(animationPreferenceFromName('system'), AnimationPreference.system);
    // The default is full motion: a hard cut is the failure mode the redesign
    // explicitly fixed, so an unknown stored value must not silently reintroduce
    // it. "Follow system" is still selectable in Appearance.
    expect(animationPreferenceFromName('bogus'), AnimationPreference.full);
    expect(animationPreferenceFromName(null), AnimationPreference.full);
  });

  testWidgets('full overrides the OS flag; reduced forces it', (tester) async {
    Future<bool> probe(
      AnimationPreference preference, {
      required bool os,
    }) async {
      // A fresh container per probe: re-pumping the same ProviderScope reuses the
      // container (and the provider is already initialized), so the first
      // override would otherwise leak into every later case.
      final container = ProviderContainer(
        overrides: [
          animationPreferenceProvider.overrideWith(
            (ref) => _FixedPreference(preference),
          ),
        ],
      );
      addTearDown(container.dispose);
      late bool result;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: os),
            child: Builder(
              builder: (context) {
                result = prefersReducedMotion(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      return result;
    }

    expect(await probe(AnimationPreference.full, os: true), isFalse);
    expect(await probe(AnimationPreference.reduced, os: false), isTrue);
    expect(await probe(AnimationPreference.system, os: true), isTrue);
    expect(await probe(AnimationPreference.system, os: false), isFalse);
  });

  testWidgets('the appearance page exposes the three motion choices', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsAppearancePage()),
      ),
    );
    await tester.pump();

    // The motion block sits below the background tile, so bring it into view
    // before asserting on its chips.
    await tester.dragUntilVisible(
      find.text('减少动画'),
      find.byType(Scrollable).first,
      const Offset(0, -240),
    );
    await tester.pumpAndSettle();

    expect(find.text('动画'), findsOneWidget);
    for (final label in ['跟随系统', '完整动画', '减少动画']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }

    await tester.tap(find.text('完整动画'));
    await tester.pump();
    expect(
      container.read(animationPreferenceProvider),
      AnimationPreference.full,
    );
  });
}

class _FixedPreference extends AnimationPreferenceNotifier {
  _FixedPreference(AnimationPreference value) {
    state = value;
  }
}
