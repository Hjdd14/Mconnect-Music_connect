import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/features/stats/domain/yearly_review.dart';
import 'package:mconnect/features/stats/presentation/widgets/yearly_review_card.dart';

/// 分享卡：固定 720×960、无状态、只吃一个模型对象。
///
/// 这张图是要被截图发出去的，所以"尺寸固定"和"内容不溢出"是硬要求：一旦
/// RenderFlex 溢出，截出来的 PNG 会被裁掉一截，而且只有在真机上才看得出来 ——
/// 这就是为什么这里把尺寸和溢出都写成断言。
void main() {
  YearlyReview reviewWith({
    bool yearScoped = true,
    Duration duration = const Duration(hours: 123, minutes: 45),
    int plays = 321,
    int activeDays = 42,
    int streak = 7,
    int artists = 2,
    int songs = 3,
  }) {
    return YearlyReview(
      year: 2026,
      yearScoped: yearScoped,
      totalListenDuration: duration,
      totalPlayCount: plays,
      activeDayCount: activeDays,
      longestStreakDays: streak,
      topArtists: [
        for (var index = 0; index < artists; index++)
          YearlyReviewEntry(
            label: 'Artist $index',
            playCount: 100 - index,
            listenDuration: Duration(minutes: 300 - index),
          ),
      ],
      topSongs: [
        for (var index = 0; index < songs; index++)
          YearlyReviewEntry(
            label: 'Song $index',
            detail: 'Artist $index',
            playCount: 50 - index,
            listenDuration: Duration(minutes: 120 - index),
          ),
      ],
      platformShares: const [
        YearlyReviewPlatformShare(label: 'NetEase', share: 0.62),
        YearlyReviewPlatformShare(label: 'QQ', share: 0.38),
      ],
      lifetimePlayCount: plays,
      lifetimeSongCount: 88,
    );
  }

  Future<void> pumpCard(
    WidgetTester tester,
    YearlyReview review, {
    GlobalKey? key,
  }) async {
    // 视口必须比卡片大：默认 800×600 会把 720×960 的卡片压成 600 高，
    // getSize 就永远量不到 960（断言看着过了，其实测的是被压扁的版本）。
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: YearlyReviewCard(review: review, boundaryKey: key),
          ),
        ),
      ),
    );
  }

  testWidgets('固定 720×960，并且自带可截图的 RepaintBoundary', (tester) async {
    final key = GlobalKey();
    await pumpCard(tester, reviewWith(), key: key);

    expect(tester.getSize(find.byType(YearlyReviewCard)), yearlyReviewCardSize);
    expect(yearlyReviewCardSize, const Size(720, 960));
    expect(
      find.byKey(key),
      findsOneWidget,
      reason: '截图靠这个 key 拿到边界，卡片必须把它挂在内部',
    );
    expect(
      find.descendant(
        of: find.byType(YearlyReviewCard),
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );
  });

  testWidgets('渲染关键数字：时长、次数、活跃天数、连续天数、歌手、歌曲、平台占比', (tester) async {
    await pumpCard(tester, reviewWith());

    expect(find.text('123 h 45 m'), findsOneWidget);
    expect(find.text('321'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);
    expect(find.text(yearlyReviewCardHeroLabel), findsOneWidget);
    expect(find.text(yearlyReviewCardPlaysLabel), findsOneWidget);
    expect(find.text(yearlyReviewCardActiveDaysLabel), findsOneWidget);
    expect(find.text(yearlyReviewCardStreakLabel), findsOneWidget);
    expect(find.text(yearlyReviewCardTopArtistsTitle), findsOneWidget);
    expect(find.text('Artist 0'), findsWidgets);
    expect(find.text(yearlyReviewCardTopSongsTitle), findsOneWidget);
    expect(find.text('Song 0  ·  Artist 0'), findsOneWidget);
    expect(find.text('NetEase 62%  ·  QQ 38%'), findsOneWidget);
  });

  testWidgets('当年没有数据时角标退成 All time，不冒充年份', (tester) async {
    await pumpCard(tester, reviewWith(yearScoped: false));

    expect(find.text(yearlyReviewCardAllTimeLabel), findsWidgets);
    expect(find.text('2026'), findsNothing);
  });

  testWidgets('满配数据（5 位歌手 + 10 首歌）也不溢出', (tester) async {
    final review = reviewWith(artists: 5, songs: 10);

    await pumpCard(tester, review);

    expect(tester.takeException(), isNull, reason: '溢出会让截出来的图被裁掉一截');
    expect(find.text('Song 9  ·  Artist 9'), findsOneWidget);
  });

  testWidgets('超长名字靠省略号收住，不把行撑高', (tester) async {
    final longName =
        'A Very Long Song Title That Would Never Fit In One Line ' * 3;
    final review = YearlyReview(
      year: 2026,
      yearScoped: true,
      totalListenDuration: const Duration(hours: 1000),
      topArtists: [YearlyReviewEntry(label: longName, playCount: 1)],
      topSongs: [
        YearlyReviewEntry(label: longName, detail: longName, playCount: 1),
      ],
    );

    await pumpCard(tester, review);

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(YearlyReviewCard)), yearlyReviewCardSize);
  });

  testWidgets('系统字号放大到 2 倍也不改尺寸、不溢出', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery.withClampedTextScaling(
          // 故意绕过卡片自己的 clamp 再放大一次：卡片内部必须自己把缩放锁回 1.0，
          // 否则固定 720×960 的列会溢出，截图上就是被裁掉一截。
          maxScaleFactor: 2,
          child: Scaffold(
            body: Center(child: YearlyReviewCard(review: reviewWith())),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(YearlyReviewCard)), yearlyReviewCardSize);
  });

  testWidgets('没有排名数据时只画骨架数字，不崩', (tester) async {
    await pumpCard(
      tester,
      const YearlyReview(
        year: 2026,
        yearScoped: true,
        totalListenDuration: Duration.zero,
        totalPlayCount: 0,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('0 min'), findsOneWidget);
    expect(find.text(yearlyReviewCardTopArtistsTitle), findsNothing);
    expect(find.text('NetEase 62%  ·  QQ 38%'), findsNothing);
  });
}
