import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/components/app_badge.dart';
import 'package:mconnect/core/design/components/app_button.dart';
import 'package:mconnect/core/design/components/app_chip.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/features/player/presentation/widgets/playback_options_sheet.dart';
import 'package:mconnect/features/player/presentation/widgets/quality_bottom_sheet.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/platform/base/platform_registry.dart';

import 'support/content_page_fakes.dart';

/// The two player sheets that moved onto the shared component suite
/// (2026-12-11 redesign): 播放设置 and 音质选择.
///
/// What these tests guard — and what they deliberately do **not**:
///
/// * they assert the *material swap is real* (AppChip speed options, AppButton
///   actions, AppBadge "Hi-Fi") and that the sheet still opens and dismisses;
/// * they assert the **callbacks are unchanged** (A-B loop still writes through
///   `PlayerNotifier.setAbLoopStart`), because a restyle that silently drops a
///   callback is the failure mode this batch can introduce;
/// * they do **not** tap a quality row: `switchQuality` goes through the real
///   playback transport (mutex, fade, platform URL), and pinning that belongs to
///   `player_provider_test.dart`, not to a sheet material test.
const _song = Song(
  id: 'song-quality-1',
  platform: PlatformType.netease,
  name: '音质测试曲',
  artists: [Artist(id: 'a1', name: '歌手')],
);

/// A platform that actually answers "what qualities exist", so the sheet can
/// render its rows instead of the "暂无可用音质" empty state.
class _QualityPlatform extends FakeContentPlatform {
  _QualityPlatform() : super(type: PlatformType.netease);

  @override
  Future<List<AudioQuality>> getAvailableQualities(String songId) async {
    return const [
      AudioQuality(level: AudioLevel.low, bitrate: 128000, format: 'mp3'),
      AudioQuality(
        level: AudioLevel.lossless,
        bitrate: 1000000,
        format: 'flac',
      ),
    ];
  }
}

/// Seeded notifier: the sheets read `currentSong`/`playbackSpeed`/`abLoop*`.
class _TestPlayer extends PlayerNotifier {
  _TestPlayer()
    : super(
        audioController: IdleAudioController(),
        audioControllerFactory: IdleAudioController.new,
        keepAliveController: const NoopPlaybackKeepAliveController(),
        notificationController: const NoopPlaybackNotificationController(),
        stuckWatchdogInterval: Duration.zero,
      ) {
    state = state.copyWith(currentSong: _song, playlist: const [_song]);
  }
}

Future<void> _pumpOpener(
  WidgetTester tester, {
  required PlayerNotifier player,
  required void Function(BuildContext context) open,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [playerProvider.overrideWith((ref) => player)],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => open(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    PlatformRegistry.register(_QualityPlatform());
  });

  testWidgets('播放设置：AppChip 倍速 + AppButton 动作，A-B 回调仍然落到 notifier', (
    tester,
  ) async {
    final player = _TestPlayer();
    await _pumpOpener(
      tester,
      player: player,
      open: (context) => unawaited(PlaybackOptionsSheet.show(context)),
    );

    expect(find.text('播放设置'), findsOneWidget);
    expect(
      find.byType(AppChip),
      findsNWidgets(PlaybackOptionsSheet.speedOptions.length),
      reason: '倍速选项必须是共享 chip，而不是各页自己画的 ChoiceChip',
    );
    expect(find.byType(AppButton), findsWidgets);

    // The sheet scrolls (it carries the whole lyrics section), so both buttons
    // have to be brought into view before tapping — otherwise the tap silently
    // misses and the assertion below would be testing nothing.
    await tester.ensureVisible(find.text('设 A'));
    await tester.pumpAndSettle();
    // The callback contract: 「设 A」 still writes through the notifier.
    await tester.tap(find.text('设 A'));
    await tester.pump();
    expect(player.state.abLoopStart, isNotNull);

    // 「清除」 becomes enabled once something is set, and clears again.
    await tester.ensureVisible(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除'));
    await tester.pump();
    expect(player.state.abLoopStart, isNull);

    // Barrier dismiss: the sheet is modal and must still be dismissible.
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('播放设置'), findsNothing);
  });

  testWidgets('音质弹层：行来自 provider，无损行用 AppBadge，可关闭', (tester) async {
    final player = _TestPlayer();
    await _pumpOpener(tester, player: player, open: showQualitySheet);

    expect(find.text('音质选择'), findsOneWidget);
    expect(find.text('无损'), findsWidgets);
    expect(
      find.byType(AppBadge),
      findsOneWidget,
      reason: 'Hi-Fi 标记换成共享 badge（胶囊 + 语义色），不再是本地 Container',
    );
    expect(find.text('Hi-Fi'), findsOneWidget);

    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('音质选择'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
