import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design/components/app_menu.dart';
import '../../../../core/desktop/desktop_empty_state.dart';
import '../../../../core/desktop/desktop_page_scaffold.dart';
import '../../../../core/desktop/desktop_song_table.dart';
import '../../../../core/desktop/desktop_tokens.dart';
import '../../../../core/utils/snackbar_helper.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/song.dart';
import '../../../library/presentation/providers/likes_provider.dart';
import '../providers/player_provider.dart';

/// Desktop play queue (`/queue`).
///
/// Reordering/removal/clear are the existing [PlayerNotifier] queue API — this
/// page owns no queue semantics, only the desktop presentation of them.
///
/// ## Right-click menu and multi-select
///
/// A desktop queue has no long-press affordance, so the per-row actions live in
/// a context menu at the pointer (`showAppMenu`, the shared menu surface) and a
/// Ctrl/Shift selection with a batch bar, mirroring the shared
/// [DesktopSongTable]. The selection is keyed by **index**, not by song: a queue
/// may legitimately hold the same track twice, so the position is the identity
/// here. Any mutation (reorder, batch removal, plain play) clears it.
class QueueDesktopPage extends ConsumerStatefulWidget {
  const QueueDesktopPage({super.key});

  @override
  ConsumerState<QueueDesktopPage> createState() => _QueueDesktopPageState();
}

class _QueueDesktopPageState extends ConsumerState<QueueDesktopPage> {
  /// Selected row indices. A queue can hold one song twice, so indices (not
  /// song ids) are the only honest identity.
  final Set<int> _selected = <int>{};

  /// Anchor for Shift-range selection.
  int? _anchor;

  void _clearSelection() {
    if (_selected.isEmpty) return;
    setState(() {
      _selected.clear();
      _anchor = null;
    });
  }

  /// Ctrl/Cmd toggles, Shift extends from the anchor, a plain click plays.
  void _handleRowTap(int index, Song song) {
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isMetaPressed) {
      setState(() {
        if (!_selected.remove(index)) _selected.add(index);
        _anchor = index;
      });
      return;
    }
    if (keyboard.isShiftPressed && _anchor != null) {
      final start = _anchor! < index ? _anchor! : index;
      final end = _anchor! < index ? index : _anchor!;
      setState(() {
        for (var i = start; i <= end; i++) {
          _selected.add(i);
        }
      });
      return;
    }
    _clearSelection();
    unawaited(ref.read(playerProvider.notifier).playAtIndex(index));
  }

  /// Removes every selected row in one pass.
  ///
  /// `removeFromQueue` takes a dedupe key and drops **all** of its occurrences,
  /// which is the same contract the per-row ✕ has; the keys are de-duplicated
  /// here so two selected rows of the same song do not remove twice.
  void _removeSelected() {
    final playlist = ref.read(playerProvider).playlist;
    final keys = <String>{
      for (final index in _selected)
        if (index >= 0 && index < playlist.length) playlist[index].dedupeKey,
    };
    if (keys.isEmpty) {
      _clearSelection();
      return;
    }
    _clearSelection();
    for (final key in keys) {
      unawaited(ref.read(playerProvider.notifier).removeFromQueue(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final queue = ref.watch(playerProvider.select((s) => s.playlist));
    final currentIndex = ref.watch(
      playerProvider.select((s) => s.currentIndex),
    );
    final notifier = ref.read(playerProvider.notifier);

    // A reorder or an external queue change invalidates index-based selection.
    if (_selected.isNotEmpty && _selected.any((i) => i >= queue.length)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _clearSelection();
      });
    }

    var total = Duration.zero;
    for (final song in queue) {
      total += song.duration;
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scheme.surface, scheme.surfaceContainerLow],
          ),
        ),
        child: DesktopPageScaffold(
          title: '播放队列',
          subtitle: queue.isEmpty
              ? '队列是空的'
              : '共 ${queue.length} 首 · 总时长 ${formatDesktopTotalDuration(total)}',
          leading: IconButton(
            tooltip: '返回',
            onPressed: () => _close(context),
            icon: const Icon(Icons.arrow_back, size: 20),
          ),
          actions: [
            if (queue.isNotEmpty)
              TextButton.icon(
                onPressed: () => unawaited(_confirmClear(context, ref)),
                icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                label: const Text('清空队列'),
              ),
          ],
          child: queue.isEmpty
              ? DesktopEmptyState(
                  icon: Icons.queue_music,
                  title: '队列是空的',
                  message: '播放歌曲，或在歌曲菜单里选「加入播放队列」',
                  action: FilledButton(
                    onPressed: () => context.go('/'),
                    child: const Text('去发现音乐'),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final showAlbum =
                        constraints.maxWidth >=
                        DesktopSongTableMetrics.albumBreakpoint;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DesktopSongTableHeader(
                          showAlbum: showAlbum,
                          actionsLabel: '操作',
                        ),
                        const Divider(height: 1),
                        if (_selected.isNotEmpty)
                          _QueueSelectionBar(
                            count: _selected.length,
                            onRemove: _removeSelected,
                            onClear: _clearSelection,
                          ),
                        Expanded(
                          child: AppScrollbar(
                            builder: (controller) => ReorderableListView.builder(
                              scrollController: controller,
                              buildDefaultDragHandles: false,
                              padding: const EdgeInsets.only(
                                top: DesktopSpacing.xs,
                                bottom: DesktopSpacing.xxxl,
                              ),
                              itemCount: queue.length,
                              // `onReorderItem` already fixes the classic
                              // off-by-one for downward moves, so the index is
                              // passed straight to moveInQueue. A reorder moves
                              // rows under an index-keyed selection, so it is
                              // dropped first.
                              onReorderItem: (oldIndex, newIndex) {
                                _clearSelection();
                                notifier.moveInQueue(oldIndex, newIndex);
                              },
                              proxyDecorator: (child, index, animation) =>
                                  Material(
                                    elevation: 6,
                                    color: scheme.surfaceContainerHigh,
                                    borderRadius: DesktopRadii.mdAll,
                                    child: child,
                                  ),
                              itemBuilder: (context, index) {
                                final song = queue[index];
                                return DesktopSongRow(
                                  // A queue can hold the same song twice, so
                                  // the key must include the index.
                                  key: ValueKey(
                                    'desktop-queue-${song.dedupeKey}-$index',
                                  ),
                                  song: song,
                                  index: index,
                                  isCurrent: index == currentIndex,
                                  selected: _selected.contains(index),
                                  showAlbum: showAlbum,
                                  onTap: () => _handleRowTap(index, song),
                                  onSecondaryTapDown: (details) => unawaited(
                                    _showRowMenu(
                                      context,
                                      song: song,
                                      index: index,
                                      position: details.globalPosition,
                                    ),
                                  ),
                                  trailing: [
                                    IconButton(
                                      tooltip: '从队列移除 ${song.name}',
                                      onPressed: () => unawaited(
                                        notifier.removeFromQueue(
                                          song.dedupeKey,
                                        ),
                                      ),
                                      iconSize: 16,
                                      icon: const Icon(Icons.close),
                                    ),
                                    ReorderableDragStartListener(
                                      index: index,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: DesktopSpacing.xs,
                                        ),
                                        child: Icon(
                                          Icons.drag_handle,
                                          size: 16,
                                          color: scheme.onSurfaceVariant,
                                          semanticLabel: '拖动排序',
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  /// Desktop-native context menu for a queue row.
  ///
  /// Every item is an existing call: `playAtIndex`, `playNext`, `addToQueue`,
  /// `toggleLike` and `removeFromQueue`. The menu surface is the shared
  /// `showAppMenu` one, so a right-click in the queue looks like a right-click
  /// anywhere else on the desktop.
  Future<void> _showRowMenu(
    BuildContext context, {
    required Song song,
    required int index,
    required Offset position,
  }) async {
    final liked = ref
        .read(likesProvider)
        .songs
        .any((item) => item.id == song.id && item.platform == song.platform);

    final selection = await showAppMenu<String>(
      context,
      globalPosition: position,
      items: [
        AppMenuItem(
          value: 'play',
          label: context.l10n.playerPlay,
          icon: Icons.play_arrow,
        ),
        AppMenuItem(
          value: 'next',
          label: context.l10n.commonPlayNext,
          icon: Icons.skip_next,
        ),
        AppMenuItem(
          value: 'queue',
          label: context.l10n.playerAddToQueue,
          icon: Icons.queue_music,
        ),
        AppMenuItem(
          value: 'like',
          label: liked ? context.l10n.commonUnlike : context.l10n.commonLike,
          icon: liked ? Icons.favorite : Icons.favorite_border,
        ),
        AppMenuItem(
          value: 'remove',
          label: '从队列移除',
          icon: Icons.close,
          destructive: true,
        ),
      ],
    );
    if (selection == null || !context.mounted) return;

    final notifier = ref.read(playerProvider.notifier);
    switch (selection) {
      case 'play':
        unawaited(notifier.playAtIndex(index));
        break;
      case 'next':
        notifier.playNext(song);
        showSuccessSnackBar(context, context.l10n.desktopNextAdded);
        break;
      case 'queue':
        notifier.addToQueue(song);
        showSuccessSnackBar(context, context.l10n.playerAddedToQueue);
        break;
      case 'like':
        unawaited(ref.read(likesProvider.notifier).toggleLike(song));
        break;
      case 'remove':
        unawaited(notifier.removeFromQueue(song.dedupeKey));
        break;
    }
  }

  void _close(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  /// Clearing stops playback and cannot be undone, so it is confirmed.
  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空播放队列'),
        content: const Text('将停止播放并移除队列里的全部歌曲。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(playerProvider.notifier).clearQueue();
  }
}

/// Batch bar shown while the queue has a selection.
///
/// Deliberately a local widget rather than the song table's private
/// `_SelectionBar`: the queue's action set is different (remove from queue),
/// and the table's bar must not grow a queue-specific branch.
class _QueueSelectionBar extends StatelessWidget {
  final int count;
  final VoidCallback onRemove;
  final VoidCallback onClear;

  const _QueueSelectionBar({
    required this.count,
    required this.onRemove,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(
        DesktopSpacing.sm,
        0,
        DesktopSpacing.sm,
        DesktopSpacing.xs,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: DesktopSpacing.md,
        vertical: DesktopSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.1),
        borderRadius: DesktopRadii.smAll,
      ),
      child: Row(
        children: [
          Text(
            l.desktopSelectionCount(count),
            style: DesktopText.bodyStrong.copyWith(color: scheme.onSurface),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: onRemove,
            icon: const Icon(Icons.playlist_remove, size: 16),
            label: const Text('从队列移除'),
          ),
          const SizedBox(width: DesktopSpacing.xs),
          TextButton(onPressed: onClear, child: Text(l.desktopSelectionClear)),
        ],
      ),
    );
  }
}
