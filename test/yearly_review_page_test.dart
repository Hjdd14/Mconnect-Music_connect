import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/features/stats/domain/yearly_review.dart';
import 'package:mconnect/features/stats/presentation/pages/yearly_review_page.dart';
import 'package:mconnect/features/stats/presentation/providers/listening_stats_provider.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

/// 年度回顾的聚合纯函数 + 页面三态。
///
/// 这里最大的价值不是"页面能画出来"，而是**口径**：统计仓库没有按年过滤的查询
/// （dailySeries 只有最近 30 天，其它维度都是全历史），所以聚合函数必须把"当年
/// 有数据"和"退回全历史"分开，页面必须把这件事写在界面上。删掉那个分支，页面
/// 照样跑得起来，只会在跨年那几天给用户看一张"今年听了 0 小时"的错图。
void main() {
  ListeningStatsSongEntry songEntry({
    String songId = 's1',
    String songName = 'Song 1',
    String artistNames = 'Artist 1',
    int playCount = 1,
    Duration listenDuration = const Duration(minutes: 3),
    DateTime? lastListenedAt,
  }) {
    return ListeningStatsSongEntry(
      songId: songId,
      platform: PlatformType.netease,
      songName: songName,
      artistNames: artistNames,
      playCount: playCount,
      listenDuration: listenDuration,
      lastListenedAt: lastListenedAt ?? DateTime(2026, 3, 4),
    );
  }

  ListeningStatsDay day(
    String key, {
    int playCount = 1,
    Duration duration = const Duration(minutes: 3),
  }) {
    return ListeningStatsDay(
      day: key,
      playCount: playCount,
      listenDuration: duration,
    );
  }

  group('buildYearlyReview 口径', () {
    test('没有任何数据时是空，且不给假数字', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(),
      );

      expect(review.isEmpty, isTrue);
      expect(review.yearScoped, isFalse);
      expect(review.totalPlayCount, 0);
      expect(review.totalListenDuration, Duration.zero);
      expect(review.activeDayCount, 0);
      expect(review.longestStreakDays, 0);
      expect(review.busiestDay, isNull);
      expect(review.peakHour, isNull);
      expect(review.topArtists, isEmpty);
      expect(review.topSongs, isEmpty);
      expect(review.platformShares, isEmpty);
    });

    test('只有一天数据：当年口径成立，连续天数 = 1，峰值日就是那天', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(totalPlayCount: 999),
        report: ListeningStatsReport(
          days: [
            day(
              '2026-03-04',
              playCount: 7,
              duration: const Duration(minutes: 21),
            ),
          ],
        ),
      );

      expect(review.yearScoped, isTrue, reason: '日汇总里有当年数据就必须用当年口径');
      expect(review.totalPlayCount, 7);
      expect(review.totalListenDuration, const Duration(minutes: 21));
      expect(review.activeDayCount, 1);
      expect(review.longestStreakDays, 1);
      expect(review.busiestDay?.day, '2026-03-04');
      expect(review.busiestDay?.playCount, 7);
      expect(review.isEmpty, isFalse);
    });

    test('当年没有日汇总时退回全历史，并如实标记 yearScoped = false', () {
      const state = ListeningStatsState(
        totalPlayCount: 40,
        totalListenDuration: Duration(hours: 2),
        activeDayCount: 9,
        totalSongCount: 12,
      );
      final review = buildYearlyReview(
        year: 2026,
        state: state,
        // 只有 2025 年的日汇总：不能把它算进 2026，也不能显示成 0。
        report: ListeningStatsReport(days: [day('2025-12-31', playCount: 5)]),
      );

      expect(review.yearScoped, isFalse);
      expect(review.totalPlayCount, 40);
      expect(review.totalListenDuration, const Duration(hours: 2));
      expect(review.activeDayCount, 9);
      expect(review.lifetimeSongCount, 12);
      expect(review.isEmpty, isFalse, reason: '全历史有数据就不能进空态');
    });

    test('只统计目标年份的日汇总，跨年数据不混进来', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(totalPlayCount: 100),
        report: ListeningStatsReport(
          days: [
            day(
              '2026-01-01',
              playCount: 2,
              duration: const Duration(minutes: 6),
            ),
            day(
              '2026-01-02',
              playCount: 3,
              duration: const Duration(minutes: 9),
            ),
            day(
              '2025-12-31',
              playCount: 50,
              duration: const Duration(hours: 5),
            ),
          ],
        ),
      );

      expect(review.totalPlayCount, 5);
      expect(review.totalListenDuration, const Duration(minutes: 15));
      expect(review.activeDayCount, 2);
      expect(review.longestStreakDays, 2);
    });

    test('连续天数只认相邻自然日，断档要重新计数', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(),
        report: ListeningStatsReport(
          days: [
            day('2026-05-01'),
            day('2026-05-02'),
            day('2026-05-03'),
            // 5-04 空档
            day('2026-05-05'),
          ],
        ),
      );

      expect(review.longestStreakDays, 3);
    });

    test('认不出来的日期行被跳过，不会让整张回顾崩掉', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(),
        report: ListeningStatsReport(
          days: [
            day('not-a-date', playCount: 99),
            day('2026-06-01', playCount: 2),
          ],
        ),
      );

      expect(review.totalPlayCount, 2);
      expect(review.longestStreakDays, 1);
    });

    test('并列时排序稳定：按名字定序，同样的输入永远同样的前 N 名', () {
      const tied = Duration(minutes: 10);
      final review = buildYearlyReview(
        year: 2026,
        state: ListeningStatsState(
          totalPlayCount: 3,
          allSongs: [
            songEntry(songId: 'b', songName: 'Bravo', listenDuration: tied),
            songEntry(songId: 'a', songName: 'Alpha', listenDuration: tied),
            songEntry(songId: 'c', songName: 'Charlie', listenDuration: tied),
          ],
        ),
        report: ListeningStatsReport(
          artists: const [
            ListeningStatsDimension(label: 'Zeta', listenDuration: tied),
            ListeningStatsDimension(label: 'Alpha', listenDuration: tied),
            ListeningStatsDimension(label: 'Mike', listenDuration: tied),
          ],
        ),
      );

      expect(review.topSongs.map((entry) => entry.label).toList(), [
        'Alpha',
        'Bravo',
        'Charlie',
      ]);
      expect(review.topArtists.map((entry) => entry.label).toList(), [
        'Alpha',
        'Mike',
        'Zeta',
      ]);
    });

    test('歌手最多 5 位、歌曲最多 10 首', () {
      final review = buildYearlyReview(
        year: 2026,
        state: ListeningStatsState(
          totalPlayCount: 20,
          allSongs: [
            for (var index = 0; index < 13; index++)
              songEntry(
                songId: 's$index',
                songName: 'Song $index',
                playCount: 20 - index,
                listenDuration: Duration(minutes: 40 - index),
              ),
          ],
        ),
        report: ListeningStatsReport(
          artists: [
            for (var index = 0; index < 7; index++)
              ListeningStatsDimension(
                label: 'Artist $index',
                playCount: 10 - index,
                listenDuration: Duration(minutes: 30 - index),
              ),
          ],
        ),
      );

      expect(review.topArtists, hasLength(yearlyReviewTopArtistLimit));
      expect(review.topSongs, hasLength(yearlyReviewTopSongLimit));
      expect(review.topSongs.first.label, 'Song 0');
    });

    test('空名字的歌手 / 平台被丢掉，避免卡片上出现空行', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(),
        report: const ListeningStatsReport(
          artists: [
            ListeningStatsDimension(label: '   '),
            ListeningStatsDimension(label: 'Real Artist', playCount: 2),
          ],
          platforms: [
            ListeningStatsDimension(label: ''),
            ListeningStatsDimension(label: 'NetEase', playCount: 2),
          ],
        ),
      );

      expect(review.topArtists.map((entry) => entry.label), ['Real Artist']);
      expect(review.platformShares.map((share) => share.label), ['NetEase']);
    });

    test('平台占比按播放次数算，并且百分比之和是 100', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(),
        report: const ListeningStatsReport(
          platforms: [
            ListeningStatsDimension(label: 'NetEase', playCount: 30),
            ListeningStatsDimension(label: 'QQ', playCount: 60),
            ListeningStatsDimension(label: 'Kugou', playCount: 10),
          ],
        ),
      );

      expect(review.platformShares.first.label, 'QQ');
      expect(review.platformShares.first.percent, 60);
      expect(
        review.platformShares.fold<int>(0, (sum, share) => sum + share.percent),
        100,
      );
    });

    test('只有时长没有播放次数的平台退回按时长算占比', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(),
        report: const ListeningStatsReport(
          platforms: [
            ListeningStatsDimension(
              label: 'NetEase',
              listenDuration: Duration(minutes: 30),
            ),
            ListeningStatsDimension(
              label: 'QQ',
              listenDuration: Duration(minutes: 10),
            ),
          ],
        ),
      );

      expect(review.platformShares.first.label, 'NetEase');
      expect(review.platformShares.first.percent, 75);
    });

    test('最活跃时段取播放次数最多的整点，并列时取更早的', () {
      final review = buildYearlyReview(
        year: 2026,
        state: const ListeningStatsState(),
        report: ListeningStatsReport(
          hours: [
            ListeningStatsHourBucket(hour: 9, playCount: 5),
            ListeningStatsHourBucket(hour: 21, playCount: 5),
            ListeningStatsHourBucket(hour: 23, playCount: 1),
          ],
        ),
      );

      expect(review.peakHour?.hour, 9);
      expect(review.peakHour?.playCount, 5);
    });

    test('时长文案：有小时就带两位分钟，没有小时只写分钟', () {
      expect(formatYearlyReviewDuration(const Duration(hours: 3)), '3 h 00 m');
      expect(
        formatYearlyReviewDuration(const Duration(hours: 123, minutes: 5)),
        '123 h 05 m',
      );
      expect(formatYearlyReviewDuration(const Duration(minutes: 42)), '42 min');
      expect(formatYearlyReviewDuration(Duration.zero), '0 min');
      expect(formatYearlyReviewHourRange(21), '21:00 - 22:00');
    });

    test('resolveYearlyReviewYear：当年没数据就退到窗口里最新的一年', () {
      expect(
        resolveYearlyReviewYear(days: [day('2026-01-02')], currentYear: 2026),
        2026,
      );
      expect(
        resolveYearlyReviewYear(
          days: [day('2025-12-30'), day('2025-12-31')],
          currentYear: 2026,
        ),
        2025,
        reason: '1 月 1 日窗口里全是去年数据时，不能给用户一张空图',
      );
      expect(resolveYearlyReviewYear(days: const [], currentYear: 2026), 2026);
    });
  });

  group('YearlyReviewPage 三态', () {
    /// 页面很长：默认 800×600 的测试窗口里 ListView 懒加载，下半页根本不会建
    /// 出来，find 什么也找不到。把视口放大到能容下整页，断言才是在测内容，
    /// 而不是在测"我滚到哪了"。
    void useTallViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(1000, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }

    Widget wrap({
      required ListeningStatsNotifier notifier,
      required ListeningStatsReport report,
      int? year,
    }) {
      return ProviderScope(
        overrides: [
          listeningStatsProvider.overrideWith((ref) => notifier),
          // 真实现要读 drift 数据库；测试里必须覆盖，否则 I/O 在 fake-async
          // 时区里永远不完成，整个 suite 会挂在那儿。
          listeningStatsReportProvider.overrideWith((ref) async => report),
        ],
        child: MaterialApp(home: YearlyReviewPage(year: year)),
      );
    }

    testWidgets('没有任何听歌记录时是整页空态，不给重试', (tester) async {
      useTallViewport(tester);
      final notifier = ListeningStatsNotifier(
        MemoryListeningStatsRepository(),
        importLegacySnapshot: false,
      );

      await tester.pumpWidget(
        wrap(
          notifier: notifier,
          report: const ListeningStatsReport(),
          year: 2026,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(yearlyReviewEmptyTitle), findsOneWidget);
      expect(find.text(yearlyReviewEmptyMessage), findsOneWidget);
      expect(
        find.byType(ElevatedButton),
        findsNothing,
        reason: '没听过歌不是失败，给重试会让用户以为加载坏了',
      );
      expect(find.text(yearlyReviewHeroLabel), findsNothing);
    });

    testWidgets('有数据时长页画出各区块与关键数字', (tester) async {
      useTallViewport(tester);
      const song = Song(
        id: 's1',
        platform: PlatformType.netease,
        name: 'Night Drive',
        artists: <Artist>[Artist(id: '', name: 'Radiohead')],
      );
      final repository = MemoryListeningStatsRepository();
      await repository.recordSongStarted(song, at: DateTime(2026, 3, 4, 21));
      await repository.addListenedDuration(
        song,
        const Duration(minutes: 3),
        at: DateTime(2026, 3, 4, 21, 3),
      );
      final notifier = ListeningStatsNotifier(
        repository,
        importLegacySnapshot: false,
      );

      await tester.pumpWidget(
        wrap(
          notifier: notifier,
          report: ListeningStatsReport(
            artists: const [
              ListeningStatsDimension(
                label: 'Radiohead',
                playCount: 3,
                listenDuration: Duration(minutes: 9),
              ),
            ],
            platforms: const [
              ListeningStatsDimension(
                label: 'NetEase',
                playCount: 3,
                listenDuration: Duration(minutes: 9),
              ),
            ],
            days: [
              day(
                '2026-03-04',
                playCount: 3,
                duration: const Duration(minutes: 9),
              ),
            ],
            hours: const [ListeningStatsHourBucket(hour: 21, playCount: 3)],
          ),
          year: 2026,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(yearlyReviewPageTitle), findsOneWidget);
      // 当年口径：角标写年份，页面上不该出现"全部"的口径提示。
      expect(find.text('2026'), findsOneWidget);
      expect(find.text(yearlyReviewAllTimeNotice), findsNothing);
      expect(find.text(yearlyReviewHeroLabel), findsOneWidget);
      expect(find.text('9 min'), findsWidgets);
      expect(find.text(yearlyReviewPlaysLabel), findsOneWidget);
      expect(find.text(yearlyReviewTopArtistsTitle), findsOneWidget);
      // 歌手名会同时出现在「常听歌手」和歌曲的歌手行里，两处都是对的。
      expect(find.text('Radiohead'), findsWidgets);
      expect(find.text(yearlyReviewTopSongsTitle), findsOneWidget);
      expect(find.text('Night Drive'), findsOneWidget);
      expect(find.text(yearlyReviewPlatformsTitle), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text(yearlyReviewHighlightsTitle), findsOneWidget);
      expect(find.text('21:00 - 22:00'), findsOneWidget);
      expect(find.text(yearlyReviewBusiestDayLabel), findsOneWidget);
      expect(find.text('2026-03-04'), findsOneWidget);
      expect(find.text(yearlyReviewLifetimeSongsLabel), findsOneWidget);
      expect(find.text(yearlyReviewEmptyTitle), findsNothing);
    });

    testWidgets('当年没有日汇总时用全历史数字，并明确标成 All time', (tester) async {
      useTallViewport(tester);
      const song = Song(
        id: 's1',
        platform: PlatformType.netease,
        name: 'Night Drive',
        artists: <Artist>[Artist(id: '', name: 'Radiohead')],
      );
      final repository = MemoryListeningStatsRepository();
      await repository.recordSongStarted(song, at: DateTime(2025, 5, 1));
      await repository.addListenedDuration(
        song,
        const Duration(minutes: 3),
        at: DateTime(2025, 5, 1, 0, 3),
      );
      final notifier = ListeningStatsNotifier(
        repository,
        importLegacySnapshot: false,
      );

      await tester.pumpWidget(
        wrap(
          notifier: notifier,
          // 只给 2025 的日汇总，请求的却是 2026：不能算进 2026，也不能显示 0。
          report: ListeningStatsReport(days: [day('2025-05-01', playCount: 4)]),
          year: 2026,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(yearlyReviewAllTimeNotice), findsOneWidget);
      // 角标 + 每个排名块的口径标注都用这一句，不是唯一文本。
      expect(find.text(yearlyReviewScopeAllTime), findsWidgets);
      // state 里的全历史时长（3 分钟），不是 2025 那条日汇总的次数。
      expect(find.text('3 min'), findsWidgets);
      expect(find.text(yearlyReviewEmptyTitle), findsNothing);
      expect(find.text('2026'), findsNothing);
    });

    testWidgets('加载失败是错误态，且重试真的再读一次', (tester) async {
      final repository = _FailingStatsRepository();
      final notifier = ListeningStatsNotifier(
        repository,
        importLegacySnapshot: false,
      );

      await tester.pumpWidget(
        wrap(
          notifier: notifier,
          report: const ListeningStatsReport(),
          year: 2026,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(yearlyReviewErrorTitle), findsOneWidget);
      expect(repository.loads, 1);

      await tester.tap(find.byType(ElevatedButton));
      await tester.pumpAndSettle();

      expect(repository.loads, 2, reason: '点重试必须真的再读一次');
    });
  });
}

class _FailingStatsRepository extends MemoryListeningStatsRepository {
  int loads = 0;

  @override
  Future<ListeningStatsState> load() async {
    loads++;
    throw Exception('stats db down');
  }
}
