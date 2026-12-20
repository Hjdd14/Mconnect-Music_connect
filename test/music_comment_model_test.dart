import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/features/comments/presentation/widgets/comment_entry_button.dart'
    show formatCommentCount;
import 'package:mconnect/features/comments/presentation/widgets/comment_tile.dart'
    show formatCommentTime, normalizeCommentImageUrl;
import 'package:mconnect/l10n/l10n.dart';
import 'package:mconnect/models/music_comment.dart';

MusicComment _comment({
  String id = 'c1',
  String content = '好听',
  DateTime? createdAt,
  String authorName = '小明',
  String? authorAvatar,
  int likeCount = 0,
  bool likedByMe = false,
  String? repliedToText,
  String? repliedToAuthor,
}) {
  return MusicComment(
    id: id,
    content: content,
    createdAt: createdAt ?? DateTime(2026, 11, 18, 12),
    authorName: authorName,
    authorAvatar: authorAvatar,
    likeCount: likeCount,
    likedByMe: likedByMe,
    repliedToText: repliedToText,
    repliedToAuthor: repliedToAuthor,
  );
}

void main() {
  group('MusicComment', () {
    test('hasQuote 只在真的带引用时为 true', () {
      expect(_comment().hasQuote, isFalse);
      expect(_comment(repliedToText: '').hasQuote, isFalse);
      expect(_comment(repliedToAuthor: '').hasQuote, isFalse);
      expect(_comment(repliedToText: '原评论').hasQuote, isTrue);
      expect(_comment(repliedToAuthor: '小红').hasQuote, isTrue);
    });

    test('相等性按内容判定，而不是对象身份', () {
      expect(_comment(), _comment());
      expect(_comment().hashCode, _comment().hashCode);
      expect(_comment(content: 'A'), isNot(_comment(content: 'B')));
      expect(
        _comment(likeCount: 3),
        isNot(_comment(likeCount: 4)),
        reason: '点赞数变了就是另一条状态，列表里要能检测到更新',
      );
    });
  });

  group('CommentPage', () {
    test('empty 是真空页，isEmpty / effectiveTotal 都按它算', () {
      expect(CommentPage.empty.isEmpty, isTrue);
      expect(CommentPage.empty.hasMore, isFalse);
      expect(CommentPage.empty.total, 0);
      expect(CommentPage.empty.effectiveTotal, 0);
    });

    test('平台不给总数时 effectiveTotal 退回已加载条数', () {
      final page = CommentPage(
        latest: [
          _comment(),
          _comment(id: 'c2'),
        ],
      );
      expect(page.isEmpty, isFalse);
      expect(page.total, 0);
      expect(page.effectiveTotal, 2, reason: '酷狗不给 total，角标不能显示 0');
    });

    test('平台给了总数时以平台为准', () {
      final page = CommentPage(latest: [_comment()], total: 4213);
      expect(page.effectiveTotal, 4213);
    });
  });

  group('formatCommentCount', () {
    test('0 不显示角标，超过三位就截断', () {
      expect(formatCommentCount(0), '');
      expect(formatCommentCount(-3), '');
      expect(formatCommentCount(7), '7');
      expect(formatCommentCount(999), '999');
      expect(formatCommentCount(1000), '999+');
    });
  });

  group('normalizeCommentImageUrl', () {
    test('http 改写为 https，其余原样', () {
      expect(
        normalizeCommentImageUrl('http://p1.music.126.net/a.jpg'),
        'https://p1.music.126.net/a.jpg',
      );
      expect(
        normalizeCommentImageUrl('https://p1.music.126.net/a.jpg'),
        'https://p1.music.126.net/a.jpg',
      );
      expect(normalizeCommentImageUrl(null), isNull);
      expect(normalizeCommentImageUrl(''), isNull);
    });
  });

  group('formatCommentTime', () {
    final l10n = zhAppLocalizations;
    final now = DateTime(2026, 11, 18, 12, 0);

    test('一分钟内显示刚刚', () {
      expect(
        formatCommentTime(
          l10n,
          now.subtract(const Duration(seconds: 20)),
          now: now,
        ),
        l10n.commonNow,
      );
    });

    test('分钟 / 小时 / 昨天 / 天前逐级降级', () {
      expect(
        formatCommentTime(
          l10n,
          now.subtract(const Duration(minutes: 5)),
          now: now,
        ),
        l10n.commonMinutesAgo(5),
      );
      expect(
        formatCommentTime(
          l10n,
          now.subtract(const Duration(hours: 3)),
          now: now,
        ),
        l10n.commonHoursAgo(3),
      );
      // 27 小时前：已经跨过日历天，且超过 24 小时 ⇒ 说"昨天"而不是"27小时前"。
      expect(
        formatCommentTime(l10n, DateTime(2026, 11, 17, 9), now: now),
        l10n.commonYesterday,
      );
      // 12 小时前还没到"昨天"的粒度，小数更准。
      expect(
        formatCommentTime(l10n, DateTime(2026, 11, 17, 23, 30), now: now),
        l10n.commonHoursAgo(12),
      );
      expect(
        formatCommentTime(l10n, DateTime(2026, 11, 14, 9), now: now),
        l10n.commonDaysAgo(4),
      );
    });

    test('更久远退回日期，跨年带年份', () {
      expect(
        formatCommentTime(l10n, DateTime(2026, 3, 2), now: now),
        contains('3月'),
      );
      expect(
        formatCommentTime(l10n, DateTime(2024, 3, 2), now: now),
        '2024-03-02',
      );
    });

    test('平台给出未来时间时不抛错，按刚刚处理', () {
      expect(
        formatCommentTime(l10n, now.add(const Duration(minutes: 3)), now: now),
        l10n.commonNow,
      );
    });
  });
}
