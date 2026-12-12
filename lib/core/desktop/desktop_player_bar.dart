import 'dart:async';

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/comments/presentation/widgets/comment_entry_button.dart';
import '../../features/download/presentation/widgets/download_button.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../features/player/presentation/widgets/playback_options_sheet.dart';
import '../../features/player/presentation/widgets/quality_bottom_sheet.dart';
import '../../features/player/presentation/widgets/volume_control.dart';
import '../../models/audio_quality.dart';
import '../../models/song.dart';
import '../../l10n/l10n.dart';
import '../design/components/app_menu.dart';
import '../design/components/app_slider.dart';
import '../design/design_tokens.dart';
import '../router/player_route.dart';
import '../utils/snackbar_helper.dart';
import 'desktop_network_image.dart';
import 'desktop_panel_provider.dart';
import 'desktop_shell_policy.dart';
import 'desktop_tokens.dart';

/// The bottom transport bar of the desktop shell.
///
/// ## Layout
///
/// Wide windows (`>= mediumBreakpoint`) use the three-zone arrangement every
/// desktop player converges on:
///
/// ```text
/// | cover + title + like |   ⏮  ▶  ⏭      |  quality  comments  lyrics  queue  …  |
/// |                      | 00:42 ─────●──  |                                      |
/// ```
///
/// The transport sits **above** the progress line so the two no longer compete
/// for one very long row: before this the bar had nine controls and a slider in
/// a single line, and at 1120 px the title was squeezed to ~150 px.
///
/// Narrow windows keep the previous single line (there is no vertical budget at
/// 80 dp), which is why both shapes exist.
class DesktopPlayerBar extends ConsumerStatefulWidget {
  final bool compact;

  const DesktopPlayerBar({super.key, this.compact = false});

  @override
  ConsumerState<DesktopPlayerBar> createState() => _DesktopPlayerBarState();
}

class _DesktopPlayerBarState extends ConsumerState<DesktopPlayerBar> {
  bool _seeking = false;
  double _seekValue = 0;

  @override
  Widget build(BuildContext context) {
    final song = ref.watch(playerProvider.select((s) => s.currentSong));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isTransitioning = ref.watch(
      playerProvider.select((s) => s.isTransitioning),
    );
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final quality = ref.watch(playerProvider.select((s) => s.currentQuality));
    final isShuffle = ref.watch(playerProvider.select((s) => s.isShuffle));
    final repeatMode = ref.watch(playerProvider.select((s) => s.repeatMode));
    final liked = ref.watch(
      likesProvider.select(
        (s) => song == null
            ? false
            : s.songs.any(
                (item) => item.id == song.id && item.platform == song.platform,
              ),
      ),
    );
    final notifier = ref.read(playerProvider.notifier);
    final isNarrow =
        MediaQuery.sizeOf(context).width < DesktopShellPolicy.mediumBreakpoint;

    final shownPosition = _seeking
        ? Duration(milliseconds: _seekValue.round())
        : position;
    final totalMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    final progress = (shownPosition.inMilliseconds / totalMs).clamp(0.0, 1.0);

    final tokens = DesignTokens.of(context);
    return IconButtonTheme(
      // One icon-button shape for the whole transport bar (and every control it
      // hosts — comment, download, volume, the more menu). Only the *shape* is
      // set: sizes, padding, tooltips and focus behaviour stay with each call
      // site, so no hit target moves.
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.tileRadius),
          ),
        ),
      ),
      child: Container(
        height: widget.compact
            ? DesktopShellPolicy.playerBarCompactHeight
            : DesktopShellPolicy.playerBarHeight,
        decoration: BoxDecoration(
          // The transport bar is a chrome strip, not a glass layer: it stays
          // nearly opaque (a blurred backdrop here would spend the global budget
          // the navigation capsule and the mini player own).
          color: tokens.glass
              ? tokens.surface.withValues(alpha: 0.92)
              : tokens.surface,
          border: Border(top: BorderSide(color: tokens.hairline)),
        ),
        child: widget.compact
            ? _buildSingleRow(
                context,
                song: song,
                isPlaying: isPlaying,
                isTransitioning: isTransitioning,
                quality: quality,
                isShuffle: isShuffle,
                repeatMode: repeatMode,
                liked: liked,
                notifier: notifier,
                isNarrow: isNarrow,
                progress: progress,
                shownPosition: shownPosition,
                duration: duration,
                totalMs: totalMs,
              )
            : _buildThreeZone(
                context,
                song: song,
                isPlaying: isPlaying,
                isTransitioning: isTransitioning,
                quality: quality,
                isShuffle: isShuffle,
                repeatMode: repeatMode,
                liked: liked,
                notifier: notifier,
                isNarrow: isNarrow,
                progress: progress,
                shownPosition: shownPosition,
                duration: duration,
                totalMs: totalMs,
              ),
      ),
    );
  }

  /// Three-zone arrangement for wide windows.
  Widget _buildThreeZone(
    BuildContext context, {
    required Song? song,
    required bool isPlaying,
    required bool isTransitioning,
    required AudioLevel quality,
    required bool isShuffle,
    required RepeatMode repeatMode,
    required bool liked,
    required PlayerNotifier notifier,
    required bool isNarrow,
    required double progress,
    required Duration shownPosition,
    required Duration duration,
    required double totalMs,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        const SizedBox(width: DesktopSpacing.md),
        // ── Zone 1: what is playing ────────────────────────────────────────
        SizedBox(
          width: 300,
          child: Row(
            children: [
              _Cover(
                song: song,
                size: 56,
                onTap: song == null ? null : () => _openPlayer(context),
              ),
              const SizedBox(width: DesktopSpacing.md),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song?.name ?? '未在播放',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DesktopText.bodyStrong.copyWith(
                        color: song == null
                            ? scheme.onSurfaceVariant
                            : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song?.artistNames ?? '选择一首歌开始',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DesktopText.caption.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (song != null)
                IconButton(
                  tooltip: liked
                      ? context.l10n.commonUnlike
                      : context.l10n.commonLike,
                  onPressed: () => unawaited(
                    ref.read(likesProvider.notifier).toggleLike(song),
                  ),
                  icon: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 17,
                    color: liked ? scheme.error : scheme.onSurfaceVariant,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
        // ── Zone 2: transport + progress ───────────────────────────────────
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.lg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _TransportButton(
                      icon: Icons.shuffle,
                      tooltip: context.l10n.playerShuffle,
                      size: 18,
                      active: isShuffle,
                      onPressed: notifier.toggleShuffle,
                    ),
                    const SizedBox(width: DesktopSpacing.xs),
                    _TransportButton(
                      icon: Icons.skip_previous,
                      tooltip: context.l10n.playerPrevious,
                      size: 22,
                      onPressed: notifier.skipToPrevious,
                    ),
                    const SizedBox(width: DesktopSpacing.xxs),
                    _PlayButton(
                      isPlaying: isPlaying,
                      isTransitioning: isTransitioning,
                      enabled: song != null,
                      onPressed: notifier.togglePlay,
                      size: 40,
                    ),
                    const SizedBox(width: DesktopSpacing.xxs),
                    _TransportButton(
                      icon: Icons.skip_next,
                      tooltip: context.l10n.playerNext,
                      size: 22,
                      onPressed: notifier.skipToNext,
                    ),
                    const SizedBox(width: DesktopSpacing.xs),
                    _TransportButton(
                      icon: repeatMode == RepeatMode.one
                          ? Icons.repeat_one
                          : Icons.repeat,
                      tooltip: context.l10n.playerRepeat,
                      size: 18,
                      active: repeatMode != RepeatMode.off,
                      onPressed: notifier.cycleRepeatMode,
                    ),
                  ],
                ),
                SizedBox(
                  height: 22,
                  child: Row(
                    children: [
                      Text(
                        _format(shownPosition),
                        style: DesktopText.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(width: DesktopSpacing.sm),
                      Expanded(
                        // `AppSlider` owns the track/thumb/overlay skin and keeps
                        // the real `Slider` underneath, so tap-to-seek, drag and
                        // keyboard are unchanged. The old hover-thickening is
                        // gone on purpose: it was a per-control literal
                        // (3/4 dp, 4/6 dp thumb), which is exactly what the
                        // shared slider exists to replace.
                        child: _buildSlider(
                          notifier: notifier,
                          progress: progress,
                          duration: duration,
                          totalMs: totalMs,
                        ),
                      ),
                      const SizedBox(width: DesktopSpacing.sm),
                      Text(
                        _format(duration),
                        style: DesktopText.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        // ── Zone 3: per-song and per-view actions ──────────────────────────
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isNarrow) _QualityChip(quality: quality, song: song),
            if (song != null)
              CommentEntryButton(
                song: song,
                compact: true,
                iconSize: 19,
                // The wide bar has its own action cluster, so the count fits
                // here; a narrow window still drops it (the same budget rule
                // the single-row bar uses).
                showCount: !isNarrow,
              ),
            // 音量：宽窗口图标常驻、滑条 hover 才展开（96 dp）；窄窗口没有
            // 这笔宽度预算（实测 760 dp 下悬停溢出 14 dp），退回"图标 + 弹窗"，
            // 与移动端同一形态。
            if (isNarrow)
              const VolumeControlButton(iconSize: 19, compact: true)
            else
              VolumeControl.hover(sliderWidth: 96, iconSize: 19),
            IconButton(
              tooltip: '歌词',
              onPressed: () =>
                  ref.read(desktopPanelTabProvider.notifier).state =
                      DesktopPanelTab.lyrics,
              icon: const Icon(Icons.lyrics_outlined, size: 19),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: '播放队列',
              onPressed: () =>
                  ref.read(desktopPanelTabProvider.notifier).state =
                      DesktopPanelTab.queue,
              icon: const Icon(Icons.queue_music, size: 20),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: context.l10n.playerNowPlaying,
              onPressed: () =>
                  ref.read(desktopPanelTabProvider.notifier).state =
                      DesktopPanelTab.nowPlaying,
              icon: const Icon(Icons.album_outlined, size: 20),
              visualDensity: VisualDensity.compact,
            ),
            if (song != null) DownloadButton(song: song),
            _MoreMenu(song: song),
            const SizedBox(width: DesktopSpacing.sm),
          ],
        ),
      ],
    );
  }

  /// Single line used by the compact bar (< mediumBreakpoint, 80 dp tall).
  Widget _buildSingleRow(
    BuildContext context, {
    required Song? song,
    required bool isPlaying,
    required bool isTransitioning,
    required AudioLevel quality,
    required bool isShuffle,
    required RepeatMode repeatMode,
    required bool liked,
    required PlayerNotifier notifier,
    required bool isNarrow,
    required double progress,
    required Duration shownPosition,
    required Duration duration,
    required double totalMs,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        const SizedBox(width: DesktopSpacing.md),
        _Cover(
          song: song,
          onTap: song == null ? null : () => _openPlayer(context),
        ),
        const SizedBox(width: DesktopSpacing.md),
        SizedBox(
          // 窄窗口比 150 少 30 dp：单行播放条在 900 dp 下已经贴着上限，再加
          // 音量入口（40 dp）会把这一行挤到溢出 13 px。标题本来就会省略号截断，
          // 让出 30 dp 比让整行溢出值得。
          width: isNarrow ? 120 : 200,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song?.name ?? '未在播放',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DesktopText.bodyStrong.copyWith(
                  color: song == null
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                song?.artistNames ?? '选择一首歌开始',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: DesktopSpacing.sm),
        if (song != null)
          IconButton(
            tooltip: liked
                ? context.l10n.commonUnlike
                : context.l10n.commonLike,
            onPressed: () =>
                unawaited(ref.read(likesProvider.notifier).toggleLike(song)),
            icon: Icon(
              liked ? Icons.favorite : Icons.favorite_border,
              size: 18,
              color: liked ? scheme.error : scheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(width: DesktopSpacing.sm),
        IconButton(
          tooltip: '随机',
          onPressed: notifier.toggleShuffle,
          icon: Icon(
            Icons.shuffle,
            size: 18,
            color: isShuffle ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
        IconButton(
          tooltip: '上一首',
          onPressed: notifier.skipToPrevious,
          icon: const Icon(Icons.skip_previous, size: 22),
        ),
        _PlayButton(
          isPlaying: isPlaying,
          isTransitioning: isTransitioning,
          enabled: song != null,
          onPressed: notifier.togglePlay,
        ),
        IconButton(
          tooltip: '下一首',
          onPressed: notifier.skipToNext,
          icon: const Icon(Icons.skip_next, size: 22),
        ),
        IconButton(
          tooltip: '循环',
          onPressed: notifier.cycleRepeatMode,
          icon: Icon(
            repeatMode == RepeatMode.one ? Icons.repeat_one : Icons.repeat,
            size: 18,
            color: repeatMode == RepeatMode.off
                ? scheme.onSurfaceVariant
                : scheme.primary,
          ),
        ),
        const SizedBox(width: DesktopSpacing.sm),
        Expanded(
          child: Row(
            children: [
              Text(
                _format(shownPosition),
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: DesktopSpacing.sm),
              Expanded(
                child: _buildSlider(
                  notifier: notifier,
                  progress: progress,
                  duration: duration,
                  totalMs: totalMs,
                ),
              ),
              const SizedBox(width: DesktopSpacing.sm),
              Text(
                _format(duration),
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              // 音量：单行播放条里必须挂在**这个** Expanded 簇里，而不是主条目的
              // 固定组里。实测 900 dp 窗口下往固定组加 40 dp 会让整行溢出 13 dp，
              // 而挂在簇里只会让中间的进度条短一点 —— 这是这一排唯一还有余量的地方。
              const VolumeControlButton(iconSize: 18, compact: true),
            ],
          ),
        ),
        if (!isNarrow) ...[
          const SizedBox(width: DesktopSpacing.sm),
          _QualityChip(quality: quality, song: song),
        ],
        if (song != null)
          CommentEntryButton(
            song: song,
            compact: true,
            iconSize: 19,
            showCount: !isNarrow,
          ),
        IconButton(
          tooltip: '歌词',
          onPressed: () {
            if (isNarrow) {
              pushPlayerOnce(context);
            } else {
              ref.read(desktopPanelTabProvider.notifier).state =
                  DesktopPanelTab.lyrics;
            }
          },
          icon: const Icon(Icons.lyrics_outlined, size: 19),
        ),
        IconButton(
          tooltip: '播放队列',
          onPressed: () {
            if (isNarrow) {
              context.push('/queue');
            } else {
              ref.read(desktopPanelTabProvider.notifier).state =
                  DesktopPanelTab.queue;
            }
          },
          icon: const Icon(Icons.queue_music, size: 20),
        ),
        if (song != null) DownloadButton(song: song),
        _MoreMenu(song: song),
        const SizedBox(width: DesktopSpacing.sm),
      ],
    );
  }

  /// One seek implementation shared by both shapes.
  ///
  /// `Slider` reports a 0..1 fraction, **not** milliseconds. The bar used to
  /// call `value.round()`, i.e. "seek to 0.5 ms", which is why releasing the
  /// thumb restarted the track from zero. The drag also keeps its own value
  /// until the seek resolves, otherwise the thumb snaps back for one frame.
  Widget _buildSlider({
    required PlayerNotifier notifier,
    required double progress,
    required Duration duration,
    required double totalMs,
  }) {
    return AppSlider(
      value: progress,
      onChangeStart: duration.inMilliseconds <= 0
          ? null
          : (value) => setState(() {
              _seeking = true;
              _seekValue = value * totalMs;
            }),
      onChanged: duration.inMilliseconds <= 0
          ? null
          : (value) => setState(() => _seekValue = value * totalMs),
      onChangeEnd: duration.inMilliseconds <= 0
          ? null
          : (value) async {
              final target = Duration(milliseconds: (value * totalMs).round());
              setState(() {
                _seeking = true;
                _seekValue = target.inMilliseconds.toDouble();
              });
              await notifier.seek(target);
              if (!mounted) return;
              setState(() => _seeking = false);
            },
    );
  }

  void _openPlayer(BuildContext context) {
    pushPlayerOnce(context);
  }

  String _format(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _TransportButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final double size;
  final bool active;
  final VoidCallback onPressed;

  const _TransportButton({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.onPressed,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: size,
        color: active ? scheme.primary : scheme.onSurfaceVariant,
      ),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _Cover extends StatelessWidget {
  final Song? song;
  final VoidCallback? onTap;
  final double size;

  const _Cover({required this.song, this.onTap, this.size = 52});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: song == null ? '' : context.l10n.desktopOpenPlayer,
      child: InkWell(
        onTap: onTap,
        borderRadius: DesktopRadii.smAll,
        child: ClipRRect(
          borderRadius: DesktopRadii.smAll,
          child: SizedBox(
            width: size,
            height: size,
            child: song?.coverUrl != null
                ? DesktopNetworkImage(
                    url: song!.coverUrl!,
                    cacheWidth: 192,
                    placeholder: _placeholder(scheme),
                    error: _placeholder(scheme),
                  )
                : _placeholder(scheme),
          ),
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme scheme) {
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.music_note, size: 22, color: scheme.onSurfaceVariant),
    );
  }
}

class _PlayButton extends StatelessWidget {
  final bool isPlaying;
  final bool isTransitioning;
  final bool enabled;
  final VoidCallback onPressed;
  final double size;

  const _PlayButton({
    required this.isPlaying,
    required this.isTransitioning,
    required this.enabled,
    required this.onPressed,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.xs),
      child: Tooltip(
        message: isPlaying ? context.l10n.playerPause : context.l10n.playerPlay,
        child: SizedBox(
          width: size,
          height: size,
          child: Material(
            color: enabled ? scheme.primary : scheme.surfaceContainerHighest,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled ? onPressed : null,
              child: Center(
                child: isTransitioning
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onPrimary,
                        ),
                      )
                    : Icon(
                        isPlaying ? Icons.pause : Icons.play_arrow,
                        size: size * 0.6,
                        color: enabled
                            ? scheme.onPrimary
                            : scheme.onSurfaceVariant,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QualityChip extends StatelessWidget {
  final AudioLevel quality;
  final Song? song;

  const _QualityChip({required this.quality, required this.song});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = song == null
        ? quality.displayName
        : quality.displayNameFor(song!.platform);
    return Tooltip(
      message: '切换音质',
      child: InkWell(
        onTap: song == null ? null : () => showQualitySheet(context),
        borderRadius: BorderRadius.circular(
          DesignTokens.of(context).pillRadius,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: DesktopSpacing.sm,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            // A capsule, like every other "current value" chip in the redesign.
            color: scheme.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(
              DesignTokens.of(context).pillRadius,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.equalizer, size: 13, color: scheme.primary),
              const SizedBox(width: 4),
              Text(
                label,
                style: DesktopText.caption.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoreMenu extends ConsumerWidget {
  final Song? song;

  const _MoreMenu({required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Same four rows, same actions, same tooltip — only the menu surface now
    // comes from `showAppMenu` (one shared radius/fill/stroke for every menu in
    // the app). `Builder` gives the button's own context, which is what the menu
    // anchors to.
    return Builder(
      builder: (buttonContext) => IconButton(
        tooltip: '更多',
        icon: const Icon(Icons.more_horiz, size: 20),
        visualDensity: VisualDensity.compact,
        onPressed: () async {
          final value = await showAppMenu<String>(
            buttonContext,
            items: const [
              AppMenuItem(value: 'player', label: '打开播放页'),
              AppMenuItem(value: 'options', label: '播放设置'),
              AppMenuItem(value: 'queue', label: '加入播放队列'),
              AppMenuItem(value: 'copy', label: '复制歌曲信息'),
            ],
          );
          if (value == null || !buttonContext.mounted) return;
          switch (value) {
            case 'player':
              pushPlayerOnce(context);
              break;
            case 'options':
              unawaited(PlaybackOptionsSheet.show(context));
              break;
            case 'queue':
              if (song != null) {
                ref.read(playerProvider.notifier).addToQueue(song!);
                showSuccessSnackBar(context, '已加入播放队列');
              }
              break;
            case 'copy':
              if (song != null) {
                unawaited(
                  Clipboard.setData(
                    ClipboardData(text: '${song!.artistNames} - ${song!.name}'),
                  ),
                );
                showSuccessSnackBar(context, '已复制歌曲信息');
              }
              break;
          }
        },
      ),
    );
  }
}
