import 'dart:async';

// Flutter 3.47.5 在 material.dart 中新增了 `RepeatMode`
// (src/widgets/repeating_animation_builder.dart)，与本项目的
// `RepeatMode` 枚举（player_provider.dart）命名冲突。此处隐藏 Flutter 的
// 版本，使 `RepeatMode` 唯一解析到本项目定义。
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../../core/design/components/app_slider.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/diagnostics/diagnostics_service.dart';
import '../../../../core/platform/haptics.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../models/platform_type.dart';
import '../../../../lyrics/lyrics_display_settings.dart';
import '../../../../models/song.dart';
import '../../../comments/presentation/widgets/comment_entry_button.dart';
import '../../../comments/presentation/widgets/comments_sheet.dart';
import '../../../download/presentation/widgets/download_button.dart';
import '../../../library/presentation/providers/likes_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/lyrics_display.dart';
import '../widgets/playback_options_sheet.dart';
import '../widgets/playlist_picker_sheet.dart';
import '../widgets/quality_bottom_sheet.dart';
import '../widgets/volume_control.dart';
import '../../../../core/utils/snackbar_helper.dart';
import '../../../../l10n/l10n.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  bool _showLyrics = false;

  /// `/queue` 的 push 是否在途（见 onSelected 里 play_queue 分支的说明）。
  bool _queuePushInFlight = false;
  bool _isSeeking = false;
  double _dismissDragDistance = 0;
  Timer? _positionTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  void _syncProgressFromProvider({bool notify = false}) {
    if (_isSeeking) return;
    final playerState = ref.read(playerProvider);
    final newPos = playerState.position;
    final newDur = playerState.duration;
    if (newPos == _position && newDur == _duration) return;

    if (notify) {
      if (!mounted) return;
      setState(() {
        _position = newPos;
        _duration = newDur;
      });
      return;
    }

    _position = newPos;
    _duration = newDur;
  }

  @override
  void initState() {
    super.initState();
    _syncProgressFromProvider();
    _positionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _syncProgressFromProvider(notify: true);
    });
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _returnToSource() {
    final from = GoRouterState.of(context).uri.queryParameters['from'];
    final hasValidSource =
        from != null &&
        from.isNotEmpty &&
        Uri.tryParse(from)?.path != '/player';
    DiagnosticsService.instance.record(
      'navigation',
      'close_player',
      data: {
        'from': from,
        'can_pop': context.canPop(),
        'has_valid_source': hasValidSource,
      },
    );
    if (context.canPop()) {
      context.pop();
    } else if (hasValidSource) {
      context.go(from);
    } else {
      context.go('/');
    }
  }

  void _handleDismissDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    if (delta > 0) {
      _dismissDragDistance += delta;
    }
  }

  void _handleDismissDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final shouldDismiss = _dismissDragDistance > 96 || velocity > 700;
    _dismissDragDistance = 0;
    if (shouldDismiss) {
      _returnToSource();
    }
  }

  void _toggleLyrics() {
    setState(() => _showLyrics = !_showLyrics);
  }

  /// Vertical space left for the slider + transport row when the lyrics view is
  /// open. The title/artist/quality block is hidden in that mode (as on NetEase
  /// Cloud Music), so the lyrics can use almost the whole body.
  static const double _lyricsModeReserve = 330;

  /// Press/focus ink alpha for the circular play button.
  ///
  /// 14 % is the same strength [AppButton] uses for its press overlay, so the
  /// brand disc does not invent a second feedback language. In the glass style the
  /// ink is [DesignTokens.glassHighlight] instead — that is the style's own
  /// "light on glass" colour, and a white overlay is what a glass surface expects.
  static const double _playOverlayAlpha = 0.14;

  /// 把播放错误提示给用户（Wave 0-A / item 1）。
  ///
  /// `PlayerState.error` 有 14 处赋值但修复前没有任何 widget 读它。去重状态是
  /// 共享的 [playbackErrorDeduper]：`/player` 压在 shell 上时本页与 mini player
  /// 同时活着，各弹一条就是同一个错误弹两次。
  void _announcePlaybackError(String? error) {
    if (error == null || error.isEmpty) {
      playbackErrorDeduper.shouldAnnounce(null);
      return;
    }
    if (!playbackErrorDeduper.shouldAnnounce(error)) return;
    showErrorSnackBar(context, error);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(playerProvider.select((s) => s.error), (_, next) {
      _announcePlaybackError(next);
    });
    // Only watch stable fields; position/duration read via Timer
    final song = ref.watch(playerProvider.select((s) => s.currentSong));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final currentQuality = ref.watch(
      playerProvider.select((s) => s.currentQuality),
    );
    final isShuffle = ref.watch(playerProvider.select((s) => s.isShuffle));
    final repeatMode = ref.watch(playerProvider.select((s) => s.repeatMode));
    final isTransitioning = ref.watch(
      playerProvider.select((s) => s.isTransitioning),
    );
    // 跨源换源生效时才有值（Wave 1-A 来源角标）。
    final sourcePlatform = ref.watch(
      playerProvider.select((s) => s.sourcePlatform),
    );
    final likedSongs = ref.watch(likesProvider.select((s) => s.songs));
    final notifier = ref.read(playerProvider.notifier);
    final position = _position;
    final duration = _duration;
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: _handleDismissDragUpdate,
      onVerticalDragEnd: _handleDismissDragEnd,
      onVerticalDragCancel: () => _dismissDragDistance = 0,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: context.l10n.playerCollapse,
            icon: const Icon(Icons.keyboard_arrow_down),
            onPressed: _returnToSource,
          ),
          title: Text(context.l10n.playerNowPlaying),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: _showLyrics
                  ? context.l10n.playerToggleArtwork
                  : context.l10n.playerToggleLyrics,
              icon: Icon(
                _showLyrics ? Icons.album : Icons.lyrics_outlined,
                size: 22,
              ),
              onPressed: song == null ? null : _toggleLyrics,
            ),
            if (song != null)
              IconButton(
                tooltip: context.l10n.playerLike,
                icon: Icon(
                  likedSongs.any(
                        (s) => s.id == song.id && s.platform == song.platform,
                      )
                      ? Icons.favorite
                      : Icons.favorite_border,
                ),
                color:
                    likedSongs.any(
                      (s) => s.id == song.id && s.platform == song.platform,
                    )
                    ? Colors.red
                    : null,
                onPressed: () async {
                  AppHaptics.tap(context);
                  final result = await ref
                      .read(likesProvider.notifier)
                      .toggleLike(song);
                  if (!context.mounted) return;
                  showInfoSnackBar(
                    context,
                    result
                        ? context.l10n.playerAddedToLikes
                        : context.l10n.playerRemovedFromLikes,
                  );
                },
              ),
            if (song != null) DownloadButton(song: song),
            // 评论入口（设置里关掉评论、或平台不支持评论时，按钮自己渲染成空）。
            if (song != null) CommentEntryButton(song: song),
            // 音量：只放图标，滑条在弹窗里。**不能**塞进正文那一排 —— 全屏页正文
            // 是 SingleChildScrollView，在 800x600 下只差 20dp 就会变得可滚动，
            // 而可滚动会让纵向下滑关闭手势被滚动视图抢走（widget_test 的
            // 「swipe down 关闭」用例正是这条护栏）。
            const VolumeControlButton(iconSize: 20, compact: true),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              // "Menu opened" feedback. The app's *long-press* song menu lives in
              // the shared `showSongActionsMenu` entry point
              // (core/share/song_actions.dart), which is not part of this batch;
              // the one menu this screen owns opens on tap, and it gets the same
              // selection click so both menus feel alike.
              onOpened: () => AppHaptics.select(context),
              onSelected: (value) {
                if (song == null) return;
                switch (value) {
                  case 'add_to_queue':
                    ref.read(playerProvider.notifier).addToQueue(song);
                    showSuccessSnackBar(
                      context,
                      context.l10n.playerAddedToQueue,
                    );
                    break;
                  case 'copy_name':
                    final text = '${song.artistNames} - ${song.name}';
                    Clipboard.setData(ClipboardData(text: text));
                    showSuccessSnackBar(
                      context,
                      context.l10n.playerSongInfoCopied,
                    );
                    break;
                  case 'add_to_playlist':
                    _showPlaylistPicker(context, song);
                    break;
                  case 'comments':
                    showCommentsSheet(context, song);
                    break;
                  case 'playback_options':
                    PlaybackOptionsSheet.show(context);
                    break;
                  case 'play_queue':
                    // Wave 1-A：只加这一处入口，`/queue` 页面由 W1-D 新建。
                    //
                    // ⚠️ 防重入是**功能性**的，不是体验优化。go_router 14.8.1 的
                    // pageKey 由匹配路径生成（`ValueKey(newMatchedPath)`），同一
                    // 路径 push 两次（前一个 /queue 还在退场时菜单又被点开）会
                    // 产生两个相同 LocalKey 的 page，Flutter Navigator 抛
                    // `_debugCheckDuplicatedPageKeys`
                    // （navigator.dart:4096 '!keyReservation.contains(key)'），
                    // push 静默失败、导航 overlay 进入坏状态 —— 真机表现为
                    // 「点过队列后整页按钮全部失效」，音乐还在播（2026-10-10，
                    // 设备日志两次抓到同一断言）。push 的 future 在页面退出时
                    // 完成，用它互斥最简单且无状态泄漏。
                    if (!_queuePushInFlight) {
                      _queuePushInFlight = true;
                      unawaited(
                        context.push('/queue').whenComplete(() {
                          _queuePushInFlight = false;
                        }),
                      );
                    }
                    break;
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'play_queue',
                  child: ListTile(
                    leading: const Icon(Icons.queue_music),
                    title: const Text('播放队列'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'playback_options',
                  child: ListTile(
                    leading: const Icon(Icons.tune),
                    title: Text(context.l10n.playerPlaybackSettings),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'add_to_playlist',
                  child: ListTile(
                    leading: const Icon(Icons.playlist_add),
                    title: Text(context.l10n.playerAddToPlatformPlaylist),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'comments',
                  child: ListTile(
                    leading: const Icon(Icons.mode_comment_outlined),
                    title: Text(context.l10n.commentsTitle),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'add_to_queue',
                  child: ListTile(
                    leading: const Icon(Icons.queue_music),
                    title: Text(context.l10n.playerAddToQueue),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'copy_name',
                  child: ListTile(
                    leading: const Icon(Icons.copy),
                    title: Text(context.l10n.playerCopySongInfo),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ],
        ),
        body: song == null
            ? Center(child: Text(context.l10n.playerNotPlaying))
            : LayoutBuilder(
                builder: (context, constraints) {
                  final artworkSize = constraints.maxHeight < 620
                      ? 220.0
                      : 280.0;
                  // The lyrics panel gets whatever is left after the rest of the
                  // column, capped so it never grows unbounded on a tall screen and
                  // floored so it stays usable on a short one.
                  //
                  // This used to be a flat 400 dp (or 58 % of the height, whichever
                  // was smaller). On the reporter's ~736 dp-tall device that pushed
                  // the whole column past the viewport by ~21 dp, and because the
                  // `SingleChildScrollView` starts at offset 0 the shortfall was cut
                  // off at the *bottom* — the shuffle/previous/play/next/repeat row
                  // sank below the screen when lyrics were opened.
                  //
                  // The panel's content is a `ListView`, so shrinking it is safe.
                  // One fixed middle-slot height for BOTH modes. Closing the
                  // lyrics used to change the column's total height (title block
                  // reappeared, the switcher held a 228 dp lyrics child while
                  // swapping in a 220 dp artwork), and the centered column
                  // reflowed the whole transport row — the "jumps down then
                  // settles" glitch. With a constant slot the controls below
                  // never move, during the animation or after it.
                  final middleHeight =
                      (constraints.maxHeight - _lyricsModeReserve)
                          .clamp(artworkSize + 8, constraints.maxHeight)
                          .toDouble();
                  // The artwork branch also carries the title / artist / quality
                  // block, so its square is sized to leave room for them inside
                  // the fixed slot.
                  final artworkSlotSize = (middleHeight - 144)
                      .clamp(64.0, artworkSize)
                      .toDouble();
                  return GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _toggleLyrics,
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const SizedBox(height: 12),
                              // Album art or Lyrics with crossfade. Both branches
                              // live in the same fixed-height slot; the title /
                              // artist / quality block moved INTO the artwork
                              // branch so it fades with the artwork instead of
                              // being inserted into the column on toggle.
                              SizedBox(
                                height: middleHeight,
                                width: double.infinity,
                                child: GestureDetector(
                                  key: const ValueKey('player_middle_toggle'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _toggleLyrics,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 300),
                                    child: _showLyrics
                                        ? SizedBox(
                                            key: const ValueKey(
                                              'player_lyrics_panel',
                                            ),
                                            height: middleHeight,
                                            width: double.infinity,
                                            child: Stack(
                                              children: [
                                                const Positioned.fill(
                                                  child: LyricsDisplay(
                                                    billboard: true,
                                                  ),
                                                ),
                                                const Positioned(
                                                  left: 0,
                                                  bottom: 0,
                                                  child:
                                                      _PlayerTranslationToggle(),
                                                ),
                                              ],
                                            ),
                                          )
                                        : Column(
                                            key: const ValueKey(
                                              'player_artwork_mode',
                                            ),
                                            mainAxisSize: MainAxisSize.min,
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              SizedBox(
                                                key: const ValueKey(
                                                  'player_artwork_panel',
                                                ),
                                                width: artworkSlotSize,
                                                height: artworkSlotSize,
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  child: song.coverUrl != null
                                                      ? CachedNetworkImage(
                                                          imageUrl:
                                                              song.coverUrl!,
                                                          width:
                                                              artworkSlotSize,
                                                          height:
                                                              artworkSlotSize,
                                                          memCacheWidth:
                                                              (artworkSlotSize *
                                                                      2)
                                                                  .round(),
                                                          fit: BoxFit.cover,
                                                          placeholder: (_, _) => Container(
                                                            width:
                                                                artworkSlotSize,
                                                            height:
                                                                artworkSlotSize,
                                                            color:
                                                                AppColors.placeholder(
                                                                  context,
                                                                ),
                                                            child: const Icon(
                                                              Icons.music_note,
                                                              size: 80,
                                                            ),
                                                          ),
                                                          errorWidget: (_, _, _) => Container(
                                                            width:
                                                                artworkSlotSize,
                                                            height:
                                                                artworkSlotSize,
                                                            color:
                                                                AppColors.placeholder(
                                                                  context,
                                                                ),
                                                            child: const Icon(
                                                              Icons.music_note,
                                                              size: 80,
                                                            ),
                                                          ),
                                                        )
                                                      : Container(
                                                          width:
                                                              artworkSlotSize,
                                                          height:
                                                              artworkSlotSize,
                                                          color:
                                                              AppColors.placeholder(
                                                                context,
                                                              ),
                                                          child: Icon(
                                                            Icons.music_note,
                                                            size: 80,
                                                            color:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .colorScheme
                                                                    .outline,
                                                          ),
                                                        ),
                                                ),
                                              ),
                                              const SizedBox(height: 20),
                                              AnimatedSwitcher(
                                                duration: const Duration(
                                                  milliseconds: 300,
                                                ),
                                                child: Text(
                                                  song.name,
                                                  key: ValueKey(song.id),
                                                  style: const TextStyle(
                                                    fontSize: 20,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              AnimatedSwitcher(
                                                duration: const Duration(
                                                  milliseconds: 300,
                                                ),
                                                child: Text(
                                                  song.artistNames,
                                                  key: ValueKey(
                                                    '${song.id}_artist',
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .outline,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                ),
                                              ),
                                              if (sourcePlatform != null &&
                                                  sourcePlatform !=
                                                      song.platform) ...[
                                                const SizedBox(height: 6),
                                                _SourceBadge(
                                                  platform: sourcePlatform,
                                                ),
                                              ],
                                              const SizedBox(height: 10),
                                              // Quality badge
                                              GestureDetector(
                                                onTap: () =>
                                                    showQualitySheet(context),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 4,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .primaryContainer
                                                        .withValues(alpha: 0.5),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        Icons.equalizer,
                                                        size: 14,
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .primary,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        currentQuality
                                                            .displayNameFor(
                                                              song.platform,
                                                            ),
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: Theme.of(
                                                            context,
                                                          ).colorScheme.primary,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 2),
                                                      Icon(
                                                        Icons
                                                            .keyboard_arrow_down,
                                                        size: 14,
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .primary,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              // Progress bar. `AppSlider` is the shared skin
                              // (48 dp row, 4 dp track, token colours); the callbacks
                              // and the `duration == 0 -> max 1` guard are unchanged.
                              AppSlider(
                                value: duration.inMilliseconds > 0
                                    ? position.inMilliseconds.toDouble().clamp(
                                        0,
                                        duration.inMilliseconds.toDouble(),
                                      )
                                    : 0,
                                max: duration.inMilliseconds > 0
                                    ? duration.inMilliseconds.toDouble()
                                    : 1,
                                onChangeStart: (_) {
                                  setState(() => _isSeeking = true);
                                },
                                onChanged: (v) {
                                  setState(() {
                                    _position = Duration(
                                      milliseconds: v.toInt(),
                                    );
                                  });
                                },
                                onChangeEnd: (v) {
                                  final target = Duration(
                                    milliseconds: v.toInt(),
                                  );
                                  setState(() {
                                    _isSeeking = false;
                                    _position = target;
                                  });
                                  unawaited(notifier.seek(target));
                                },
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      _formatDuration(position),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    Text(
                                      _formatDuration(duration),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              // Controls
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  IconButton(
                                    // Icon-only controls carry a `tooltip`: it is
                                    // the screen reader's label as well as the
                                    // desktop hover hint, and the transport row
                                    // previously exposed none of them.
                                    tooltip: context.l10n.playerShuffle,
                                    icon: Icon(
                                      Icons.shuffle,
                                      size: 22,
                                      color: isShuffle
                                          ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                          : Theme.of(context)
                                                .colorScheme
                                                .outline,
                                    ),
                                    onPressed: notifier.toggleShuffle,
                                  ),
                                  IconButton(
                                    tooltip: context.l10n.playerPrevious,
                                    icon: const Icon(
                                      Icons.skip_previous,
                                      size: 32,
                                    ),
                                    onPressed: () {
                                      AppHaptics.tap(context);
                                      notifier.skipToPrevious();
                                    },
                                  ),
                                  AnimatedScale(
                                    scale: isPlaying ? 1.0 : 0.9,
                                    duration: const Duration(milliseconds: 200),
                                    // The circular disc stays (it is the brand
                                    // element). It used to be a bare
                                    // `Container(shape: circle, color: primary)`
                                    // around an IconButton, which meant the ink was
                                    // painted on the page behind the disc and the
                                    // press read as Material's default white splash.
                                    // A `Material` with the same circle gives the ink
                                    // a plane *on* the disc, and the overlay/focus
                                    // colours now come from the tokens.
                                    child: Material(
                                      color: scheme.primary,
                                      shape: const CircleBorder(),
                                      clipBehavior: Clip.antiAlias,
                                      child: isTransitioning
                                          ? const SizedBox(
                                              width: 52,
                                              height: 52,
                                              child: Padding(
                                                padding: EdgeInsets.all(14),
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2.5,
                                                      color: AppColors.onBrand,
                                                    ),
                                              ),
                                            )
                                          : Tooltip(
                                              message: isPlaying
                                                  ? context.l10n.playerPause
                                                  : context.l10n.playerPlay,
                                              // Not an IconButton: its default
                                              // padding/min-size differ from the
                                              // 52 dp disc and the pause glyph
                                              // was visibly off-centre. A fixed
                                              // square + Center makes both icons
                                              // concentric by construction.
                                              child: InkWell(
                                                customBorder:
                                                    const CircleBorder(),
                                                onTap: () {
                                                  AppHaptics.tap(context);
                                                  unawaited(
                                                    notifier.togglePlay(),
                                                  );
                                                },
                                                highlightColor: tokens.glass
                                                    ? tokens.glassHighlight
                                                    : scheme.onPrimary.withValues(
                                                        alpha:
                                                            _playOverlayAlpha,
                                                      ),
                                                splashColor: tokens.glass
                                                    ? tokens.glassHighlight
                                                    : scheme.onPrimary.withValues(
                                                        alpha:
                                                            _playOverlayAlpha,
                                                      ),
                                                focusColor: scheme.onPrimary
                                                    .withValues(alpha: 0.18),
                                                child: SizedBox.square(
                                                  dimension: 52,
                                                  child: Center(
                                                    child: Icon(
                                                      isPlaying
                                                          ? Icons.pause
                                                          : Icons.play_arrow,
                                                      size: 36,
                                                      color: scheme.onPrimary,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: context.l10n.playerNext,
                                    icon: const Icon(Icons.skip_next, size: 32),
                                    onPressed: () {
                                      AppHaptics.tap(context);
                                      notifier.skipToNext();
                                    },
                                  ),
                                  IconButton(
                                    tooltip: context.l10n.playerRepeat,
                                    icon: Icon(
                                      repeatMode == RepeatMode.one
                                          ? Icons.repeat_one
                                          : Icons.repeat,
                                      size: 24,
                                      color: repeatMode == RepeatMode.off
                                          ? Theme.of(context)
                                                .colorScheme
                                                .outline
                                          : Theme.of(context)
                                                .colorScheme
                                                .primary,
                                    ),
                                    onPressed: notifier.cycleRepeatMode,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Future<void> _showPlaylistPicker(BuildContext context, Song song) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      enableDrag: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => PlaylistPickerSheet(song: song),
    );
    if (!context.mounted) return;
    if (ok == true) {
      showSuccessSnackBar(context, context.l10n.playerAddedToPlaylist);
    } else if (ok == false) {
      showErrorSnackBar(
        context,
        context.l10n.playerAddToPlaylistFailed,
        // 加歌单失败多半是网络/会话抖动，重试就是重新打开同一个选择器；
        // 没有这个按钮时用户只能关掉播放页再进来一遍。
        action: SnackBarAction(
          label: context.l10n.commonRetry,
          onPressed: () {
            if (!context.mounted) return;
            unawaited(_showPlaylistPicker(context, song));
          },
        ),
      );
    }
  }
}

/// NetEase-style "译" toggle at the bottom-left of the full-page lyrics.
///
/// Toggles between bilingual and original via the existing display-mode
/// preference, so the choice is shared with the lyrics settings page.
class _PlayerTranslationToggle extends ConsumerWidget {
  const _PlayerTranslationToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(lyricsDisplayModeProvider);
    final enabled = mode != LyricsDisplayMode.original;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Tooltip(
        message: enabled ? '隐藏译文' : '显示译文',
        child: InkWell(
          key: const ValueKey('player_lyrics_translation_toggle'),
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            ref
                .read(lyricsDisplayModeProvider.notifier)
                .setMode(
                  enabled
                      ? LyricsDisplayMode.original
                      : LyricsDisplayMode.bilingual,
                );
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: enabled ? scheme.primaryContainer : Colors.transparent,
              border: Border.all(
                color: enabled ? scheme.primary : scheme.outlineVariant,
              ),
            ),
            child: Text(
              '译',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: enabled
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 「已换源 · 来自 QQ音乐」来源角标（Wave 1-A）。
///
/// 只在**换源真的生效**时出现（`state.sourcePlatform` 非空且不同于当前曲目的
/// 平台）——降档重试仍然算原平台，不显示角标。
class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.platform});

  final PlatformType platform;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('player_source_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '已换源 · 来自 ${platform.displayName}',
        style: TextStyle(fontSize: 12, color: scheme.onTertiaryContainer),
      ),
    );
  }
}
