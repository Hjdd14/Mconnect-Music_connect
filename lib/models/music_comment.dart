/// 一条歌曲评论，三平台（网易云 / QQ / 酷狗）归一之后的样子。
///
/// 平台之间的差异都在适配器里消化完，UI 只认这个形状：
/// * 时间单位（秒 / 毫秒 / 字符串）统一成 [DateTime]；
/// * 回复关系的两个字段是**平台原文**（"回复 @某人：原评论"），不做二次解析 ——
///   各平台的引用格式不统一，硬拆出来的结果比原文更容易出错；
/// * [likedByMe] 为 true 只在平台明确回报"我点过赞"时置位，缺省 false，
///   不能用"点赞数 > 0"反推。
class MusicComment {
  final String id;
  final String content;
  final DateTime createdAt;
  final String authorName;
  final String? authorAvatar;
  final int likeCount;
  final bool likedByMe;

  /// 被回复评论的原文（平台给出引用关系时才有）。
  final String? repliedToText;

  /// 被回复评论的作者昵称。
  final String? repliedToAuthor;

  const MusicComment({
    required this.id,
    required this.content,
    required this.createdAt,
    required this.authorName,
    this.authorAvatar,
    this.likeCount = 0,
    this.likedByMe = false,
    this.repliedToText,
    this.repliedToAuthor,
  });

  bool get hasQuote =>
      (repliedToText != null && repliedToText!.isNotEmpty) ||
      (repliedToAuthor != null && repliedToAuthor!.isNotEmpty);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MusicComment &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          content == other.content &&
          createdAt == other.createdAt &&
          authorName == other.authorName &&
          likeCount == other.likeCount &&
          likedByMe == other.likedByMe;

  @override
  int get hashCode => Object.hash(
    id,
    content,
    createdAt,
    authorName,
    likeCount,
    likedByMe,
  );

  @override
  String toString() => 'MusicComment($id, $authorName)';
}

/// 一次评论请求的结果：热门 + 最新 + 总数 + 是否还有下一页。
///
/// [hot] 是平台自己排的"热门"（网易云叫 hotComments、QQ 叫 hotlist），只有首屏
/// 才值得拉；适配器在 [offset] > 0 时必须返回空 [hot]，否则翻页会反复重发同一批
/// 热门评论。
///
/// [hasMore] 是平台**明确**给出的"还有更多"，不是"本次返回条数 == limit"的推断
/// —— 酷狗不给总数，推断会把最后满页当成还有下一页，用户滚到底永远等不到结尾。
class CommentPage {
  final List<MusicComment> hot;
  final List<MusicComment> latest;
  final int total;
  final bool hasMore;

  const CommentPage({
    this.hot = const [],
    this.latest = const [],
    this.total = 0,
    this.hasMore = false,
  });

  /// 一句评论都没有（热门、最新都空）。
  static const CommentPage empty = CommentPage();

  bool get isEmpty => hot.isEmpty && latest.isEmpty;

  /// 首屏 + 后续页合并后的总数（[total] 为 0 时退回已加载条数）。
  int get effectiveTotal => total > 0 ? total : latest.length;
}
