import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/core/desktop/desktop_empty_state.dart';
import 'package:mconnect/core/desktop/desktop_song_table.dart';
import 'package:mconnect/features/local_music/data/local_lyrics_store.dart';
import 'package:mconnect/features/local_music/data/local_music_repository.dart';
import 'package:mconnect/features/local_music/data/local_scan_root_store.dart';
import 'package:mconnect/features/local_music/data/local_track_store.dart';
import 'package:mconnect/features/local_music/data/online_library_snapshot.dart';
import 'package:mconnect/features/local_music/data/track_ratings_store.dart';
import 'package:mconnect/features/local_music/presentation/desktop/local_music_desktop_page.dart';
import 'package:mconnect/features/local_music/presentation/providers/local_music_provider.dart';

/// 本地音乐桌面页的行：**必须是共享的 [DesktopSongRow]**。
///
/// 这一页原先整条复制了一遍行布局（30 / 8 / 36 / 12 / flex4 / flex3 / 74 / 56 / 84
/// 九个手写数字），所以表格头一改，本地页就跟着错位。现在行由共享组件按
/// [DesktopSongTableMetrics] 摆位，本地页只负责把「网络封面」换成「磁盘文件封面」。
/// 这两个断言就是那条边界：行是共享的，封面不是 DesktopCoverArt。
void main() {
  // The page watches playerProvider for the current row highlight, and
  // PlayerNotifier restores its playback memory from Hive on construction.
  // A temp box keeps that restore off the real settings directory.
  late Directory tempDir;
  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('mconnect_local_desktop_');
    Hive.init(tempDir.path);
    // PlayerNotifier also builds the floating-lyrics notifier, which reads the
    // shared 'settings' box on construction. Opening it keeps the run quiet
    // instead of printing a caught BoxNotFound stack trace.
    await Hive.openBox('settings');
  });
  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  Future<LocalMusicNotifier> library({List<LocalTrackEntry>? tracks}) async {
    final notifier = LocalMusicNotifier(
      scanner: _NoopScanner(),
      trackStore: MemoryLocalTrackStore(
        tracks ??
            <LocalTrackEntry>[
              _track(
                'D:/Music/rock/01.flac',
                '摇滚一号',
                artist: '乐队甲',
                album: '专辑一',
                durationMs: 180000,
              ),
            ],
      ),
      lyricsStore: MemoryLocalLyricsStore(),
      rootStore: MemoryLocalScanRootStore('D:/Music'),
      onlineSnapshot: MemoryOnlineLibrarySnapshot(),
      ratingsStore: MemoryTrackRatingsStore(),
    );
    await notifier.loadFromIndex();
    return notifier;
  }

  Future<void> pump(WidgetTester tester, LocalMusicNotifier notifier) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localMusicProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(home: Scaffold(body: LocalMusicDesktopPage())),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('行由共享 DesktopSongRow 渲染，封面走本地文件而不是网络图', (tester) async {
    await pump(tester, await library());

    final rows = tester
        .widgetList<DesktopSongRow>(find.byType(DesktopSongRow))
        .toList();
    expect(rows, isNotEmpty, reason: '本地页的每一行都应当是共享行');
    expect(find.byType(DesktopSongTableHeader), findsOneWidget);

    // 标题 / 歌手 / 专辑 / 时长都来自共享行自己的排版，不再是这一页手写的。
    expect(find.text('摇滚一号'), findsOneWidget);
    expect(find.text('乐队甲'), findsOneWidget);
    expect(find.text('专辑一'), findsOneWidget);
    expect(find.text('03:00'), findsOneWidget);

    // 封面插槽被 leadingCover 接管：网络封面组件一次都不该出现。
    expect(find.byType(DesktopCoverArt), findsNothing);
  });

  testWidgets('空库时是共享空态', (tester) async {
    await pump(tester, await library(tracks: const <LocalTrackEntry>[]));

    expect(find.byType(DesktopEmptyState), findsOneWidget);
    expect(find.byType(DesktopSongRow), findsNothing);
  });
}

LocalTrackEntry _track(
  String path,
  String title, {
  String? artist,
  String? album,
  int durationMs = 0,
}) => LocalTrackEntry(
  path: path,
  mtime: 1,
  size: 1,
  title: title,
  artistName: artist,
  albumName: album,
  durationMs: durationMs,
);

class _NoopScanner implements LocalMusicScanner {
  @override
  Future<LocalMusicScanResult> scanDirectory(String rootPath) async =>
      const LocalMusicScanResult();
}
