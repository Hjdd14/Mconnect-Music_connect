import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/song.dart';
import '../../../../platform/base/platform_registry.dart';
import '../providers/comments_provider.dart';
import '../providers/comments_settings_provider.dart';
import 'comments_sheet.dart';

/// 角标数字。超过三位就不再精确显示 —— 一个 12 万的评论数塞进 16 dp 的角标里
/// 只会糊成一团，而用户真正关心的是"有评论"而不是具体值。
String formatCommentCount(int count) {
  if (count <= 0) return '';
  if (count > 999) return '999+';
  return '$count';
}

/// 评论入口按钮（图标 + 数量角标）。
///
/// 两种情况直接不渲染，而不是渲染一个点了会报错的按钮：
/// * 设置里关掉了评论入口（[CommentsSettings.enabled]）—— 同时意味着**零请求**：
///   不渲染就不会 watch 评论 provider，更不会触发 load；
/// * 当前平台 [MusicPlatform.supportsComments] 为 false。
///
/// watch 评论 provider 的 total 是安全的：load 只会被评论区自己触发，按钮只是
/// 读一个已经加载好的数字。
class CommentEntryButton extends ConsumerWidget {
  const CommentEntryButton({
    super.key,
    required this.song,
    this.onPressed,
    this.compact = false,
    this.iconSize = 22,
    this.showCount = true,
  });

  final Song song;

  /// 紧凑形态：桌面底部播放栏 / 右侧"正在播放"面板的控制排里用。
  ///
  /// 那两处的图标都是 19–20 dp、且所在 Row 的高度被固定，默认的 48 dp
  /// Material 触控框会把整排撑高，所以这里把内边距和约束一起收掉，只保留
  /// 一个与邻居同尺寸的点击区。
  final bool compact;

  final double iconSize;

  /// 是否显示评论数。
  ///
  /// 只在**窄窗口的底部播放栏**关掉：那一排的横向预算已经被压到极限（900 dp 时
  /// 多加一个胶囊会溢出 27 px）。选择"少一个数字"而不是"继续压缩别的控件"，
  /// 因为窄窗口下用户还有全屏播放页与右侧面板能看数字。
  final bool showCount;

  /// 默认打开评论弹层；播放页之外的地方可以换成自己的导航。
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(commentsSettingsProvider);
    if (!settings.enabled) return const SizedBox.shrink();
    final supported = _supportsComments(song);
    if (!supported) return const SizedBox.shrink();
    final key = (platform: song.platform, songId: song.id);
    final total = ref.watch(commentsProvider(key).select((s) => s.total));
    final label = showCount ? formatCommentCount(total) : '';
    final tooltip = total > 0
        ? context.l10n.commentsCount(total)
        : context.l10n.commentsTitle;
    void open() => (onPressed ?? () => showCommentsSheet(context, song))();

    if (compact) {
      // 紧凑形态**不用 Badge**：Badge 的数字是"浮在图标右上角"的，不参与布局，
      // 于是 "999+" 这种四字符标签会直接压到右边邻居（喜欢/歌词）身上 ——
      // 用户截图里正是这个问题。
      //
      // 这里改成"图标 + 紧贴右侧的小胶囊"，两者在同一个 Row 里排布：数字占多少
      // 位置就吃掉多少位置，邻居顺势右移，永不重叠。胶囊只在有评论时出现，
      // 没有评论时宽度与其它图标完全一致（34 dp），所以常见情况下这排不会被撑开。
      final scheme = Theme.of(context).colorScheme;
      return Tooltip(
        message: tooltip,
        child: InkWell(
          key: const ValueKey('comments_entry_button'),
          onTap: open,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.mode_comment_outlined,
                    size: iconSize,
                    color: scheme.onSurfaceVariant,
                  ),
                  if (label.isNotEmpty) ...[
                    const SizedBox(width: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 8.5,
                          height: 1.05,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return IconButton(
      key: const ValueKey('comments_entry_button'),
      tooltip: tooltip,
      onPressed: open,
      icon: Badge(
        isLabelVisible: label.isNotEmpty,
        label: Text(label),
        child: Icon(Icons.mode_comment_outlined, size: iconSize),
      ),
    );
  }

  static bool _supportsComments(Song song) {
    try {
      return PlatformRegistry.get(song.platform).supportsComments;
    } catch (_) {
      // 平台没注册（测试里常见的裸实例）：当作不支持，入口不出现。
      return false;
    }
  }
}
