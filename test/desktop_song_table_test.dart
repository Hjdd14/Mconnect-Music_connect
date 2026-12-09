import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_song_table.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

/// 桌面歌曲表的回归网。
///
/// 这些行此前在 lcov 里是 **0.9%（3/320）**，且 `test/` 里根本没有任何文件
/// import 过它 —— 桌面端从 v1.6 起是一等目标，却连"能不能 pump"都没人守。
/// 这里不做视觉断言（那需要 golden），只守三件会真出事的：空态、懒加载、点按回调。
Song _song(int i) => Song(
  id: 'id-$i',
  platform: PlatformType.qq,
  name: '歌曲 $i',
  artists: const [Artist(id: 'a', name: '歌手')],
  duration: Duration(seconds: 200 + i),
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(width: 1000, height: 600, child: child),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('空列表时不崩，并显示空态文案', (tester) async {
    await _pump(tester, const DesktopSongTable(songs: []));
    expect(find.text('这里还没有歌曲'), findsOneWidget);
    expect(find.byType(DesktopSongRow), findsNothing);
  });

  testWidgets('100 首只构建可见的那几行（ListView.builder 真的是懒的）', (tester) async {
    await _pump(tester, DesktopSongTable(songs: List.generate(100, _song)));

    final built = tester.widgetList<DesktopSongRow>(find.byType(DesktopSongRow));
    expect(built, isNotEmpty, reason: '首屏至少要渲染一行');
    expect(
      built.length,
      lessThan(100),
      reason: '100 行全构建说明退化成 Column，长列表会卡',
    );
    expect(built.length, lessThan(40), reason: '600 高的容器里不该铺满 40 行以上');
  });

  testWidgets('滚动后构建出后面才可见的行，且首行被回收', (tester) async {
    await _pump(tester, DesktopSongTable(songs: List.generate(100, _song)));
    final firstPageCount =
        tester.widgetList<DesktopSongRow>(find.byType(DesktopSongRow)).length;

    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pump();

    final afterScroll =
        tester.widgetList<DesktopSongRow>(find.byType(DesktopSongRow));
    expect(afterScroll, isNotEmpty);
    // 懒加载的判据：构建数量不随数据量增长（不是"滚完 100 行全在树上"）。
    expect(
      afterScroll.length,
      lessThan(100),
      reason: '滚到底也不该同时挂 100 行',
    );
    expect(afterScroll.length, lessThanOrEqualTo(firstPageCount + 10));
    // 滚出视口的行应当被回收：第 0 行的 key 不该还在。
    expect(
      find.byKey(const ValueKey('song-qq-id-0-0'), skipOffstage: false),
      findsNothing,
      reason: '首行滚出后应被 ListView 回收，否则长列表内存会线性增长',
    );
  });

  testWidgets('点按行回调带正确的下标', (tester) async {
    final taps = <int>[];
    await _pump(
      tester,
      DesktopSongTable(
        songs: List.generate(5, _song),
        onPlay: taps.add,
      ),
    );
    await tester.tap(find.text('歌曲 0'));
    // 行同时挂了 onTap 与 onDoubleTap，InkWell 会等双 Tap 判定窗口过去才派发单击，
    // 所以这里必须把时钟推过 kDoubleTapTimeout，否则断言拿到的是空列表。
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, [0]);
  });
}
