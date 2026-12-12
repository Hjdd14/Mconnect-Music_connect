import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Front-end inventory guard (R0 of the 2026-12-11 redesign).
///
/// A visual refactor is allowed to move anything, but it is **not** allowed to
/// lose a destination or an action. This test reads the router source and pins:
/// * the number of declared routes,
/// * the four bottom-navigation destinations,
/// * the player screen's action set,
/// * the desktop navigation entries.
///
/// It is deliberately a source scan rather than a widget pump: it must stay
/// cheap and it must fail for a *deleted* entry even when the page it lived on
/// no longer builds in a bare test environment.
void main() {
  final router = File('lib/core/router/app_router.dart').readAsStringSync();
  final bottomNav =
      File('lib/core/widgets/app_bottom_nav_bar.dart').readAsStringSync();
  final player =
      File('lib/features/player/presentation/screens/player_screen.dart')
          .readAsStringSync();
  final sidebar =
      File('lib/core/desktop/desktop_sidebar.dart').readAsStringSync();

  test('the router still declares every route', () {
    final paths = RegExp(r"path: '([^']+)'")
        .allMatches(router)
        .map((m) => m.group(1))
        .whereType<String>()
        .where((p) => p.isNotEmpty)
        .toList();
    expect(
      paths.length,
      33,
      reason: '路由数量变了：新增可以（同步改数字），删除不行。当前:$paths',
    );
    for (final required in <String>[
      '/player',
      '/queue',
      '/settings',
      '/search',
      '/library',
      '/downloads',
      '/recommendations',
      '/rankings',
      '/likes',
      '/history',
      '/local-music',
      '/offline-cache',
      '/listening-stats',
      '/smart-playlists',
      '/toplists',
      '/new-songs',
      '/yearly-review',
      '/backup',
    ]) {
      expect(paths, contains(required), reason: '入口 $required 不见了');
    }
  });

  test('the bottom navigation still has its four destinations', () {
    expect('NavigationDestination('.allMatches(bottomNav).length, 4);
    for (final icon in <String>[
      'Icons.search',
      'Icons.explore',
      'Icons.library_music',
      'Icons.download',
    ]) {
      expect(bottomNav, contains(icon), reason: '$icon 目的地被删了');
    }
  });

  test('the player screen keeps its action set', () {
    for (final tooltip in <String>[
      'playerCollapse',
      'playerLike',
      'playerAddedToQueue',
      'playerPlaybackSettings',
      'playerAddToPlaylist',
      'playerCopySongInfo',
    ]) {
      expect(player, contains(tooltip), reason: '播放页动作 $tooltip 不见了');
    }
    expect(player, contains('DownloadButton'));
    expect(player, contains('CommentEntryButton'));
  });

  test('the desktop sidebar keeps its destinations', () {
    for (final label in <String>[
      'navDiscover',
      'navSearch',
      'navLibrary',
      'navDownloads',
      'platformLocal',
      'libraryLikes',
      'libraryHistory',
      'statsTitle',
      'smartPlaylistTitle',
      'settingsTitle',
    ]) {
      expect(sidebar, contains(label), reason: '桌面侧栏入口 $label 不见了');
    }
    expect(sidebar, contains('播放队列'));
  });
}
