import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/desktop/desktop_empty_state.dart';
import 'package:mconnect/features/download/domain/entities/download_task.dart';
import 'package:mconnect/features/download/presentation/desktop/downloads_desktop_page.dart';
import 'package:mconnect/features/download/presentation/providers/download_provider.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

import 'download_fakes.dart';

/// 桌面下载页「已完成」区块的懒构建回归网。
///
/// `_maxCompletedShown = 200` 的行原先是一个 `Column(children: [for (...)])`：
/// 一次进入页面就把 200 行（封面、两行文字、状态药丸、两个图标按钮）全建出来，
/// 而屏幕上只放得下十来行。改法是 `CustomScrollView` + `SliverList.builder`：
/// 区块标题进 `SliverToBoxAdapter`，行留给 `SliverList` 懒建。
///
/// 这里守三件事：行数不再随数据量增长、滚动后能看到后面的行且首行被回收、
/// 200 条的上限没变。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<DownloadTask> completedTasks(int count) => <DownloadTask>[
    for (var i = 0; i < count; i++)
      DownloadTask(
        id: 'netease-s$i-low',
        song: _song(i),
        quality: AudioLevel.low,
        status: DownloadStatus.completed,
        progress: 1,
        downloadedBytes: 1024,
        totalBytes: 1024,
        filePath: '/fake/downloads/song-$i.bin',
        createdAt: DateTime(2026, 5, 29),
      ),
  ];

  Future<void> pump(WidgetTester tester, List<DownloadTask> tasks) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadProvider.overrideWith((ref) {
            return DownloadNotifier(
              manager: FakeDownloadManager(),
              initialState: DownloadState(tasks: tasks),
              taskStore: MemoryDownloadTaskStore(tasks),
            );
          }),
        ],
        child: const MaterialApp(home: Scaffold(body: DownloadsDesktopPage())),
      ),
    );
    await tester.pump();
  }

  String? rowKey(Widget widget) {
    final key = widget.key;
    return key is ValueKey<String> ? key.value : null;
  }

  /// 「已完成」区块当前挂在树上的行数（按行自己的 key 前缀数，私有 widget 类型
  /// 在测试里引用不到）。
  int doneRows(WidgetTester tester) => tester
      .widgetList(
        find.byWidgetPredicate(
          (widget) => rowKey(widget)?.startsWith('download-done-') ?? false,
          skipOffstage: false,
        ),
      )
      .length;

  /// 当前挂着的行对应的歌曲序号（id 里编着序号）。
  List<int> builtIndices(WidgetTester tester) {
    final pattern = RegExp(r'^download-done-netease-s([0-9]+)-low$');
    final indices = <int>[];
    for (final widget in tester.widgetList(
      find.byWidgetPredicate(
        (widget) =>
            rowKey(widget)?.startsWith('download-done-netease-s') ?? false,
        skipOffstage: false,
      ),
    )) {
      final match = pattern.firstMatch(rowKey(widget)!);
      if (match != null) indices.add(int.parse(match.group(1)!));
    }
    return indices;
  }

  testWidgets('200 条已完成只构建首屏的行（SliverList 真的是懒的）', (tester) async {
    await pump(tester, completedTasks(200));

    final built = doneRows(tester);
    expect(built, greaterThan(0), reason: '首屏至少要渲染一行');
    expect(built, lessThan(200), reason: '200 行全构建说明退回了 Column，长列表会卡');
    expect(built, lessThan(60), reason: '900 高的窗口里不该铺满 60 行以上');
    // 屏幕外的行根本不该被建出来。
    expect(
      find.byKey(
        const ValueKey('download-done-netease-s199-low'),
        skipOffstage: false,
      ),
      findsNothing,
    );
  });

  testWidgets('滚动之后才构建后面的行，前面的行被回收', (tester) async {
    await pump(tester, completedTasks(200));
    final firstPage = doneRows(tester);
    expect(builtIndices(tester), contains(0));

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1600));
    await tester.pump();

    final afterScroll = doneRows(tester);
    expect(afterScroll, greaterThan(0));
    expect(
      afterScroll,
      lessThanOrEqualTo(firstPage + 20),
      reason: '懒加载的判据：滚过之后同时挂着的行不会跟着数据量一起长',
    );
    final indices = builtIndices(tester);
    expect(indices, isNot(contains(0)), reason: '首行滚出视口后应当被回收，否则长列表内存会线性增长');
    expect(
      indices.any((index) => index >= 20),
      isTrue,
      reason: '滚下去之后应当建出首屏看不到的行',
    );
  });

  testWidgets('200 条的上限还在：250 条时只显示前 200 条', (tester) async {
    await pump(tester, completedTasks(250));

    expect(find.text('共 250 项，这里显示前 200 项'), findsOneWidget);
  });

  testWidgets('没有任何任务时仍然显示空态', (tester) async {
    await pump(tester, const <DownloadTask>[]);

    expect(find.byType(DesktopEmptyState), findsOneWidget);
    expect(find.text('还没有下载任务'), findsWidgets);
  });
}

Song _song(int i) => Song(
  id: 's$i',
  platform: PlatformType.netease,
  name: '歌曲 $i',
  artists: const <Artist>[Artist(id: 'a1', name: '歌手')],
  duration: const Duration(minutes: 3),
);
