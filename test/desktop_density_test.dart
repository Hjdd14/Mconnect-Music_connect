import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/core/desktop/desktop_density.dart';
import 'package:mconnect/core/desktop/desktop_page_scaffold.dart';
import 'package:mconnect/core/desktop/desktop_tokens.dart';

/// Desktop density + right-panel width.
///
/// Three claims, each of which was silently breakable before:
///
/// * the three density levels actually reach [DesktopPageScaffold]'s padding
///   (a page that forgot to `ref.watch` the provider would look 'standard' at
///   every setting and no test would notice);
/// * the panel width is clamped to the documented 280..480 range **on both
///   ends**, including values restored from disk (a hand-edited Hive box must
///   not be able to produce a 12 px or 4000 px panel);
/// * both choices survive a restart.
void main() {
  const probe = Key('density-probe');

  // Hive is **only** initialised inside the persistence group.
  //
  // `testWidgets` runs under a fake clock: a real `Hive.openBox` schedules its
  // write timers on that fake clock, so awaiting it inside a widget test hangs
  // (observed as a 10-minute timeout, not a failure). Widget tests therefore use
  // an in-memory notifier; persistence is asserted with plain `test`, where the
  // async work is real.

  Widget scaffoldUnderTest(ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: DesktopPageScaffold(
            title: '资料库',
            child: const SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      ),
    );
  }

  ProviderContainer containerFor(DesktopDensity density) {
    // A persistence-free notifier: the widget tests must not touch Hive. A real
    // write inside a widget test is real I/O on a fake clock, and the teardown
    // that waits for it never completes (verified: it hangs, it does not fail).
    final notifier = _TestDensityNotifier(density);
    final container = ProviderContainer(
      overrides: [desktopDensityProvider.overrideWith((ref) => notifier)],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// The effective padding is the nearest [Padding] above the content.
  EdgeInsets measuredPadding(WidgetTester tester) {
    final finder = find
        .ancestor(of: find.byKey(probe), matching: find.byType(Padding))
        .first;
    return tester.widget<Padding>(finder).padding as EdgeInsets;
  }

  testWidgets('the three densities scale the page padding', (tester) async {
    // The scaffold's own default, so the assertion is anchored to the widget's
    // declared padding rather than to a number copied into this test.
    const base = EdgeInsets.fromLTRB(
      DesktopSpacing.xxxl,
      DesktopSpacing.xxl,
      DesktopSpacing.xxxl,
      DesktopSpacing.xxl,
    );

    for (final density in DesktopDensity.values) {
      await tester.pumpWidget(scaffoldUnderTest(containerFor(density)));
      await tester.pump();

      final padding = measuredPadding(tester);
      expect(
        padding.left,
        closeTo(base.left * density.factor, 0.001),
        reason: 'left padding at $density',
      );
      expect(padding.top, closeTo(base.top * density.factor, 0.001));
      expect(padding.right, closeTo(base.right * density.factor, 0.001));
      expect(padding.bottom, closeTo(base.bottom * density.factor, 0.001));
    }
  });

  testWidgets('comfortable is measurably roomier than compact', (tester) async {
    // Guards against a future refactor that makes two levels equal (the factor
    // table is the only thing separating them).
    await tester.pumpWidget(
      scaffoldUnderTest(containerFor(DesktopDensity.compact)),
    );
    await tester.pump();
    final compact = measuredPadding(tester).left;

    await tester.pumpWidget(
      scaffoldUnderTest(containerFor(DesktopDensity.comfortable)),
    );
    await tester.pump();
    final comfortable = measuredPadding(tester).left;

    expect(comfortable, greaterThan(compact));
    expect(comfortable, closeTo(compact * 1.25 / 0.75, 0.001));
  });

  group('panel width', () {
    test('setPanelWidth clamps to 280..480 on both ends', () async {
      final notifier = DesktopDensityNotifier();
      addTearDown(notifier.dispose);

      await notifier.setPanelWidth(4000);
      expect(notifier.state.panelWidth, DesktopDensitySettings.maxPanelWidth);
      expect(notifier.state.panelWidth, 480);

      await notifier.setPanelWidth(-12);
      expect(notifier.state.panelWidth, DesktopDensitySettings.minPanelWidth);
      expect(notifier.state.panelWidth, 280);

      await notifier.setPanelWidth(360);
      expect(notifier.state.panelWidth, 360, reason: '范围内不夹紧');
    });

    test('a persisted width outside the range is clamped on restore', () {
      final restored = DesktopDensitySettings.fromJson('comfortable', 9999);
      expect(restored.panelWidth, 480);
      expect(restored.density, DesktopDensity.comfortable);

      final tooSmall = DesktopDensitySettings.fromJson('standard', 12);
      expect(tooSmall.panelWidth, 280);

      // Garbage falls back to the documented defaults instead of throwing.
      final garbage = DesktopDensitySettings.fromJson('gigantic', 'wide');
      expect(garbage.density, DesktopDensity.standard);
      expect(garbage.panelWidth, 340);
    });
  });

  group('persistence', () {
    late Directory tempDir;
    late Box<dynamic> box;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('mconnect_density_');
      Hive.init(tempDir.path);
      box = await Hive.openBox('settings');
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('density and width round-trip through the settings box', () async {
      final notifier = DesktopDensityNotifier();
      addTearDown(notifier.dispose);

      await notifier.setDensity(DesktopDensity.comfortable);
      await notifier.setPanelWidth(420);

      expect(box.get('desktop_density'), 'comfortable');
      expect(box.get('desktop_panel_width'), 420);

      final restored = DesktopDensityNotifier();
      addTearDown(restored.dispose);
      expect(restored.state.density, DesktopDensity.comfortable);
      expect(restored.state.panelWidth, 420);
    });

    test('an out-of-range width in the box is clamped, not trusted', () async {
      await box.put('desktop_density', 'compact');
      await box.put('desktop_panel_width', 5000);

      final restored = DesktopDensityNotifier();
      addTearDown(restored.dispose);

      expect(restored.state.density, DesktopDensity.compact);
      expect(restored.state.panelWidth, 480);
    });
  });
}

/// A density notifier that keeps its state in memory only.
///
/// The widget tests care about one thing: does a level change reach the
/// scaffold's padding. Persistence is asserted separately against the real
/// notifier, and keeping Hive out of the widget tests is what makes them
/// terminate (a real write on the fake clock never completes).
class _TestDensityNotifier extends DesktopDensityNotifier {
  _TestDensityNotifier(DesktopDensity density) {
    state = DesktopDensitySettings(density: density);
  }

  @override
  Future<void> setDensity(DesktopDensity density) async {
    state = state.copyWith(density: density);
  }

  @override
  Future<void> setPanelWidth(double width) async {
    state = state.copyWith(
      panelWidth: width.clamp(
        DesktopDensitySettings.minPanelWidth,
        DesktopDensitySettings.maxPanelWidth,
      ),
    );
  }
}
