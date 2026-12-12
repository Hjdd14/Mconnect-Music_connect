import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../core/design/components/app_menu.dart';
import '../../../../core/desktop/desktop_empty_state.dart';
import '../../../../core/desktop/desktop_page_scaffold.dart';
import '../../../../core/desktop/desktop_song_table.dart';
import '../../../../core/desktop/desktop_tokens.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/inline_notice.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/song.dart';
import '../../../../utils/file_opener.dart';
import '../../domain/entities/download_task.dart';
import '../providers/download_provider.dart';

/// Desktop download manager.
///
/// Sectioned (active / completed / failed) instead of the phone's three tabs:
/// a desktop window has the vertical room to show all three at once, and a
/// section header with a count reads better than a tab that hides a number.
///
/// Every action is a call into [DownloadNotifier]; nothing here re-implements
/// queue semantics.
class DownloadsDesktopPage extends ConsumerStatefulWidget {
  const DownloadsDesktopPage({super.key});

  @override
  ConsumerState<DownloadsDesktopPage> createState() =>
      _DownloadsDesktopPageState();
}

class _DownloadsDesktopPageState extends ConsumerState<DownloadsDesktopPage> {
  static const int _maxCompletedShown = 200;

  String? _notice;
  bool _noticeIsError = false;

  void _showNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _notice = message;
      _noticeIsError = isError;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(downloadProvider);
    final notifier = ref.read(downloadProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    final downloading = state.tasks
        .where((task) => task.status == DownloadStatus.downloading)
        .toList();
    final waiting = state.tasks
        .where((task) => task.status == DownloadStatus.waiting)
        .toList();
    final paused = state.tasks
        .where((task) => task.status == DownloadStatus.paused)
        .toList();
    final completed = state.completedTasks;
    final failed = state.failedTasks;
    final inProgressCount = downloading.length + waiting.length + paused.length;
    final totalCount = state.tasks.length;

    return DesktopPageScaffold(
      title: '下载',
      subtitle: totalCount == 0
          ? '还没有下载任务'
          : '进行中 $inProgressCount · 已完成 ${completed.length} · 失败 ${failed.length}',
      actions: [
        if (inProgressCount > 0)
          state.queuePaused
              ? TextButton.icon(
                  onPressed: () => unawaited(notifier.resumeQueue()),
                  icon: const Icon(Icons.play_arrow, size: 16),
                  label: const Text('继续队列'),
                )
              : TextButton.icon(
                  onPressed: notifier.pauseQueue,
                  icon: const Icon(Icons.pause, size: 16),
                  label: const Text('暂停全部'),
                ),
        IconButton(
          tooltip: '重新统计缓存占用',
          onPressed: () => unawaited(notifier.refreshCacheUsage()),
          icon: const Icon(Icons.refresh, size: 20),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: DesktopSpacing.sm,
            runSpacing: DesktopSpacing.xs,
            children: [
              DesktopInfoChip(
                icon: Icons.downloading,
                label: '进行中 $inProgressCount',
              ),
              DesktopInfoChip(
                icon: Icons.check_circle_outline,
                label: '已完成 ${completed.length}',
              ),
              DesktopInfoChip(
                icon: Icons.error_outline,
                label: '失败 ${failed.length}',
              ),
              DesktopInfoChip(
                icon: Icons.storage,
                label:
                    '离线缓存 ${formatDesktopBytes(state.estimatedOfflineCacheBytes)}',
              ),
            ],
          ),
          if (state.queueBlockedReason != null)
            Padding(
              padding: const EdgeInsets.only(top: DesktopSpacing.sm),
              child: InlineNotice(
                message: state.queueBlockedReason!,
                tone: NoticeTone.warning,
                leading: Icon(
                  Icons.pause_circle_outline,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(top: DesktopSpacing.sm),
              child: InlineNotice(
                message: _notice!,
                tone: _noticeIsError ? NoticeTone.error : NoticeTone.info,
                onDismiss: () => setState(() => _notice = null),
              ),
            ),
          const SizedBox(height: DesktopSpacing.md),
          Expanded(
            child: totalCount == 0
                ? const DesktopEmptyState(
                    icon: Icons.download_outlined,
                    title: '还没有下载任务',
                    message: '在歌曲菜单或播放页点「下载」，任务会出现在这里',
                  )
                : AppScrollbar(
                    builder: (controller) => CustomScrollView(
                      controller: controller,
                      slivers: [
                        ..._sectionSlivers(
                          title: '进行中',
                          subtitle:
                              '下载中 ${downloading.length} · 等待中 ${waiting.length} · 已暂停 ${paused.length}',
                          tasks: [...downloading, ...waiting, ...paused],
                          rowBuilder: (task) => _DownloadRow(
                            key: ValueKey('download-active-${task.id}'),
                            task: task,
                            onPause: task.status == DownloadStatus.downloading
                                ? () => notifier.pauseDownload(task.id)
                                : null,
                            onStart:
                                task.status == DownloadStatus.waiting ||
                                    task.status == DownloadStatus.paused
                                ? () => unawaited(
                                    notifier.startWaitingTask(task.id),
                                  )
                                : null,
                            onCancel: () => notifier.cancelDownload(task.id),
                          ),
                        ),
                        ..._sectionSlivers(
                          title: '已完成',
                          subtitle: completed.length > _maxCompletedShown
                              ? '共 ${completed.length} 项，这里显示前 $_maxCompletedShown 项'
                              : '共 ${completed.length} 项',
                          tasks: completed
                              .take(_maxCompletedShown)
                              .toList(growable: false),
                          rowBuilder: (task) => _DownloadRow(
                            key: ValueKey('download-done-${task.id}'),
                            task: task,
                            onOpenFolder: task.filePath == null
                                ? null
                                : () => unawaited(_openFolder(task)),
                            onDelete: () => unawaited(_deleteCompleted(task)),
                          ),
                        ),
                        ..._sectionSlivers(
                          title: '失败',
                          subtitle: '共 ${failed.length} 项 · 重试会从断点继续',
                          tasks: failed,
                          rowBuilder: (task) => _DownloadRow(
                            key: ValueKey('download-failed-${task.id}'),
                            task: task,
                            onRetry: () =>
                                unawaited(notifier.resumeDownload(task.id)),
                            onDelete: () => unawaited(_removeRecord(task)),
                          ),
                        ),
                        const SliverToBoxAdapter(
                          child: SizedBox(height: DesktopSpacing.xxxl),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// One section as slivers: a card that keeps the section title, then a lazy
  /// [SliverList] for its rows.
  ///
  /// The rows used to be an eagerly built Column: 「已完成」 is capped at
  /// [_maxCompletedShown] rows, so every visit built 200 rows (cover image,
  /// two texts, status pill and its action buttons) even though only about ten
  /// of them can be on screen.
  List<Widget> _sectionSlivers({
    required String title,
    required String subtitle,
    required List<DownloadTask> tasks,
    required Widget Function(DownloadTask task) rowBuilder,
  }) {
    if (tasks.isEmpty) return const <Widget>[];
    return <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(right: DesktopSpacing.xs),
          child: DesktopSectionCard(
            title: title,
            subtitle: subtitle,
            child: const SizedBox.shrink(),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(
          horizontal: DesktopSpacing.lg,
          vertical: DesktopSpacing.xs,
        ),
        sliver: SliverList.builder(
          itemCount: tasks.length,
          itemBuilder: (context, index) => rowBuilder(tasks[index]),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: DesktopSpacing.lg)),
    ];
  }

  Future<void> _openFolder(DownloadTask task) async {
    final path = task.filePath?.trim();
    if (path == null || path.isEmpty) {
      _showNotice('这条记录没有本地文件路径', isError: true);
      return;
    }
    try {
      await FileOpener.openFolder(p.dirname(path));
    } on FileOpenerException catch (error) {
      _showNotice(error.message, isError: true);
    }
  }

  Future<void> _deleteCompleted(DownloadTask task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除下载文件'),
        content: Text('确定要删除「${task.song.name}」吗？这会同时删除本地文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    final removed = await ref
        .read(downloadProvider.notifier)
        .removeTask(task.id);
    if (!mounted) return;
    if (!removed) {
      _showNotice('删除下载文件失败', isError: true);
      return;
    }
    // A file shared with another completed row is deliberately kept: the app
    // never deletes a file another record still points at.
    final keptPath = ref.read(downloadProvider).keptSharedFilePath;
    if (keptPath != null) {
      ref.read(downloadProvider.notifier).acknowledgeKeptSharedFile();
      _showNotice('已删除这条记录，但文件仍被另一条记录使用，已保留');
    }
  }

  Future<void> _removeRecord(DownloadTask task) async {
    final removed = await ref
        .read(downloadProvider.notifier)
        .removeTask(task.id);
    if (!mounted) return;
    if (!removed) _showNotice('删除记录失败', isError: true);
  }
}

class _DownloadRow extends StatelessWidget {
  final DownloadTask task;
  final VoidCallback? onPause;
  final VoidCallback? onStart;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final VoidCallback? onDelete;
  final VoidCallback? onOpenFolder;

  const _DownloadRow({
    super.key,
    required this.task,
    this.onPause,
    this.onStart,
    this.onCancel,
    this.onRetry,
    this.onDelete,
    this.onOpenFolder,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Song song = task.song;
    // A desktop task row has no primary tap of its own, so the context menu is
    // the only place the per-row actions are all reachable at once. It calls
    // the exact callbacks the buttons already use — nothing is re-implemented.
    return GestureDetector(
      onSecondaryTapDown: (details) =>
          unawaited(_showContextMenu(context, details.globalPosition)),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: DesktopSpacing.sm,
          vertical: DesktopSpacing.sm,
        ),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.25),
            ),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // On a narrow content plate the 220 px progress column is dropped
            // instead of squeezing the title to nothing; the same information is
            // then folded into a single line under the subtitle.
            final showProgress = constraints.maxWidth >= 620;
            return Row(
              children: [
                DesktopCoverArt(url: song.coverUrl, size: 42),
                const SizedBox(width: DesktopSpacing.md),
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              song.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DesktopText.bodyStrong.copyWith(
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: DesktopSpacing.sm),
                          _statusPill(scheme),
                          if (task.isOfflineCache) ...[
                            const SizedBox(width: DesktopSpacing.xs),
                            DesktopStatusPill(
                              label: '离线缓存',
                              color: scheme.tertiary,
                              icon: Icons.offline_pin_outlined,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${song.artistNames} · ${task.qualityLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DesktopText.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (!showProgress) ...[
                        const SizedBox(height: 2),
                        _compactDetail(scheme),
                      ],
                    ],
                  ),
                ),
                if (showProgress) ...[
                  const SizedBox(width: DesktopSpacing.md),
                  SizedBox(width: 220, child: _progressArea(context, scheme)),
                ],
                const SizedBox(width: DesktopSpacing.md),
                SizedBox(
                  width: 96,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: _actions(),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Right-click menu, built from the callbacks this row already received.
  ///
  /// Every entry stays visible and is *disabled* when the status does not offer
  /// it, instead of the menu changing shape per status: a user who learned the
  /// menu on a finished download still finds the same rows on a running one.
  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final l = context.l10n;
    final resumeLabel = task.status == DownloadStatus.paused
        ? l.downloadContinue
        : '开始下载';
    final deleteLabel = task.status == DownloadStatus.completed
        ? l.downloadRemoveFile
        : l.downloadRemoveRecord;

    final selection = await showAppMenu<String>(
      context,
      globalPosition: position,
      items: [
        AppMenuItem(
          value: 'pause',
          label: '暂停下载',
          icon: Icons.pause,
          enabled: onPause != null,
        ),
        AppMenuItem(
          value: 'resume',
          label: resumeLabel,
          icon: Icons.play_arrow,
          enabled: onStart != null,
        ),
        AppMenuItem(
          value: 'cancel',
          label: l.downloadCancel,
          icon: Icons.close,
          enabled: onCancel != null,
        ),
        AppMenuItem(
          value: 'folder',
          label: '打开所在文件夹',
          icon: Icons.folder_open,
          enabled: onOpenFolder != null,
        ),
        AppMenuItem(
          value: 'delete',
          label: deleteLabel,
          icon: Icons.delete_outline,
          destructive: true,
          enabled: onDelete != null,
        ),
      ],
    );
    if (selection == null) return;

    switch (selection) {
      case 'pause':
        onPause?.call();
        break;
      case 'resume':
        onStart?.call();
        break;
      case 'cancel':
        onCancel?.call();
        break;
      case 'folder':
        onOpenFolder?.call();
        break;
      case 'delete':
        onDelete?.call();
        break;
    }
  }

  /// The progress area's information squeezed onto one line for narrow rows.
  Widget _compactDetail(ColorScheme scheme) {
    final String text;
    switch (task.status) {
      case DownloadStatus.downloading:
        final percent = (task.progress * 100).clamp(0, 100).toStringAsFixed(0);
        text =
            '$percent% · ${formatDesktopBytes(task.downloadedBytes)} / '
            '${formatDesktopBytes(task.totalBytes ?? 0)}';
      case DownloadStatus.waiting:
        text = '等待队列开始';
      case DownloadStatus.paused:
        text = '已暂停 · ${formatDesktopBytes(task.downloadedBytes)}';
      case DownloadStatus.completed:
        text = task.filePath ?? '已保存到下载目录';
      case DownloadStatus.failed:
        text = task.error ?? '下载失败';
    }
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: DesktopText.caption.copyWith(
        color: task.status == DownloadStatus.failed
            ? scheme.error
            : scheme.onSurfaceVariant,
      ),
    );
  }

  DesktopStatusPill _statusPill(ColorScheme scheme) {
    return switch (task.status) {
      DownloadStatus.downloading => DesktopStatusPill(
        label: '下载中',
        color: scheme.primary,
        icon: Icons.downloading,
      ),
      DownloadStatus.waiting => DesktopStatusPill(
        label: '等待中',
        color: scheme.onSurfaceVariant,
        icon: Icons.schedule,
      ),
      DownloadStatus.paused => DesktopStatusPill(
        label: '已暂停',
        color: scheme.secondary,
        icon: Icons.pause,
      ),
      DownloadStatus.completed => DesktopStatusPill(
        label: '已完成',
        color: scheme.tertiary,
        icon: Icons.check,
      ),
      DownloadStatus.failed => DesktopStatusPill(
        label: '失败',
        color: scheme.error,
        icon: Icons.error_outline,
      ),
    };
  }

  Widget _progressArea(BuildContext context, ColorScheme scheme) {
    switch (task.status) {
      case DownloadStatus.downloading:
        final percent = (task.progress * 100).clamp(0, 100).toStringAsFixed(0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            LinearProgressIndicator(value: task.progress, minHeight: 3),
            const SizedBox(height: 3),
            Text(
              '$percent% · ${formatDesktopBytes(task.downloadedBytes)} / '
              '${formatDesktopBytes(task.totalBytes ?? 0)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DesktopText.caption.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        );
      case DownloadStatus.waiting:
        return Text(
          '等待队列开始',
          style: DesktopText.caption.copyWith(color: scheme.onSurfaceVariant),
        );
      case DownloadStatus.paused:
        return Text(
          '已暂停 · ${formatDesktopBytes(task.downloadedBytes)}',
          style: DesktopText.caption.copyWith(color: scheme.onSurfaceVariant),
        );
      case DownloadStatus.completed:
        return Text(
          task.filePath ?? '已保存到下载目录',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: DesktopText.caption.copyWith(color: scheme.onSurfaceVariant),
        );
      case DownloadStatus.failed:
        return Text(
          task.error ?? '下载失败',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: DesktopText.caption.copyWith(color: scheme.error),
        );
    }
  }

  List<Widget> _actions() {
    switch (task.status) {
      case DownloadStatus.downloading:
        return [
          if (onPause != null)
            IconButton(
              tooltip: '暂停下载',
              onPressed: onPause,
              iconSize: 17,
              icon: const Icon(Icons.pause),
            ),
          if (onCancel != null)
            IconButton(
              tooltip: '取消下载',
              onPressed: onCancel,
              iconSize: 17,
              icon: const Icon(Icons.close),
            ),
        ];
      case DownloadStatus.waiting:
      case DownloadStatus.paused:
        return [
          if (onStart != null)
            IconButton(
              tooltip: task.status == DownloadStatus.paused ? '继续下载' : '开始下载',
              onPressed: onStart,
              iconSize: 17,
              icon: const Icon(Icons.play_arrow),
            ),
          if (onCancel != null)
            IconButton(
              tooltip: '取消下载',
              onPressed: onCancel,
              iconSize: 17,
              icon: const Icon(Icons.close),
            ),
        ];
      case DownloadStatus.completed:
        return [
          if (onOpenFolder != null)
            IconButton(
              tooltip: '打开所在文件夹',
              onPressed: onOpenFolder,
              iconSize: 17,
              icon: const Icon(Icons.folder_open),
            ),
          if (onDelete != null)
            IconButton(
              tooltip: '删除记录和文件',
              onPressed: onDelete,
              iconSize: 17,
              icon: const Icon(Icons.delete_outline),
            ),
        ];
      case DownloadStatus.failed:
        return [
          if (onRetry != null)
            IconButton(
              tooltip: '重试',
              onPressed: onRetry,
              iconSize: 17,
              icon: const Icon(Icons.refresh),
            ),
          if (onDelete != null)
            IconButton(
              tooltip: '删除记录',
              onPressed: onDelete,
              iconSize: 17,
              icon: const Icon(Icons.delete_outline),
            ),
        ];
    }
  }
}
