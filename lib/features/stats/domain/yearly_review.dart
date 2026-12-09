import 'package:flutter/foundation.dart';

import 'listening_stats.dart';

/// 「年度回顾」展示几条排名。
const int yearlyReviewTopArtistLimit = 5;
const int yearlyReviewTopSongLimit = 10;

/// 年度回顾里的一条排名条目。歌手和歌曲共用同一形状：`detail` 只在歌曲上装
/// 歌手串，歌手条目留空（否则卡片要为两种条目写两套行组件）。
@immutable
class YearlyReviewEntry {
  const YearlyReviewEntry({
    required this.label,
    this.detail = '',
    this.playCount = 0,
    this.listenDuration = Duration.zero,
  });

  final String label;
  final String detail;
  final int playCount;
  final Duration listenDuration;

  @override
  String toString() =>
      'YearlyReviewEntry($label, plays: $playCount, $listenDuration)';
}

/// 平台占比。`share` 是 0..1 的小数，由 [buildYearlyReview] 用**已有**的
/// `platforms` 行算出，不额外查库。
@immutable
class YearlyReviewPlatformShare {
  const YearlyReviewPlatformShare({
    required this.label,
    this.playCount = 0,
    this.listenDuration = Duration.zero,
    this.share = 0,
  });

  final String label;
  final int playCount;
  final Duration listenDuration;
  final double share;

  /// 卡片和页面都只显示整数百分比；四舍五入放在模型里，免得两处各算一遍
  /// 出现 33% + 33% + 33% = 99% 这种对不上的文案。
  int get percent => (share * 100).round();
}

/// 最活跃时段。
@immutable
class YearlyReviewHour {
  const YearlyReviewHour({required this.hour, this.playCount = 0});

  final int hour;
  final int playCount;
}

/// 单日峰值（播放次数最多的一天）。
@immutable
class YearlyReviewDay {
  const YearlyReviewDay({
    required this.day,
    this.playCount = 0,
    this.listenDuration = Duration.zero,
  });

  /// `'YYYY-MM-DD'`，沿用 `DailyStats.day` 的契约，页面不再自己拼日期。
  final String day;
  final int playCount;
  final Duration listenDuration;
}

/// 年度回顾的全部数字。
///
/// 这个模型**只说它真拿得到的事**：统计仓库当前没有按年过滤的查询
/// （`StatsDao.dailySeries` 只取最近 30 天的日汇总，`totals` / `topArtists` /
/// `platformBreakdown` / `hourHistogram` 都是全历史口径），所以
///
///   * 播放次数 / 时长 / 活跃天数：日汇总里有当年数据时用当年，否则退回全历史；
///   * [yearScoped] 如实告诉 UI 用的是哪一种，页面据此把角标写成"某年"或
///     "All time"，**不会**拿全历史数字冒充某一年；
///   * 歌手 / 歌曲 / 平台 / 时段：只有全历史口径，页面给它们挂「All time」角标。
///
/// [yearScoped] 是整个模型里最容易被顺手删掉的东西：删掉之后页面看起来照样
/// 能跑，只是会在跨年那几天给用户看一张"2026 年听了 0 小时"的错图。
@immutable
class YearlyReview {
  const YearlyReview({
    required this.year,
    this.yearScoped = false,
    this.totalListenDuration = Duration.zero,
    this.totalPlayCount = 0,
    this.activeDayCount = 0,
    this.longestStreakDays = 0,
    this.busiestDay,
    this.peakHour,
    this.topArtists = const [],
    this.topSongs = const [],
    this.platformShares = const [],
    this.lifetimePlayCount = 0,
    this.lifetimeSongCount = 0,
  });

  /// 这份回顾被要求统计的年份（用来写角标，不代表数据一定覆盖整年）。
  final int year;

  /// 上面那三个总量是不是**当年**口径。false = 日汇总里没有当年的记录，
  /// 已经退回全历史。
  final bool yearScoped;

  final Duration totalListenDuration;
  final int totalPlayCount;
  final int activeDayCount;

  /// 连续听歌天数。窗口是 `days` 给的那一段（仓库只取最近 30 天），
  /// 所以它最多是 30，文案上不写"全年"这类字眼。
  final int longestStreakDays;

  final YearlyReviewDay? busiestDay;
  final YearlyReviewHour? peakHour;

  /// 全历史口径。
  final List<YearlyReviewEntry> topArtists;

  /// 全历史口径。
  final List<YearlyReviewEntry> topSongs;

  /// 全历史口径。
  final List<YearlyReviewPlatformShare> platformShares;

  final int lifetimePlayCount;
  final int lifetimeSongCount;

  /// 没有任何听歌数据 —— 页面据此进空态。判断用的是**解析后**的总量，
  /// 所以"当年没有、但历史有"不会误判成空（那种情况已经退回全历史）。
  bool get isEmpty =>
      totalPlayCount == 0 && totalListenDuration == Duration.zero;
}

/// 日汇总里最新有数据的年份；当年没有就退到窗口里最新的一年。
///
/// 仓库的日汇总只有最近 30 天（`StatsDao.dailySeries` 的 `limit: 30`），所以
/// "当年有没有数据"只能在这 30 天里判断。跨年那一周（1 月 1 日，窗口里全是
/// 去年 12 月）如果死认当前年，用户会看到一张空图；退到窗口里最近的一年，
/// 至少能看到自己真实的最近数据，并且 [YearlyReview.yearScoped] 仍为 true。
int resolveYearlyReviewYear({
  required Iterable<ListeningStatsDay> days,
  required int currentYear,
}) {
  var hasCurrentYear = false;
  var newestYear = 0;
  for (final day in days) {
    final date = _parseDayKey(day.day);
    if (date == null || day.playCount <= 0) continue;
    if (date.year == currentYear) hasCurrentYear = true;
    if (date.year > newestYear) newestYear = date.year;
  }
  if (hasCurrentYear || newestYear == 0) return currentYear;
  return newestYear;
}

/// 把已有统计聚合成年度回顾。纯函数：不查库、不读时钟，同一份输入永远同一份
/// 输出（这一点对截图尤其重要 —— 卡片要可复现）。
YearlyReview buildYearlyReview({
  required int year,
  required ListeningStatsState state,
  ListeningStatsReport report = const ListeningStatsReport(),
  int topArtistLimit = yearlyReviewTopArtistLimit,
  int topSongLimit = yearlyReviewTopSongLimit,
}) {
  final yearDays = <_DayPoint>[];
  for (final day in report.days) {
    final date = _parseDayKey(day.day);
    // 一行脏数据（备份还原、手改过的库）不该让整张年度回顾崩掉或者少一年：
    // 认不出来就跳过这一行。
    if (date == null || date.year != year) continue;
    yearDays.add(_DayPoint(date: date, row: day));
  }
  yearDays.sort((left, right) => left.date.compareTo(right.date));

  var yearPlayCount = 0;
  var yearListenMs = 0;
  var yearActiveDays = 0;
  for (final point in yearDays) {
    if (point.row.playCount <= 0 && point.row.listenDuration <= Duration.zero) {
      continue;
    }
    yearPlayCount += point.row.playCount;
    yearListenMs += point.row.listenDuration.inMilliseconds;
    if (point.row.playCount > 0) yearActiveDays++;
  }
  final yearDuration = Duration(milliseconds: yearListenMs);
  final yearScoped = yearPlayCount > 0 || yearDuration > Duration.zero;

  return YearlyReview(
    year: year,
    yearScoped: yearScoped,
    totalPlayCount: yearScoped ? yearPlayCount : state.totalPlayCount,
    totalListenDuration: yearScoped ? yearDuration : state.totalListenDuration,
    activeDayCount: yearScoped ? yearActiveDays : state.activeDayCount,
    longestStreakDays: _longestStreak(yearDays),
    busiestDay: _busiestDay(yearDays),
    peakHour: _peakHour(report.hours),
    topArtists: _topArtists(report.artists, topArtistLimit),
    topSongs: _topSongs(state.allSongs, topSongLimit),
    platformShares: _platformShares(report.platforms),
    lifetimePlayCount: state.totalPlayCount,
    lifetimeSongCount: state.totalSongCount,
  );
}

/// 时长文案（英文常量，等 ARB 接管）。
///
/// 卡片是固定 720×960 的，文案长度直接决定会不会溢出，所以"小时+分钟"的形态
/// 只在这里拼一次：两处各拼一遍，两处迟早会长得不一样。
String formatYearlyReviewDuration(Duration duration) {
  final total = duration > Duration.zero ? duration : Duration.zero;
  final hours = total.inHours;
  if (hours > 0) {
    final minutes = total.inMinutes.remainder(60).toString().padLeft(2, '0');
    return '$hours h $minutes m';
  }
  return '${total.inMinutes} min';
}

/// `'18:00 - 19:00'`，纯数字，不需要本地化占位符。
String formatYearlyReviewHourRange(int hour) {
  final start = hour.toString().padLeft(2, '0');
  final end = (hour + 1).toString().padLeft(2, '0');
  return '$start:00 - $end:00';
}

/// `DailyStats.day` 的 `'YYYY-MM-DD'` 契约。
///
/// 返回 **UTC 当天零点**，不用本地时间：连续天数的判断靠 `difference().inDays`，
/// 本地时间在夏令时切换那天是 23 或 25 小时，`inDays` 会把 23 小时算成 0 天，
/// 于是"连续 7 天"被数成 6 段。UTC 里一天恒等于 24 小时，这个坑就没了。
DateTime? _parseDayKey(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return null;
  return DateTime.utc(parsed.year, parsed.month, parsed.day);
}

int _longestStreak(List<_DayPoint> daysAscending) {
  if (daysAscending.isEmpty) return 0;
  var best = 1;
  var current = 1;
  var previous = daysAscending.first.date;
  for (final point in daysAscending.skip(1)) {
    if (point.date == previous) continue;
    // 日汇总理论上一天一行；真出现重复行也不该被算成"断档"。
    current = point.date.difference(previous).inDays == 1 ? current + 1 : 1;
    if (current > best) best = current;
    previous = point.date;
  }
  return best;
}

YearlyReviewDay? _busiestDay(List<_DayPoint> daysAscending) {
  YearlyReviewDay? busiest;
  for (final point in daysAscending) {
    if (point.row.playCount <= 0) continue;
    // 升序遍历 + 严格大于 ⇒ 并列时保留最早的那天，结果可复现。
    if (busiest == null || point.row.playCount > busiest.playCount) {
      busiest = YearlyReviewDay(
        day: point.row.day,
        playCount: point.row.playCount,
        listenDuration: point.row.listenDuration,
      );
    }
  }
  return busiest;
}

YearlyReviewHour? _peakHour(List<ListeningStatsHourBucket> hours) {
  YearlyReviewHour? peak;
  for (final bucket in hours) {
    if (bucket.playCount <= 0) continue;
    if (peak == null || bucket.playCount > peak.playCount) {
      peak = YearlyReviewHour(hour: bucket.hour, playCount: bucket.playCount);
    }
  }
  return peak;
}

/// 并列时的顺序必须定死，否则"第 5 名"会随 `Map` 迭代顺序漂移，同一份数据
/// 每次生成的分享图都不一样。
int _compareDimension(
  ListeningStatsDimension left,
  ListeningStatsDimension right,
) {
  final byDuration = right.listenDuration.compareTo(left.listenDuration);
  if (byDuration != 0) return byDuration;
  final byPlays = right.playCount.compareTo(left.playCount);
  if (byPlays != 0) return byPlays;
  return left.label.compareTo(right.label);
}

List<YearlyReviewEntry> _topArtists(
  List<ListeningStatsDimension> artists,
  int limit,
) {
  final ranked = [...artists]
    ..removeWhere((artist) => artist.label.trim().isEmpty)
    ..sort(_compareDimension);
  return [
    for (final artist in ranked.take(limit))
      YearlyReviewEntry(
        label: artist.label,
        playCount: artist.playCount,
        listenDuration: artist.listenDuration,
      ),
  ];
}

List<YearlyReviewEntry> _topSongs(
  List<ListeningStatsSongEntry> songs,
  int limit,
) {
  final ranked = [...songs]
    ..sort((left, right) {
      final byRank = compareSongEntries(left, right);
      if (byRank != 0) return byRank;
      // 完全并列（同曲名、同时长、同播放数、同最后播放时间）时再比 id，
      // 保证排序是全序，不会因为输入顺序不同给出不同的 top 10。
      final byName = left.songName.compareTo(right.songName);
      return byName != 0 ? byName : left.songId.compareTo(right.songId);
    });
  return [
    for (final song in ranked.take(limit))
      YearlyReviewEntry(
        label: song.songName.trim().isEmpty ? 'Unknown song' : song.songName,
        detail: song.artistNames,
        playCount: song.playCount,
        listenDuration: song.listenDuration,
      ),
  ];
}

/// 平台占比优先按播放次数算；只有时长没有次数（早期只写时长的行）时退回时长
/// 占比，免得整块显示成 0%。
List<YearlyReviewPlatformShare> _platformShares(
  List<ListeningStatsDimension> platforms,
) {
  var totalPlays = 0;
  var totalMs = 0;
  for (final platform in platforms) {
    if (platform.label.trim().isEmpty) continue;
    totalPlays += platform.playCount;
    totalMs += platform.listenDuration.inMilliseconds;
  }
  final shares =
      <YearlyReviewPlatformShare>[
        for (final platform in platforms)
          if (platform.label.trim().isNotEmpty)
            YearlyReviewPlatformShare(
              label: platform.label,
              playCount: platform.playCount,
              listenDuration: platform.listenDuration,
              share: totalPlays > 0
                  ? platform.playCount / totalPlays
                  : (totalMs > 0
                        ? platform.listenDuration.inMilliseconds / totalMs
                        : 0),
            ),
      ]..sort((left, right) {
        final byShare = right.share.compareTo(left.share);
        if (byShare != 0) return byShare;
        final byDuration = right.listenDuration.compareTo(left.listenDuration);
        return byDuration != 0 ? byDuration : left.label.compareTo(right.label);
      });
  return shares;
}

class _DayPoint {
  _DayPoint({required this.date, required this.row});

  final DateTime date;
  final ListeningStatsDay row;
}
