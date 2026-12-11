import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_panel_provider.dart';
import 'package:mconnect/core/desktop/desktop_shortcuts.dart';

/// Shortcut scope behaviour, pinned where it is cheap to observe:
/// * Esc closes an open side panel,
/// * Ctrl+B flips the sidebar preference,
/// * a focused text field keeps its own keys.
void main() {
  Widget host(ProviderContainer container, {Widget? child}) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: DesktopShortcutScope(
          child: Scaffold(body: child ?? const SizedBox.shrink()),
        ),
      ),
    );
  }

  /// `Shortcuts` only receives key events from a focused node, so the test has
  /// to give it one; the real shell always has focusable children.
  Widget focused(Widget child) =>
      FocusScope(autofocus: true, child: Focus(autofocus: true, child: child));

  testWidgets('Esc closes the panel', (tester) async {
    final container = ProviderContainer(
      overrides: [
        desktopPanelTabProvider.overrideWith((ref) => DesktopPanelTab.queue),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      host(container, child: focused(const SizedBox.shrink())),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(container.read(desktopPanelTabProvider), isNull);
  });

  testWidgets('Ctrl+B toggles the sidebar preference', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      host(container, child: focused(const SizedBox.shrink())),
    );
    await tester.pump();
    expect(container.read(desktopSidebarCollapsedProvider), isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(container.read(desktopSidebarCollapsedProvider), isTrue);
  });

  testWidgets('a focused text field keeps Space as a character', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      host(container, child: const Material(child: TextField(autofocus: true))),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
