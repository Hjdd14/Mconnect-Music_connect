import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/core/router/app_router.dart';
import 'package:mconnect/core/widgets/app_bottom_nav_bar.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

import 'support/content_page_fakes.dart';

const _song = Song(
  id: 'song-1',
  platform: PlatformType.netease,
  name: 'Song 1',
  artists: [Artist(id: 'artist-1', name: 'Artist 1')],
);

class _Seeded extends PlayerNotifier {
  _Seeded()
    : super(
        audioController: IdleAudioController(),
        audioControllerFactory: IdleAudioController.new,
      ) {
    state = state.copyWith(
      currentSong: _song,
      playlist: const [_song],
      currentIndex: 0,
    );
  }
}

/// Regression (2026-12-17): swiping the home PageView changed the page and the
/// URL but never told the shell, whose capsule kept highlighting the previous
/// tab in every UI style. The shell's own index is the source of truth for
/// the bar, so the swipe must update it.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mconnect_swipe_nav_');
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
  });

  tearDown(() async {
    await Hive.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  testWidgets('swiping pages updates the bottom bar selection both ways', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = createAppRouter(desktop: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerProvider.overrideWith((ref) => _Seeded())],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    int selected() => tester
        .widget<AppBottomNavBar>(find.byType(AppBottomNavBar))
        .selectedIndex;
    expect(selected(), 0);

    // Swipe to the next tab (搜索 → 发现). The drag starts on the PageView
    // itself, far from the centre text field so it goes to the pager.
    await tester.fling(find.byType(PageView), const Offset(-360, 0), 1200);
    await tester.pumpAndSettle();
    expect(selected(), 1, reason: '左滑到第 1 页后底部栏必须选中第 1 项');
    expect(router.state.uri.queryParameters['tab'], '1');
    final inner = find.byType(NavigationBar);
    if (inner.evaluate().isNotEmpty) {
      // The material NavigationBar is what the user actually sees highlighted.
      expect(tester.widget<NavigationBar>(inner).selectedIndex, 1);
    }

    await tester.pump(const Duration(milliseconds: 100));
    await tester.fling(find.byType(PageView), const Offset(360, 0), 1200);
    await tester.pumpAndSettle();
    expect(selected(), 0, reason: '右滑回首页后底部栏必须回到第 0 项');
    expect(router.state.uri.queryParameters['tab'], isNull);
  });
}
