import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/widgets/song_row.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

const _song = Song(
  id: 'row-1',
  platform: PlatformType.qq,
  name: '共享行测试曲',
  artists: [Artist(id: 'a', name: '歌手甲')],
);

void main() {
  Widget host(Widget child) => ProviderScope(
    child: MaterialApp(home: Scaffold(body: SizedBox(width: 400, child: child))),
  );

  testWidgets('SongRow renders index, title, artist and trailing', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SongRow(
          song: _song,
          index: 3,
          trailing: const [Icon(Icons.more_horiz)],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('3'), findsOneWidget);
    expect(find.text('共享行测试曲'), findsOneWidget);
    expect(find.text('歌手甲'), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selection mode swaps the index for a checkbox', (tester) async {
    await tester.pumpWidget(
      host(
        SongRow(
          song: _song,
          index: 1,
          selectionMode: true,
          checkValue: true,
          onChecked: (_) {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('1'), findsNothing);
    expect(find.byType(Checkbox), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
  });

  testWidgets('tap and long press reach the callbacks', (tester) async {
    var taps = 0;
    var longs = 0;
    await tester.pumpWidget(
      host(
        SongRow(
          song: _song,
          onTap: () => taps++,
          onLongPress: () => longs++,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('共享行测试曲'));
    await tester.pump();
    expect(taps, 1);

    await tester.longPress(find.text('共享行测试曲'));
    await tester.pump();
    expect(longs, 1);
  });

  testWidgets('platform badge is opt-in', (tester) async {
    await tester.pumpWidget(host(const SongRow(song: _song)));
    await tester.pump();
    expect(find.text('QQ'), findsNothing);

    await tester.pumpWidget(
      host(const SongRow(song: _song, showPlatformBadge: true)),
    );
    await tester.pump();
    // `PlatformBadge(compact: true)` shortens a long label to two characters
    // rather than slicing a UTF-16 string blindly.
    expect(find.text('QQ'), findsOneWidget);
  });
}
