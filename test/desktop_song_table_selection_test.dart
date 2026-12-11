import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_song_table.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

Song _song(String id) => Song(
  id: id,
  platform: PlatformType.qq,
  name: '歌曲 $id',
  artists: const [Artist(id: 'a', name: '歌手')],
);

/// Desktop selection contract: Ctrl-click selects without playing, a plain
/// click plays, and the batch strip appears only while something is selected.
void main() {
  late List<int> played;

  Future<void> pumpTable(WidgetTester tester) async {
    played = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1200,
              height: 600,
              child: DesktopSongTable(
                songs: [_song('1'), _song('2'), _song('3')],
                onPlay: played.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a plain click plays and shows no batch strip', (tester) async {
    await pumpTable(tester);
    await tester.tap(find.text('歌曲 2'));
    await tester.pump();
    expect(played, [1]);
    expect(find.text('全选'), findsNothing);
  });

  testWidgets('Ctrl-click selects without playing', (tester) async {
    await pumpTable(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('歌曲 1'));
    await tester.pump();
    await tester.tap(find.text('歌曲 3'));
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    expect(played, isEmpty, reason: '选中不等于播放');
    expect(find.text('已选择 2 首'), findsOneWidget);
    expect(find.text('全选'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
