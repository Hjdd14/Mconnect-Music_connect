import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/core/database/app_database.dart';
import 'package:mconnect/features/download/domain/entities/download_task.dart';
import 'package:mconnect/features/download/presentation/desktop/downloads_desktop_page.dart';
import 'package:mconnect/features/download/presentation/providers/download_provider.dart';
import 'package:mconnect/features/library/presentation/providers/likes_provider.dart';
import 'package:mconnect/features/local_music/data/local_lyrics_store.dart';
import 'package:mconnect/features/local_music/data/local_music_repository.dart';
import 'package:mconnect/features/local_music/data/local_scan_root_store.dart';
import 'package:mconnect/features/local_music/data/local_track_store.dart';
import 'package:mconnect/features/local_music/data/online_library_snapshot.dart';
import 'package:mconnect/features/local_music/data/track_ratings_store.dart';
import 'package:mconnect/features/local_music/presentation/desktop/local_music_desktop_page.dart';
import 'package:mconnect/features/local_music/presentation/providers/local_music_provider.dart';
import 'package:mconnect/features/player/presentation/desktop/queue_desktop_page.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

import 'download_fakes.dart';
import 'support/content_page_fakes.dart';

/// R6 — the desktop right-click menus.
///
/// A desktop user has no long-press sheet: the queue, the local library and the
/// download manager all have to answer a secondary click with the same actions
/// their buttons already offer. These tests open the menu with a real secondary
/// tap and then assert the *callback* the item reached — a menu that renders but
/// calls nothing is the failure mode this file exists to catch.
class _StubLikes extends LikesNotifier {
  _StubLikes(AppDatabase db) : super(db.likesDao, db.songsDao) {
    state = const LikesState();
  }

  /// Songs the menu asked to like — lets a test prove the item acted on the row
  /// it was opened from.
  final toggled = <Song>[];

  // Never touch drift inside a widget test: the fake-async zone would wait for
  // IO that never completes (same reason `likes_page_long_press_test` stubs it).
  @override
  Future<void> loadLikes() async {}

  @override
  Future<bool> toggleLike(Song song) async {
    toggled.add(song);
    return true;
  }
}

const _fileOpenerChannel = MethodChannel('com.mconnect.mconnect/file_opener');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late _StubLikes likes;
  late Directory tempDir;
  final fileOpenerCalls = <MethodCall>[];

  // The local page watches `playerProvider`, and `PlayerNotifier` restores its
  // playback memory from Hive on construction. A temp box keeps that restore
  // off the real settings directory (same setup as the local-page test).
  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('mconnect_ctx_menus_');
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
  });

  tearDownAll(() async {
    await Hive.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    likes = _StubLikes(db);
    fileOpenerCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_fileOpenerChannel, (call) async {
          fileOpenerCalls.add(call);
          return true;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_fileOpenerChannel, null);
    await db.close();
  });

  // ── Queue ─────────────────────────────────────────────────────────────────

  List<Song> threeSongs() => [
    song('n1', PlatformType.netease, name: 'A'),
    song('n2', PlatformType.netease, name: 'B'),
    song('n3', PlatformType.netease, name: 'C'),
  ];

  Future<PlayerNotifier> pumpQueue(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = PlayerNotifier(
      audioController: IdleAudioController(),
      platformResolver: (_) =>
          registerFake(FakeContentPlatform(type: PlatformType.netease)),
    );
    await player.playPlaylist(threeSongs());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => player),
          likesProvider.overrideWith((ref) => likes),
        ],
        child: const MaterialApp(home: QueueDesktopPage()),
      ),
    );
    await tester.pump();
    return player;
  }

  testWidgets('队列行右键 → 菜单出现 → 从队列移除', (tester) async {
    final player = await pumpQueue(tester);

    await tester.tap(find.text('B'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    // The five items the queue promises (four shared + the queue-only remove).
    expect(find.text('播放'), findsOneWidget);
    expect(find.text('下一首播放'), findsOneWidget);
    expect(find.text('加入播放队列'), findsOneWidget);
    expect(find.text('喜欢'), findsOneWidget);
    expect(find.text('从队列移除'), findsOneWidget);

    await tester.tap(find.text('从队列移除'));
    await tester.pumpAndSettle();

    expect(player.state.playlist.map((s) => s.name), [
      'A',
      'C',
    ], reason: '右键 remove 必须落到 removeFromQueue，而不是只关掉菜单');

    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('队列 Ctrl 多选 → 批量条 → 一次移除两首', (tester) async {
    final player = await pumpQueue(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('A'));
    await tester.pump();
    await tester.tap(find.text('C'));
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    expect(find.text('已选择 2 首'), findsOneWidget);

    await tester.tap(find.text('从队列移除'));
    await tester.pumpAndSettle();

    expect(player.state.playlist.map((s) => s.name), ['B']);
    expect(find.text('已选择 2 首'), findsNothing);

    await tester.pump(const Duration(seconds: 6));
  });

  // ── Local music ───────────────────────────────────────────────────────────

  LocalTrackEntry track(String path, String title) => LocalTrackEntry(
    path: path,
    mtime: 1,
    size: 1,
    title: title,
    artistName: '乐队甲',
    albumName: '专辑一',
    durationMs: 180000,
  );

  testWidgets('本地音乐行右键 → 打开所在文件夹', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final notifier = LocalMusicNotifier(
      scanner: _NoopScanner(),
      trackStore: MemoryLocalTrackStore([
        track('D:/Music/rock/01.flac', '摇滚一号'),
        track('D:/Music/rock/02.flac', '摇滚二号'),
      ]),
      lyricsStore: MemoryLocalLyricsStore(),
      rootStore: MemoryLocalScanRootStore('D:/Music'),
      onlineSnapshot: MemoryOnlineLibrarySnapshot(),
      ratingsStore: MemoryTrackRatingsStore(),
    );
    await notifier.loadFromIndex();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localMusicProvider.overrideWith((ref) => notifier),
          likesProvider.overrideWith((ref) => likes),
        ],
        child: const MaterialApp(home: Scaffold(body: LocalMusicDesktopPage())),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('摇滚一号'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    // The table header's action column is also labelled 「播放」, so the menu
    // item is scoped to the popup itself.
    expect(find.widgetWithText(PopupMenuItem<String>, '播放'), findsOneWidget);
    expect(find.text('下一首播放'), findsOneWidget);
    expect(find.text('加入播放队列'), findsOneWidget);
    expect(find.text('喜欢'), findsOneWidget);
    expect(find.text('打开所在文件夹'), findsOneWidget);

    await tester.tap(find.text('打开所在文件夹'));
    await tester.pumpAndSettle();

    expect(fileOpenerCalls, hasLength(1));
    expect(fileOpenerCalls.single.method, 'openFolder');
    expect(
      fileOpenerCalls.single.arguments,
      'D:/Music/rock',
      reason: 'reveal means the containing directory of that row\'s file',
    );
  });

  // ── Downloads ─────────────────────────────────────────────────────────────

  DownloadTask task({
    required String id,
    required DownloadStatus status,
    String? filePath,
  }) => DownloadTask(
    id: id,
    song: song('d$id', PlatformType.qq, name: '下载 $id'),
    quality: AudioLevel.low,
    status: status,
    progress: status == DownloadStatus.completed ? 1 : 0.5,
    downloadedBytes: 512,
    totalBytes: 1024,
    filePath: filePath,
    createdAt: DateTime(2026, 5, 29),
  );

  Future<void> pumpDownloads(
    WidgetTester tester,
    List<DownloadTask> tasks,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadProvider.overrideWith(
            (ref) => DownloadNotifier(
              manager: FakeDownloadManager(),
              initialState: DownloadState(tasks: tasks),
              taskStore: MemoryDownloadTaskStore(tasks),
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: DownloadsDesktopPage())),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('下载已完成行右键 → 打开所在文件夹', (tester) async {
    await pumpDownloads(tester, [
      task(
        id: 'done',
        status: DownloadStatus.completed,
        filePath: '/fake/downloads/song-0.bin',
      ),
    ]);

    await tester.tap(find.text('下载 done'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    expect(find.text('暂停下载'), findsOneWidget);
    expect(find.text('取消下载'), findsOneWidget);
    expect(find.text('打开所在文件夹'), findsOneWidget);
    expect(find.text('删除下载文件'), findsOneWidget);

    await tester.tap(find.text('打开所在文件夹'));
    await tester.pumpAndSettle();

    expect(fileOpenerCalls, hasLength(1));
    expect(fileOpenerCalls.single.method, 'openFolder');
    expect(fileOpenerCalls.single.arguments, '/fake/downloads');
  });

  testWidgets('下载进行中行右键 → 删除项按状态禁用', (tester) async {
    await pumpDownloads(tester, [
      task(id: 'active', status: DownloadStatus.downloading),
    ]);

    await tester.tap(find.text('下载 active'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    // Running task: pause and cancel are live, resume/folder/delete are not.
    expect(find.text('暂停下载'), findsOneWidget);
    expect(find.text('取消下载'), findsOneWidget);
    expect(find.text('删除记录'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is PopupMenuItem && !widget.enabled,
      ),
      findsNWidgets(3),
      reason: '开始/打开文件夹/删除 在没有对应回调时必须禁用而不是消失',
    );
  });
}

LocalMusicScanResult _emptyScan() => const LocalMusicScanResult();

class _NoopScanner implements LocalMusicScanner {
  @override
  Future<LocalMusicScanResult> scanDirectory(String rootPath) async =>
      _emptyScan();
}
