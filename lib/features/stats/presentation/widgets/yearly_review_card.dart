import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../domain/yearly_review.dart';

/// 分享卡的固定逻辑尺寸，和 lyrics_share_card.dart 同一套约定：只有尺寸固定，
/// "截图 → PNG" 才能在不同机型上长成一个样，也才能拿固定像素去写断言。
const Size yearlyReviewCardSize = Size(720, 960);

/// 卡片上的文案，**先写成英文常量**再等 ARB 接管（test/i18n_budget_test.dart
/// 不许新增硬编码中文）。键名见汇报，换成 context.l10n 的同名 getter 即可。
const String yearlyReviewCardHeroLabel = 'Listening time';
const String yearlyReviewCardPlaysLabel = 'Plays';
const String yearlyReviewCardActiveDaysLabel = 'Active days';
const String yearlyReviewCardStreakLabel = 'Best streak';
const String yearlyReviewCardTopArtistsTitle = 'Top artists';
const String yearlyReviewCardTopSongsTitle = 'Top songs';
const String yearlyReviewCardAllTimeLabel = 'All time';

/// 年度回顾分享卡：一整张 720×960 的长图，无状态、不依赖 provider。
///
/// 只吃一个 [YearlyReview] 对象，所以截图流程把它临时挂进 Overlay 就能拍 ——
/// 不需要 ProviderScope，也不需要数据库（歌词分享卡是同样的形状，见
/// lib/lyrics/widgets/lyrics_share_card.dart）。
///
/// 数字口径：[review.yearScoped] 为 true 时角标写年份，false 时写 All time；
/// 歌手/歌曲/平台本来就只有全历史数据，标题旁固定挂 All time —— 宁可让用户看到
/// "这是全历史"，也不能把全历史数字印在年份角标下面。
class YearlyReviewCard extends StatelessWidget {
  const YearlyReviewCard({super.key, required this.review, this.boundaryKey});

  final YearlyReview review;

  /// 截图用的 [RepaintBoundary] key。
  ///
  /// 边界放在卡片**内部**而不是让调用方在外面再包一层：卡片是满尺寸绘制的，
  /// 外面那层边界可能带着 Scaffold 背景和 padding，截出来的图会多一圈边
  /// （歌词分享卡当初就是靠"边界和卡片同尺寸"才拿得到干净的一张图）。
  final GlobalKey? boundaryKey;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: yearlyReviewCardSize.width,
      height: yearlyReviewCardSize.height,
      child: RepaintBoundary(
        key: boundaryKey,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [colors.surface, colors.surfaceContainerHighest],
            ),
          ),
          // 固定尺寸的卡片必须锁死字号缩放：系统字号调到 1.3 时，720×960 里
          // 这八百多像素的内容会撑爆 RenderFlex，截出来的图还会被裁掉一截。
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(44, 40, 44, 36),
              child: Align(
                alignment: Alignment.topLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topLeft,
                  // 内容是自然高度（mainAxisSize.min），FittedBox 再按需整体缩小：
                  // 换字体 / 换语言导致行高变大时是"整卡等比缩一点"，而不是溢出。
                  child: SizedBox(
                    width: 632,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Header(review: review, colors: colors),
                        const SizedBox(height: 18),
                        Text(
                          yearlyReviewCardHeroLabel,
                          style: TextStyle(fontSize: 22, color: colors.outline),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatYearlyReviewDuration(
                            review.totalListenDuration,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 72,
                            height: 1.05,
                            fontWeight: FontWeight.bold,
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: _StatTile(
                                value: '${review.totalPlayCount}',
                                label: yearlyReviewCardPlaysLabel,
                                colors: colors,
                              ),
                            ),
                            Expanded(
                              child: _StatTile(
                                value: '${review.activeDayCount}',
                                label: yearlyReviewCardActiveDaysLabel,
                                colors: colors,
                              ),
                            ),
                            Expanded(
                              child: _StatTile(
                                value: '${review.longestStreakDays}',
                                label: yearlyReviewCardStreakLabel,
                                colors: colors,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        if (review.topArtists.isNotEmpty) ...[
                          _SectionHeader(
                            title: yearlyReviewCardTopArtistsTitle,
                            caption: yearlyReviewCardAllTimeLabel,
                            colors: colors,
                          ),
                          const SizedBox(height: 8),
                          for (
                            var index = 0;
                            index < review.topArtists.length;
                            index++
                          )
                            _ArtistRow(
                              rank: index + 1,
                              entry: review.topArtists[index],
                              colors: colors,
                            ),
                          const SizedBox(height: 18),
                        ],
                        if (review.topSongs.isNotEmpty) ...[
                          _SectionHeader(
                            title: yearlyReviewCardTopSongsTitle,
                            caption: yearlyReviewCardAllTimeLabel,
                            colors: colors,
                          ),
                          const SizedBox(height: 8),
                          for (
                            var index = 0;
                            index < review.topSongs.length;
                            index++
                          )
                            _SongRow(
                              rank: index + 1,
                              entry: review.topSongs[index],
                              colors: colors,
                            ),
                          const SizedBox(height: 18),
                        ],
                        // 内容按自然高度排，页脚要是紧贴最后一行，整张图底部就会空出
                        // 一大块留白（截图看起来像裁歪了）。这里补一点间距，让页脚
                        // 落到接近下边缘的位置；真变高时 FittedBox 会整卡等比缩。
                        const SizedBox(height: 28),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _platformLine(review),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Text(
                              AppConstants.appName,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: colors.outline,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _platformLine(YearlyReview review) {
    if (review.platformShares.isEmpty) return '';
    return review.platformShares
        .take(3)
        .map((share) => '${share.label} ${share.percent}%')
        .join('  ·  ');
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.review, required this.colors});

  final YearlyReview review;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          AppConstants.appName,
          style: TextStyle(
            fontSize: 20,
            letterSpacing: 1.2,
            color: colors.outline,
          ),
        ),
        const Spacer(),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            child: Text(
              // 数字年份不需要本地化占位符；"全部"这一支才是要翻译的文案。
              review.yearScoped
                  ? '${review.year}'
                  : yearlyReviewCardAllTimeLabel,
              style: TextStyle(fontSize: 18, color: colors.primary),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.value,
    required this.label,
    required this.colors,
  });

  final String value;
  final String label;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, color: colors.outline),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.caption,
    required this.colors,
  });

  final String title;
  final String caption;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(width: 10),
        Text(caption, style: TextStyle(fontSize: 14, color: colors.outline)),
      ],
    );
  }
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow({
    required this.rank,
    required this.entry,
    required this.colors,
  });

  final int rank;
  final YearlyReviewEntry entry;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    // 行高写死：卡片尺寸固定、行数固定（5 / 10），整块高度必须可预测。
    // 用 IntrinsicHeight 之类去"自适应"只会把溢出变成随机的。
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '$rank',
              style: TextStyle(fontSize: 18, color: colors.outline),
            ),
          ),
          Expanded(
            child: Text(
              entry.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 20, color: colors.onSurface),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '${entry.playCount}',
            style: TextStyle(fontSize: 18, color: colors.outline),
          ),
        ],
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.rank,
    required this.entry,
    required this.colors,
  });

  final int rank;
  final YearlyReviewEntry entry;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    final title = entry.detail.trim().isEmpty
        ? entry.label
        : '${entry.label}  ·  ${entry.detail}';
    return SizedBox(
      height: 27,
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '$rank',
              style: TextStyle(fontSize: 16, color: colors.outline),
            ),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 18, color: colors.onSurface),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatYearlyReviewDuration(entry.listenDuration),
            style: TextStyle(fontSize: 16, color: colors.outline),
          ),
        ],
      ),
    );
  }
}
