import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/components/style_preview.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/glass_surface.dart';
import 'package:mconnect/core/desktop/desktop_shell_policy.dart';
import 'package:mconnect/features/settings/presentation/pages/settings_page.dart';

/// A notifier that keeps the in-memory state and skips Hive.
///
/// The picker's contract is 'a tap calls onSelected'; persistence is the
/// notifier's job and is covered by ui_style_provider_test.dart. Using the real
/// notifier here would drag an uninitialised Hive into a widget test and wrap
/// the failure in an unrelated HiveError.
class _TestStyleNotifier extends UiStyleNotifier {
  _TestStyleNotifier(DesignStyle initial) : super(initialStyle: initial);

  @override
  Future<void> setStyle(DesignStyle style) async {
    state = state.copyWith(style: style);
  }
}

/// Guards the style picker that replaced the two naming-only ListTiles.
///
/// What this file protects, in the order the requirements were written:
///
/// * both cards exist, with the style name *and* its explanation (the old
///   control only had names, which is why it was replaced);
/// * a tap writes the style through the callback the page wires to the
///   platform provider - the picker itself stays provider-agnostic;
/// * the selected state is visible (badge) and follows the provider;
/// * the previews add no backdrop: the miniature is painted from the glass
///   tokens, so the settings page cannot become the third blurred surface
///   (the app budget is two);
/// * the cards are keyboard reachable, and the switch cross-fades over 200 ms.
void main() {
  setUp(() {
    // The budget counter is global; a leaked reservation from another test
    // would make the no-backdrop assertion pass for the wrong reason.
    GlassSurface.resetBudgetForTest();
  });

  ProviderContainer containerWith(DesignStyle initial) {
    final container = ProviderContainer(
      overrides: [
        uiStyleProvider.overrideWith((ref) => _TestStyleNotifier(initial)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Widget pickerUnderTest(ProviderContainer container, {double width = 800}) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: Consumer(
                builder: (context, ref, _) {
                  final selected = ref.watch(uiStyleProvider).style;
                  return StylePreviewPicker(
                    selected: selected,
                    onSelected: (style) =>
                        ref.read(uiStyleProvider.notifier).setStyle(style),
                    flatTitle: '扁平化',
                    flatDescription: '不透明色块与细描边',
                    glassTitle: '液态玻璃',
                    glassDescription: '磨砂半透明层',
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('both style cards exist with a name and an explanation', (
    tester,
  ) async {
    await tester.pumpWidget(pickerUnderTest(containerWith(DesignStyle.flat)));

    expect(
      find.byKey(StylePreviewCard.keyFor(DesignStyle.flat)),
      findsOneWidget,
    );
    expect(
      find.byKey(StylePreviewCard.keyFor(DesignStyle.glass)),
      findsOneWidget,
    );
    expect(find.text('扁平化'), findsOneWidget);
    expect(find.text('液态玻璃'), findsOneWidget);
    expect(find.text('不透明色块与细描边'), findsOneWidget);
    expect(find.text('磨砂半透明层'), findsOneWidget);
  });

  testWidgets('each card draws a 96x64 miniature of the chrome', (
    tester,
  ) async {
    await tester.pumpWidget(pickerUnderTest(containerWith(DesignStyle.flat)));

    // Two previews, one per card. The size is the contract: the pair still has
    // to fit the appearance page's narrow column.
    final previews = find.byWidgetPredicate(
      (widget) =>
          widget is SizedBox &&
          widget.width == StylePreviewCard.previewWidth &&
          widget.height == StylePreviewCard.previewHeight,
    );
    expect(previews, findsNWidgets(2));
  });

  testWidgets('tapping the glass card writes glass, tapping flat writes flat', (
    tester,
  ) async {
    final container = containerWith(DesignStyle.flat);
    await tester.pumpWidget(pickerUnderTest(container));

    await tester.tap(find.byKey(StylePreviewCard.keyFor(DesignStyle.glass)));
    await tester.pumpAndSettle();
    expect(container.read(uiStyleProvider).style, DesignStyle.glass);

    await tester.tap(find.byKey(StylePreviewCard.keyFor(DesignStyle.flat)));
    await tester.pumpAndSettle();
    expect(container.read(uiStyleProvider).style, DesignStyle.flat);
  });

  testWidgets('the selected badge follows the current style', (tester) async {
    final container = containerWith(DesignStyle.glass);
    await tester.pumpWidget(pickerUnderTest(container));

    expect(
      find.byKey(StylePreviewCard.checkKeyFor(DesignStyle.glass)),
      findsOneWidget,
    );
    expect(
      find.byKey(StylePreviewCard.checkKeyFor(DesignStyle.flat)),
      findsNothing,
    );

    unawaited(
      container.read(uiStyleProvider.notifier).setStyle(DesignStyle.flat),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(StylePreviewCard.checkKeyFor(DesignStyle.flat)),
      findsOneWidget,
    );
    expect(
      find.byKey(StylePreviewCard.checkKeyFor(DesignStyle.glass)),
      findsNothing,
    );
  });

  testWidgets('the previews mount no BackdropFilter and reserve no budget', (
    tester,
  ) async {
    await tester.pumpWidget(pickerUnderTest(containerWith(DesignStyle.glass)));

    // The miniature is painted from the glass tokens, not built from the app's
    // glass surface: a preview must not spend the app's backdrop budget, and it
    // has to look the same on Windows and in tests, where blur degrades.
    expect(find.byType(BackdropFilter), findsNothing);
    expect(GlassSurface.mountedBlurredSurfaces, 0);
  });

  testWidgets('cards are keyboard reachable and activate on Enter', (
    tester,
  ) async {
    final container = containerWith(DesignStyle.glass);
    await tester.pumpWidget(pickerUnderTest(container));

    // Start from a known focus owner inside the app, then let the framework
    // hand focus to the first card - exactly what a keyboard user does.
    FocusScope.of(tester.element(find.byType(StylePreviewPicker)))
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(
      container.read(uiStyleProvider).style,
      DesignStyle.flat,
      reason: 'Tab lands on the first card (flat) and Enter must apply it',
    );
  });

  testWidgets('the switch cross-fades over 200 ms in both cards', (
    tester,
  ) async {
    await tester.pumpWidget(pickerUnderTest(containerWith(DesignStyle.flat)));

    final switchers = tester
        .widgetList<AnimatedSwitcher>(find.byType(AnimatedSwitcher))
        .toList();
    expect(switchers, hasLength(2));
    for (final switcher in switchers) {
      expect(switcher.duration, StylePreviewCard.crossFade);
    }
    expect(StylePreviewCard.crossFade, const Duration(milliseconds: 200));

    final containers = tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .toList();
    expect(containers, hasLength(2));
    for (final animated in containers) {
      expect(animated.duration, StylePreviewCard.crossFade);
    }
  });

  testWidgets('narrow layouts stack the cards instead of squeezing them', (
    tester,
  ) async {
    await tester.pumpWidget(
      pickerUnderTest(containerWith(DesignStyle.flat), width: 320),
    );

    final flat = tester.getRect(
      find.byKey(StylePreviewCard.keyFor(DesignStyle.flat)),
    );
    final glass = tester.getRect(
      find.byKey(StylePreviewCard.keyFor(DesignStyle.glass)),
    );
    expect(glass.top, greaterThan(flat.bottom - 1));
  });

  testWidgets('the settings page hosts the cards without a third backdrop', (
    tester,
  ) async {
    final container = containerWith(DesignStyle.flat);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsAppearancePage()),
      ),
    );

    await tester.scrollUntilVisible(
      find.byKey(const Key('ui-style-tile')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('ui-style-tile')), findsOneWidget);
    // The old key still wraps both cards, and the copy the previous tests in
    // settings_page_test.dart assert on is unchanged.
    expect(find.text('扁平化'), findsOneWidget);
    expect(find.text('液态玻璃'), findsOneWidget);

    expect(
      find.descendant(
        of: find.byKey(const Key('ui-style-tile')),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
      reason: 'the previews are painted, so they cannot spend backdrop budget',
    );
    expect(
      GlassSurface.mountedBlurredSurfaces,
      lessThanOrEqualTo(GlassSurface.maxBackdrops),
    );

    await tester.tap(find.byKey(StylePreviewCard.keyFor(DesignStyle.glass)));
    await tester.pumpAndSettle();
    // The page writes the phone-scoped provider (tests are not the desktop
    // shell), which is what makes the choice persist under design_style_android
    // on a device and design_style_windows under the desktop shell.
    expect(container.read(uiStyleProvider).style, DesignStyle.glass);
  });

  testWidgets('under the desktop shell the cards write the windows provider', (
    tester,
  ) async {
    // The desktop shell keeps its own choice; the appearance page dispatches on
    // DesktopShellPolicy. That dispatch is what routes the write to
    // design_style_windows instead of design_style_android (see
    // UiStyleNotifier's _key), so it is asserted through the same seam the page
    // uses rather than by reading the Hive box.
    DesktopShellPolicy.debugOverride = true;
    addTearDown(() => DesktopShellPolicy.debugOverride = null);

    final container = ProviderContainer(
      overrides: [
        desktopDesignStyleProvider.overrideWith(
          (ref) => _TestStyleNotifier(DesignStyle.flat),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsAppearancePage()),
      ),
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('ui-style-tile')),
      220,
      scrollable: find.byType(Scrollable).first,
    );

    await tester.tap(find.byKey(StylePreviewCard.keyFor(DesignStyle.glass)));
    await tester.pumpAndSettle();

    expect(container.read(desktopDesignStyleProvider).style, DesignStyle.glass);
    expect(
      container.read(uiStyleProvider).style,
      DesignStyle.flat,
      reason: 'the phone-scoped choice must not move when the desktop picks',
    );
  });
}
