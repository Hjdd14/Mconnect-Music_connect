import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_command_bar.dart';

/// The command bar is the only window-level location the desktop shell shows a
/// page title and a way back, so its copy and its hit targets are pinned here.
void main() {
  testWidgets('command bar renders back, title, search and settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: DesktopCommandBar(path: '/library'),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    expect(find.text('音乐库'), findsOneWidget);
    expect(find.text('搜索歌曲、歌手、歌单'), findsOneWidget);
    expect(find.text('Ctrl K'), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bar is a fixed 46 dp strip', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: DesktopCommandBar(path: '/')),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.getSize(find.byType(DesktopCommandBar)).height,
      DesktopCommandBar.height,
    );
  });
}
