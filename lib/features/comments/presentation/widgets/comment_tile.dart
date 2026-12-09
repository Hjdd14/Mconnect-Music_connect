import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/music_comment.dart';

/// http 头像改写成 https。
///
/// 网易云/酷狗的旧头像字段里 http 很常见，而 Android 9+ 默认禁止明文 HTTP：
/// 不改写的话头像不会报错，只会静默失败成一个灰块。改写在 widget 层做，是因为
/// 平台层已经在做模型映射，不该为了一个展示问题再改一次网络请求。
String? normalizeCommentImageUrl(String? url) {
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('http://')) {
    return 'https://${url.substring('http://'.length)}';
  }
  return url;
}

/// 评论时间：相对时间优先（刚刚 / N 分钟前 / N 小时前 / 昨天 / N 天前），
/// 更久远时退回日期。
///
/// 复用 ARB 里已有的 `common*` 键（commonNow / commonMinutesAgo / commonHoursAgo
/// / commonYesterday / commonDaysAgo / commonMonthDayPattern），因此这条时间轴
/// 不需要为评论再新增任何 l10n 键 —— 新增键会同时触发"孤儿键"与"生成物过期"
/// 两条门禁，而这些键的语义本来就一样。
String formatCommentTime(
  AppLocalizations l10n,
  DateTime when, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final diff = at.difference(when);
  if (diff.isNegative || diff.inSeconds < 60) return l10n.commonNow;
  if (diff.inMinutes < 60) return l10n.commonMinutesAgo(diff.inMinutes);
  if (diff.inHours < 24) return l10n.commonHoursAgo(diff.inHours);
  final days = _calendarDaysBetween(when, at);
  if (days <= 1) return l10n.commonYesterday;
  if (days < 8) return l10n.commonDaysAgo(days);
  if (when.year == at.year) {
    return DateFormat(l10n.commonMonthDayPattern).format(when);
  }
  // 跨年只给日期：模式里没有汉字，不需要 locale 数据（DateFormat 的 locale
  // 符号表在纯 Dart 测试里不一定初始化过）。
  return DateFormat('yyyy-MM-dd').format(when);
}

/// 按"日历天"而不是 24 小时切分，否则 23:59 的评论在 00:01 会被说成"今天"。
int _calendarDaysBetween(DateTime from, DateTime to) {
  final a = DateTime(from.year, from.month, from.day);
  final b = DateTime(to.year, to.month, to.day);
  return b.difference(a).inDays;
}

/// 一条评论。正文超过 6 行折叠，点正文展开/收起。
///
/// 展开不放在 IconButton 上：那需要一条"展开/收起"的 l10n 文案，而本轮 ARB 的
/// 键是固定的；点正文本身切换 + 一个方向箭头（不是按钮，不需要 tooltip）既能
/// 用又不新增文案。
class CommentTile extends StatefulWidget {
  const CommentTile({super.key, required this.comment, this.now});

  final MusicComment comment;

  /// 可注入的"现在"，让时间文案在测试里可断言。
  final DateTime? now;

  @override
  State<CommentTile> createState() => _CommentTileState();
}

class _CommentTileState extends State<CommentTile> {
  static const int _collapsedLines = 6;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final comment = widget.comment;
    final avatar = normalizeCommentImageUrl(comment.authorAvatar);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipOval(
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: avatar == null
                      ? ColoredBox(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: Icon(
                            Icons.person,
                            size: 18,
                            color: theme.colorScheme.outline,
                          ),
                        )
                      : CachedNetworkImage(
                          imageUrl: avatar,
                          width: 32,
                          height: 32,
                          fit: BoxFit.cover,
                          placeholder: (_, _) => ColoredBox(
                            color: theme.colorScheme.surfaceContainerHighest,
                          ),
                          errorWidget: (_, _, _) => ColoredBox(
                            color: theme.colorScheme.surfaceContainerHighest,
                            child: Icon(
                              Icons.person,
                              size: 18,
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  comment.authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatCommentTime(l10n, comment.createdAt, now: widget.now),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
          if (comment.hasQuote)
            Container(
              margin: const EdgeInsets.only(top: 8, left: 40),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.6,
                ),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                [
                  if (comment.repliedToAuthor != null &&
                      comment.repliedToAuthor!.isNotEmpty)
                    '@${comment.repliedToAuthor}',
                  if (comment.repliedToText != null &&
                      comment.repliedToText!.isNotEmpty)
                    comment.repliedToText!,
                ].join('：'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final style = theme.textTheme.bodyMedium;
                final painter = TextPainter(
                  text: TextSpan(text: comment.content, style: style),
                  maxLines: _collapsedLines,
                  textDirection: Directionality.of(context),
                )..layout(maxWidth: constraints.maxWidth);
                final overflows = painter.didExceedMaxLines;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: overflows || _expanded
                          ? () => setState(() => _expanded = !_expanded)
                          : null,
                      child: Text(
                        comment.content,
                        maxLines: _expanded ? null : _collapsedLines,
                        overflow: _expanded
                            ? TextOverflow.clip
                            : TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                    if (overflows || _expanded)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Icon(
                          _expanded
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 18,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          if (comment.likeCount > 0)
            Padding(
              padding: const EdgeInsets.only(left: 40, top: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    comment.likedByMe
                        ? Icons.favorite
                        : Icons.favorite_border,
                    size: 14,
                    color: comment.likedByMe
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${comment.likeCount}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
