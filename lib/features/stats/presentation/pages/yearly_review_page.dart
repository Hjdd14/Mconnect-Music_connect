import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/async_state_view.dart';
import '../../domain/yearly_review.dart';
import '../providers/listening_stats_provider.dart';

/// 页面文案。**先写成英文常量**（i18n 预算不许新增硬编码中文），键名见汇报；
/// 迁进 ARB 时把常量换成 context.l10n 的同名 getter 即可，插值处用占位符。
const String yearlyReviewPageTitle = 'Yearly review';
const String yearlyReviewHeroLabel = 'Listening time';
const String yearlyReviewScopeAllTime = 'All time';
const String yearlyReviewPlaysLabel = 'Plays';
const String yearlyReviewActiveDaysLabel = 'Active days';
const String yearlyReviewStreakLabel = 'Best streak';
const String yearlyReviewTopArtistsTitle = 'Top artists';
const String yearlyReviewTopSongsTitle = 'Top songs';
const String yearlyReviewPlatformsTitle = 'Platforms';
const String yearlyReviewHighlightsTitle = 'Highlights';
const String yearlyReviewPeakHourLabel = 'Peak hour';
const String yearlyReviewBusiestDayLabel = 'Busiest day';
const String yearlyReviewAllTimeCaption = 'All time';
const String yearlyReviewLifetimeSongsLabel = 'Distinct songs (all time)';
const String yearlyReviewPlaysUnit = 'plays';
const String yearlyReviewAllTimeNotice =
    'Showing all-time totals: no listening days are recorded for the '
    'selected year yet.';
const String yearlyReviewEmptyTitle = 'No listening yet';
const String yearlyReviewEmptyMessage =
    'Play a song and your yearly review will build itself.';
const String yearlyReviewErrorTitle = 'Could not load your listening stats';

/// 「年度听歌回顾」长页。
///
/// 数据**全部**来自现成的两个统计 provider（listeningStatsProvider +
/// listeningStatsReportProvider），没有新增任何网络请求或 DAO 查询：聚合逻辑
/// 是纯函数 [buildYearlyReview]，页面只负责排版，所以数字口径的边界情况可以在
/// 单测里直接打，不必起数据库。
///
/// 入口暂时不加（由 Lead 接到统计页），所以这个页面只接受一个可空的 [year]：
/// null = 按数据里最新有数据的年份，测试和"看往年"都能传具体年份。
class YearlyReviewPage extends ConsumerWidget {
  const YearlyReviewPage({super.key, this.year});

  final int? year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(listeningStatsProvider);
    final report = ref.watch(listeningStatsReportProvider);

    if (state.isLoading) {
      return _shell(const AsyncStateView.loading());
    }
    final error = state.error;
    if (error != null) {
      return _shell(
        AsyncStateView.error(
          title: yearlyReviewErrorTitle,
          message: error,
          onRetry: ref.read(listeningStatsProvider.notifier).load,
        ),
      );
    }

    final dimensions = report.valueOrNull;
    if (dimensions == null) {
      // 报告还没回来时这一支必须先判空：否则第一帧会拿空报告算出一张
      // "0 小时、没有歌手"的年度回顾，等数据回来再跳一次，用户看到的是闪一下
      // 的错误数字。
      if (report.hasError) {
        return _shell(
          AsyncStateView.error(
            title: yearlyReviewErrorTitle,
            message: report.error.toString(),
            onRetry: () => ref.invalidate(listeningStatsReportProvider),
          ),
        );
      }
      return _shell(const AsyncStateView.loading());
    }

    final review = buildYearlyReview(
      year:
          year ??
          resolveYearlyReviewYear(
            days: dimensions.days,
            currentYear: DateTime.now().year,
          ),
      state: state,
      report: dimensions,
    );

    if (review.isEmpty) {
      // 空态是**一整页**的（没有任何一条播放），不是段级的：这时页面没有可排版
      // 的数字，给个重试反而像"加载失败"。
      return _shell(
        const AsyncStateView.empty(
          title: yearlyReviewEmptyTitle,
          message: yearlyReviewEmptyMessage,
          icon: Icons.auto_awesome_outlined,
        ),
      );
    }

    return _shell(
      AppScrollbar(
        builder: (controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _HeroCard(review: review),
            if (!review.yearScoped) ...[
              const SizedBox(height: 12),
              const _NoticeCard(message: yearlyReviewAllTimeNotice),
            ],
            if (review.topArtists.isNotEmpty) ...[
              const SizedBox(height: 20),
              _RankSection(
                title: yearlyReviewTopArtistsTitle,
                entries: review.topArtists,
                showDetail: false,
              ),
            ],
            if (review.topSongs.isNotEmpty) ...[
              const SizedBox(height: 20),
              _RankSection(
                title: yearlyReviewTopSongsTitle,
                entries: review.topSongs,
                showDetail: true,
              ),
            ],
            if (review.platformShares.isNotEmpty) ...[
              const SizedBox(height: 20),
              _PlatformSection(shares: review.platformShares),
            ],
            if (review.peakHour != null || review.busiestDay != null) ...[
              const SizedBox(height: 20),
              _HighlightsSection(review: review),
            ],
            const SizedBox(height: 20),
            _LifetimeFooter(review: review),
          ],
        ),
      ),
    );
  }

  Widget _shell(Widget body) => Scaffold(
    appBar: AppBar(title: const Text(yearlyReviewPageTitle)),
    body: body,
  );
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.review});

  final YearlyReview review;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.primaryContainer.withValues(alpha: 0.75),
            colors.surfaceContainerHighest,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                // 数字年份不用翻译；"全部"这一支才是文案。
                review.yearScoped ? '${review.year}' : yearlyReviewScopeAllTime,
                style: textTheme.titleSmall?.copyWith(color: colors.primary),
              ),
              const Spacer(),
              Icon(
                Icons.auto_awesome_outlined,
                size: 18,
                color: colors.primary,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(yearlyReviewHeroLabel, style: textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(
            formatYearlyReviewDuration(review.totalListenDuration),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.bold,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniStat(
                  value: '${review.totalPlayCount}',
                  label: yearlyReviewPlaysLabel,
                ),
              ),
              Expanded(
                child: _MiniStat(
                  value: '${review.activeDayCount}',
                  label: yearlyReviewActiveDaysLabel,
                ),
              ),
              Expanded(
                child: _MiniStat(
                  value: '${review.longestStreakDays}',
                  label: yearlyReviewStreakLabel,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// 排名块。歌手 / 歌曲共用：showDetail 决定第二行是歌手串还是没有。
///
/// 两种条目共用一套行组件是**故意**的：数据形状完全一样
/// （[YearlyReviewEntry]），拆成两个组件只会让间距和空态判断各写一遍。
class _RankSection extends StatelessWidget {
  const _RankSection({
    required this.title,
    required this.entries,
    required this.showDetail,
  });

  final String title;
  final List<YearlyReviewEntry> entries;
  final bool showDetail;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(title, style: textTheme.titleMedium),
            const SizedBox(width: 8),
            // 歌手 / 歌曲只有全历史口径（仓库没有按年分组的查询），所以这里
            // 直接标出来，不让年份角标把全历史数字"借"过去。
            Text(
              yearlyReviewAllTimeCaption,
              style: textTheme.labelSmall?.copyWith(color: colors.outline),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (var index = 0; index < entries.length; index++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              radius: 14,
              child: Text('${index + 1}', style: textTheme.labelMedium),
            ),
            title: Text(
              entries[index].label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: showDetail && entries[index].detail.isNotEmpty
                ? Text(
                    entries[index].detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : null,
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(formatYearlyReviewDuration(entries[index].listenDuration)),
                Text(
                  '${entries[index].playCount} $yearlyReviewPlaysUnit',
                  style: textTheme.bodySmall?.copyWith(color: colors.outline),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PlatformSection extends StatelessWidget {
  const _PlatformSection({required this.shares});

  final List<YearlyReviewPlatformShare> shares;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(yearlyReviewPlatformsTitle, style: textTheme.titleMedium),
            const SizedBox(width: 8),
            Text(
              yearlyReviewAllTimeCaption,
              style: textTheme.labelSmall?.copyWith(color: colors.outline),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final share in shares)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        share.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      // 百分比由模型算好（0..100 的整数），这里只拼符号，
                      // 免得两处各自取整后加起来不等于 100。
                      '${share.percent}%',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: share.share.clamp(0.0, 1.0),
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _HighlightsSection extends StatelessWidget {
  const _HighlightsSection({required this.review});

  final YearlyReview review;

  @override
  Widget build(BuildContext context) {
    final peak = review.peakHour;
    final busiest = review.busiestDay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          yearlyReviewHighlightsTitle,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (peak != null)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule),
            title: const Text(yearlyReviewPeakHourLabel),
            subtitle: Text(formatYearlyReviewHourRange(peak.hour)),
            trailing: Text('${peak.playCount} $yearlyReviewPlaysUnit'),
          ),
        if (busiest != null)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today_outlined),
            title: const Text(yearlyReviewBusiestDayLabel),
            subtitle: Text(busiest.day),
            trailing: Text('${busiest.playCount} $yearlyReviewPlaysUnit'),
          ),
      ],
    );
  }
}

/// 页脚：全历史的不同曲数。
///
/// 单独列出来是因为它是**唯一**一个跟页面标题那个年份无关的数字 —— 明细表只
/// 给到"每首歌最后一次播放时间"，没有"某年听过多少首不同的歌"，所以这里明写
/// all time，不混进上面的年度数字里。
class _LifetimeFooter extends StatelessWidget {
  const _LifetimeFooter({required this.review});

  final YearlyReview review;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(Icons.library_music_outlined, size: 16, color: colors.outline),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            yearlyReviewLifetimeSongsLabel,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        Text(
          '${review.lifetimeSongCount}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
