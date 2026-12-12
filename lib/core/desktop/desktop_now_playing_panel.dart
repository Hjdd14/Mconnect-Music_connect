import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/comments/presentation/widgets/comment_entry_button.dart';
import '../../features/download/presentation/widgets/download_button.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../features/player/presentation/widgets/lyrics_display.dart';
import '../../features/player/presentation/widgets/quality_bottom_sheet.dart';
import '../../features/player/presentation/widgets/volume_control.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';
import '../design/components/app_button.dart';
import '../design/components/app_slider.dart';
import '../design/components/app_surface.dart';
import '../design/design_tokens.dart';
import '../router/player_route.dart';
import 'desktop_empty_state.dart';
import 'desktop_network_image.dart';
import 'desktop_panel_provider.dart';
import 'desktop_tokens.dart';

class DesktopNowPlayingPanel extends ConsumerWidget {
  const DesktopNowPlayingPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final tab =
        ref.watch(desktopPanelTabProvider) ?? DesktopPanelTab.nowPlaying;
    final song = ref.watch(playerProvider.select((s) => s.currentSong));

    // The panel is a *page-level block*, so it takes the shared `panel` role:
    // the token's sheet radius, the token's fill (translucent in glass) and the
    // token's shadow. `blur: false` on purpose — this is a content layer, and
    // the two backdrops the app allows belong to the navigation capsule and the
    // mini player.
    return AppSurface(
      role: AppSurfaceRole.panel,
      blur: false,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              DesktopSpacing.lg,
              DesktopSpacing.md,
              DesktopSpacing.sm,
              DesktopSpacing.sm,
            ),
            child: Row(
              children: [
                Text(
                  '正在播放',
                  style: DesktopText.title.copyWith(color: scheme.onSurface),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '收起面板',
                  onPressed: () =>
                      ref.read(desktopPanelTabProvider.notifier).state = null,
                  icon: const Icon(Icons.chevron_right, size: 20),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.sm),
            child: _PanelTabs(tab: tab),
          ),
          const SizedBox(height: DesktopSpacing.sm),
          Expanded(
            // Cross-fading the three tabs keeps the panel from snapping when
            // the user flips between now-playing, lyrics and the queue.
            child: AnimatedSwitcher(
              duration: DesktopDurations.panel,
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: switch (tab) {
                DesktopPanelTab.nowPlaying =>
                  song == null
                      ? const DesktopEmptyState(
                          key: ValueKey('panel-empty'),
                          icon: Icons.music_note,
                          title: '还没有播放歌曲',
                          message: '从发现、搜索或音乐库选择一首歌',
                        )
                      : _NowPlaying(
                          key: ValueKey('panel-now-${song.id}'),
                          song: song,
                        ),
                DesktopPanelTab.lyrics => const Padding(
                  key: ValueKey('panel-lyrics'),
                  padding: EdgeInsets.fromLTRB(
                    DesktopSpacing.sm,
                    0,
                    DesktopSpacing.sm,
                    DesktopSpacing.sm,
                  ),
                  child: LyricsDisplay(),
                ),
                DesktopPanelTab.queue => const _QueuePanel(
                  key: ValueKey('panel-queue'),
                ),
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelTabs extends ConsumerWidget {
  final DesktopPanelTab tab;

  const _PanelTabs({required this.tab});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    // Segmented-control *appearance* (a capsule track with a capsule thumb),
    // built from the token radius/fill/duration. The structure stays the same —
    // three equal cells, one InkWell each — so the hit areas and the "tap a tab
    // to switch" behaviour do not change.
    final radius = BorderRadius.circular(tokens.pillRadius);
    return Container(
      height: 34,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: tokens.overlay, borderRadius: radius),
      child: Row(
        children: [
          for (final item in DesktopPanelTab.values)
            Expanded(
              child: InkWell(
                onTap: () =>
                    ref.read(desktopPanelTabProvider.notifier).state = item,
                borderRadius: radius,
                child: AnimatedContainer(
                  duration: tokens.fast,
                  curve: tokens.standardCurve,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    // A near-opaque thumb on a translucent track: the selected
                    // segment has to read as *raised*, which a 55 % fill over a
                    // 72 % track would not.
                    color: item == tab
                        ? (tokens.glass
                              ? tokens.surface.withValues(alpha: 0.92)
                              : tokens.surface)
                        : Colors.transparent,
                    borderRadius: radius,
                  ),
                  child: Text(
                    item.label,
                    style: DesktopText.caption.copyWith(
                      color: item == tab
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant,
                      fontWeight: item == tab
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The panel's "now playing" page.
///
/// Stateful because the progress slider needs its own drag state: it used to
/// call `notifier.seek()` from `onChanged`, i.e. one native seek **per pointer
/// pixel** (each one also scheduling a Hive write) and the thumb was pulled back
/// by the provider's position on every rebuild. The bar next door already had
/// the correct pattern; this copies it.
class _NowPlaying extends ConsumerStatefulWidget {
  final Song song;

  const _NowPlaying({super.key, required this.song});

  @override
  ConsumerState<_NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends ConsumerState<_NowPlaying> {
  bool _seeking = false;
  double _seekValue = 0;

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final scheme = Theme.of(context).colorScheme;

    final liked = ref.watch(
      likesProvider.select(
        (s) => s.songs.any(
          (item) => item.id == song.id && item.platform == song.platform,
        ),
      ),
    );
    final quality = ref.watch(playerProvider.select((s) => s.currentQuality));
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isTransitioning = ref.watch(
      playerProvider.select((s) => s.isTransitioning),
    );
    final notifier = ref.read(playerProvider.notifier);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        DesktopSpacing.lg,
        DesktopSpacing.sm,
        DesktopSpacing.lg,
        DesktopSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: DesktopRadii.lgAll,
              child: song.coverUrl != null
                  ? DesktopNetworkImage(
                      url: song.coverUrl!,
                      cacheWidth: 720,
                      placeholder: _coverPlaceholder(scheme),
                      error: _coverPlaceholder(scheme),
                    )
                  : _coverPlaceholder(scheme),
            ),
          ),
          const SizedBox(height: DesktopSpacing.lg),
          Text(
            song.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DesktopText.headline.copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: 4),
          Text(
            song.artistNames,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DesktopText.body.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (song.album?.name != null &&
              song.album!.name.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              song.album!.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DesktopText.caption.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: DesktopSpacing.md),
          Row(
            children: [
              InkWell(
                onTap: () => showQualitySheet(context),
                borderRadius: BorderRadius.circular(
                  DesignTokens.of(context).pillRadius,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DesktopSpacing.sm,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(
                      DesignTokens.of(context).pillRadius,
                    ),
                  ),
                  child: Text(
                    quality.displayNameFor(song.platform),
                    style: DesktopText.caption.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const Spacer(),
              // 与底部播放栏同一个位置逻辑：紧贴进度条上方那一排。
              CommentEntryButton(song: song, compact: true, iconSize: 20),
              IconButton(
                tooltip: liked ? '取消喜欢' : '喜欢',
                onPressed: () => unawaited(
                  ref.read(likesProvider.notifier).toggleLike(song),
                ),
                icon: Icon(
                  liked ? Icons.favorite : Icons.favorite_border,
                  size: 20,
                  color: liked ? scheme.error : scheme.onSurfaceVariant,
                ),
              ),
              DownloadButton(song: song),
            ],
          ),
          const SizedBox(height: DesktopSpacing.md),
          AppSlider(
            value: _seeking
                ? (duration.inMilliseconds > 0
                      ? (_seekValue / duration.inMilliseconds).clamp(0.0, 1.0)
                      : 0)
                : (duration.inMilliseconds > 0
                      ? (position.inMilliseconds / duration.inMilliseconds)
                            .clamp(0.0, 1.0)
                      : 0),
            onChangeStart: duration.inMilliseconds <= 0
                ? null
                : (value) => setState(() {
                    _seeking = true;
                    _seekValue = value * duration.inMilliseconds;
                  }),
            onChanged: duration.inMilliseconds <= 0
                ? null
                : (value) => setState(
                    () => _seekValue = value * duration.inMilliseconds,
                  ),
            onChangeEnd: duration.inMilliseconds <= 0
                ? null
                : (value) async {
                    final target = Duration(
                      milliseconds: (value * duration.inMilliseconds).round(),
                    );
                    setState(() {
                      _seeking = true;
                      _seekValue = target.inMilliseconds.toDouble();
                    });
                    await notifier.seek(target);
                    if (!mounted) return;
                    setState(() => _seeking = false);
                  },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _format(
                  _seeking
                      ? Duration(milliseconds: _seekValue.round())
                      : position,
                ),
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                _format(duration),
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: DesktopSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: '上一首',
                onPressed: notifier.skipToPrevious,
                icon: const Icon(Icons.skip_previous, size: 24),
              ),
              const SizedBox(width: DesktopSpacing.md),
              // The button used to hardcode `Icons.play_arrow`: a paused track
              // and a playing track looked identical here, and this panel is the
              // surface a desktop user stares at while listening.
              SizedBox(
                width: 44,
                height: 44,
                child: Tooltip(
                  message: isPlaying ? '暂停' : '播放',
                  child: Material(
                    color: scheme.primary,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: notifier.togglePlay,
                      child: Center(
                        child: isTransitioning
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.onPrimary,
                                ),
                              )
                            : Icon(
                                isPlaying ? Icons.pause : Icons.play_arrow,
                                size: 26,
                                color: scheme.onPrimary,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: DesktopSpacing.md),
              IconButton(
                tooltip: '下一首',
                onPressed: notifier.skipToNext,
                icon: const Icon(Icons.skip_next, size: 24),
              ),
            ],
          ),
          const SizedBox(height: DesktopSpacing.md),
          // 面板是"竖向有地方"的那一侧：滑条常驻，不用 hover 才出现。
          Row(
            children: [
              Text(
                context.l10n.playerVolume,
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              VolumeControl.expanded(sliderWidth: 150),
            ],
          ),
          const SizedBox(height: DesktopSpacing.sm),
          // `expand` keeps the full-width action the `OutlinedButton.icon` had
          // (the column stretches its children).
          AppButton(
            variant: AppButtonVariant.outline,
            expand: true,
            label: '沉浸播放',
            icon: Icons.open_in_full,
            onPressed: () => pushPlayerOnce(context),
          ),
        ],
      ),
    );
  }

  Widget _coverPlaceholder(ColorScheme scheme) {
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.music_note, size: 64, color: scheme.onSurfaceVariant),
    );
  }

  String _format(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _QueuePanel extends ConsumerWidget {
  const _QueuePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final queue = ref.watch(playerProvider.select((s) => s.playlist));
    final currentIndex = ref.watch(
      playerProvider.select((s) => s.currentIndex),
    );
    final notifier = ref.read(playerProvider.notifier);

    if (queue.isEmpty) {
      return const DesktopEmptyState(
        icon: Icons.queue_music,
        title: '队列是空的',
        message: '播放歌曲，或在歌曲菜单里加入播放队列',
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.lg),
          child: Row(
            children: [
              Text(
                '共 ${queue.length} 首',
                style: DesktopText.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              AppButton(
                variant: AppButtonVariant.ghost,
                label: '清空',
                onPressed: () => notifier.clearQueue(),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(
              DesktopSpacing.sm,
              0,
              DesktopSpacing.sm,
              DesktopSpacing.sm,
            ),
            itemCount: queue.length,
            itemBuilder: (context, index) {
              final song = queue[index];
              final selected = index == currentIndex;
              final tokens = DesignTokens.of(context);
              final radius = BorderRadius.circular(tokens.tileRadius);
              return Material(
                // Same selected treatment as the sidebar rail and `AppChip`.
                color: selected
                    ? (tokens.glass
                          ? scheme.primaryContainer.withValues(alpha: 0.78)
                          : scheme.primaryContainer)
                    : Colors.transparent,
                borderRadius: radius,
                child: InkWell(
                  onTap: () => notifier.playAtIndex(index),
                  borderRadius: radius,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DesktopSpacing.sm,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.all(DesktopRadii.xs),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: song.coverUrl != null
                                ? DesktopNetworkImage(
                                    url: song.coverUrl!,
                                    cacheWidth: 100,
                                    placeholder: _miniPlaceholder(scheme),
                                    error: _miniPlaceholder(scheme),
                                  )
                                : _miniPlaceholder(scheme),
                          ),
                        ),
                        const SizedBox(width: DesktopSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                song.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DesktopText.caption.copyWith(
                                  color: selected
                                      ? scheme.onPrimaryContainer
                                      : scheme.onSurface,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                              Text(
                                song.artistNames,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DesktopText.caption.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '移出队列',
                          onPressed: () =>
                              notifier.removeFromQueue(song.dedupeKey),
                          icon: Icon(
                            Icons.close,
                            size: 15,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _miniPlaceholder(ColorScheme scheme) {
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.music_note, size: 16, color: scheme.onSurfaceVariant),
    );
  }
}
