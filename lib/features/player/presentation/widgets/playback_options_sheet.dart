import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design/components/app_button.dart';
import '../../../../core/design/components/app_chip.dart';
import '../../../../core/design/components/app_sheet.dart';
import '../../../../core/share/share_service.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../lyrics/lyrics_display_settings.dart';
import '../../../../lyrics/lyrics_progress.dart';
import '../../../../lyrics/lyrics_share.dart';
import '../../../../lyrics/widgets/lyrics_options_section.dart';
import '../../../../lyrics/widgets/lyrics_share_card.dart';
import '../providers/lyrics_offset_provider.dart';
import '../providers/lyrics_provider.dart';
import '../providers/player_provider.dart';

/// Playback extras: speed, A-B loop, skip-silence and lyrics calibration.
///
/// Deliberately a bottom sheet instead of more controls in the player column:
/// `player_screen.dart` reserves a hard-coded `_nonLyricsColumnHeight` that five
/// viewport tests (600/700/736/780/840 dp) pin down, so adding rows there means
/// recomputing it. A sheet cannot break that contract.
///
/// ## Material (2026-12-11 redesign)
///
/// The sheet goes through [showAppSheet] (plate / scrim / top radius / handle /
/// root navigator), the speed options are [AppChip]s, and every action button is
/// an [AppButton] (outline for "设 A/设 B", ghost for the low-priority "清除" and
/// "归零"). **Every callback and every disabled condition is unchanged** — this
/// file still only calls the notifier methods it always called.
///
/// The section layout (Wrap / Row / Divider heights) is deliberately untouched:
/// the sheet's job is to be a stable, testable surface for these controls, and
/// moving them around would invalidate the five viewport guards on the player
/// column for no behavioural gain.
class PlaybackOptionsSheet extends ConsumerWidget {
  const PlaybackOptionsSheet({super.key});

  static const List<double> speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  static Future<void> show(BuildContext context) {
    return showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const PlaybackOptionsSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    final lyricsOffset = ref.watch(lyricsOffsetProvider);
    final offsetNotifier = ref.read(lyricsOffsetProvider.notifier);
    final supportsSpeed = notifier.supportsPlaybackSpeed;
    final supportsSkipSilence = notifier.supportsSkipSilence;
    final scheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('播放设置', style: AppText.section),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(child: Text('倍速')),
              if (!supportsSpeed)
                Text(
                  '当前后端不支持',
                  style: AppText.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              for (final speed in speedOptions)
                AppChip(
                  label: speed == 1.0 ? '原速' : '${speed}x',
                  selected: (player.playbackSpeed - speed).abs() < 0.001,
                  onTap: supportsSpeed
                      ? () => notifier.setPlaybackSpeed(speed)
                      : null,
                ),
            ],
          ),
          const Divider(height: 32),
          const Text('A-B 循环'),
          const SizedBox(height: 4),
          Text(
            'A ${_formatDuration(player.abLoopStart)} · '
            'B ${_formatDuration(player.abLoopEnd)}',
            style: AppText.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              AppButton(
                label: '设 A',
                variant: AppButtonVariant.outline,
                onPressed: () => notifier.setAbLoopStart(),
              ),
              AppButton(
                label: '设 B',
                variant: AppButtonVariant.outline,
                onPressed: () => notifier.setAbLoopEnd(),
              ),
              AppButton(
                label: '清除',
                variant: AppButtonVariant.ghost,
                onPressed:
                    player.abLoopStart == null && player.abLoopEnd == null
                    ? null
                    : notifier.clearAbLoop,
              ),
            ],
          ),
          const Divider(height: 32),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('跳过静音'),
            subtitle: Text(
              supportsSkipSilence ? '自动略过歌曲中的无声片段' : '当前后端不支持',
              style: AppText.caption,
            ),
            value: player.skipSilence,
            onChanged: supportsSkipSilence
                ? (value) => notifier.setSkipSilence(value)
                : null,
          ),
          const Divider(height: 24),
          const Text('歌词偏移'),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton(
                tooltip: '提前 0.5 秒',
                onPressed: () => offsetNotifier.adjust(lyricsOffsetStep),
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: Text(
                  _formatOffset(lyricsOffset),
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: '延后 0.5 秒',
                onPressed: () => offsetNotifier.adjust(-lyricsOffsetStep),
                icon: const Icon(Icons.add),
              ),
              AppButton(
                label: '归零',
                variant: AppButtonVariant.ghost,
                onPressed: lyricsOffset == Duration.zero
                    ? null
                    : offsetNotifier.reset,
              ),
            ],
          ),
          Text(
            '歌词比人声慢时点「+」，快时点「−」，范围 ±5 秒。',
            style: AppText.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
          const Divider(height: 32),
          // 三态 / 字号 / 行距 / 缓存清理（W2-A）。独立 widget：这些控件不碰
          // player 状态，放在独立文件里也让它们可单独测。TTL 天数与清理回调都
          // 从播放 feature 注入，`lib/lyrics` 因此不反向依赖本 feature。
          LyricsOptionsSection(
            purge: purgeExpiredLyricsCache,
            cacheTtlDays: lyricsCacheTtl.inDays,
          ),
          const Divider(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton(
              key: const Key('lyrics-share-card'),
              label: '分享歌词图',
              icon: Icons.ios_share,
              variant: AppButtonVariant.ghost,
              onPressed: () => _shareLyricsCard(context, ref),
            ),
          ),
        ],
      ),
    );
  }

  /// 截图当前歌词 → 临时 PNG → 系统分享面板。
  ///
  /// 所有 context 用法都在 await 之前（messenger 先取出来），失败只提示不抛。
  Future<void> _shareLyricsCard(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final player = ref.read(playerProvider);
    final song = player.currentSong;
    final document = ref.read(lyricsProvider).valueOrNull;
    if (song == null || document == null || document.lines.isEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('暂无可分享的歌词')));
      return;
    }

    final path = await shareLyricsCard(
      context,
      card: LyricsShareCard(
        title: song.name,
        artists: song.artistNames,
        source: document.source,
        lines: document.lines,
        activeIndex: currentLyricLineIndex(
          document.lines,
          applyLyricsOffset(player.position, ref.read(lyricsOffsetProvider)),
        ),
        mode: ref.read(lyricsDisplayModeProvider),
      ),
      shareService: ref.read(shareServiceProvider),
      subject: song.name,
      text: '${song.name} - ${song.artistNames}',
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(path == null ? '歌词分享图生成失败' : '歌词分享图已生成')),
      );
  }

  static String _formatDuration(Duration? value) {
    if (value == null) return '未设置';
    final minutes = value.inMinutes;
    final seconds = value.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  static String _formatOffset(Duration offset) {
    if (offset == Duration.zero) return '无偏移';
    final sign = offset.isNegative ? '-' : '+';
    final absolute = offset.abs();
    final seconds = absolute.inMilliseconds / 1000;
    return '$sign${seconds.toStringAsFixed(1)} 秒';
  }
}
