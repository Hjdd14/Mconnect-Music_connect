import 'dart:math' as math;

/// 每句歌词过渡时长的决策（Windows 与 Android 共用同一份规则）。
///
/// 为什么需要它：固定时长在真实歌词里必然"一会儿太快一会儿太慢" ——
/// 一句只有 1.2 秒时 420ms 的过渡会吃掉三分之一，长句 6 秒时 120ms 又几乎看不见。
/// 这里按**这一句自身还能停留多久**来定，并留出明确的上下限：

///
/// * 下限 120ms：再快人眼就只是"闪一下"；
/// * 上限 600ms：再慢会挡着看下一句；
/// * 占比不超过该句时长的 35%：保证过渡永远只是"过渡"，不抢歌词本身。
abstract final class LyricsTransitionDuration {
  LyricsTransitionDuration._();

  /// 手动模式的取值范围（0 = 关闭过渡）。
  static const int manualMaxMs = 1000;

  static const int smartMinMs = 120;
  static const int smartMaxMs = 600;

  /// 过渡占该句时长的比例。
  static const double smartSpanRatio = 0.22;

  /// 过渡时长相对该句时长的硬上限比例。
  static const double smartSpanCap = 0.35;

  /// 句长不可知（最后一句）时的兜底值。
  static const int fallbackMs = 220;

  /// 解析这一帧应该用多长。
  ///
  /// [lineIndexDelta] 是本次行号与上一帧行号的差：用户在拖动进度条时会跳行，
  /// 那种情况下做"滑动/翻转"只会像故障，直接硬切。
  static int resolve({
    required bool smart,
    required int manualMs,
    required Duration lineStart,
    required Duration? nextStart,
    required String text,
    required int lineIndexDelta,
  }) {
    final manual = manualMs.clamp(0, manualMaxMs);
    // 拖动进度条造成的跳行：不做过场，直接换字。
    if (lineIndexDelta > 1) return 0;
    if (!smart) return manual;
    // 用户显式关掉过渡时，智能模式也必须尊重它。
    if (manual == 0) return 0;
    if (nextStart == null) {
      return math.min(manual > 0 ? manual : fallbackMs, smartMaxMs);
    }
    final spanMs = nextStart.inMilliseconds - lineStart.inMilliseconds;
    if (spanMs <= 0) {
      return math.min(manual, smartMaxMs).clamp(smartMinMs, smartMaxMs);
    }
    final characters = text.runes.length.clamp(0, 24);
    final target = spanMs * smartSpanRatio + characters * 4.0;
    final cap = math.min(spanMs * smartSpanCap, smartMaxMs.toDouble());
    final floor = math.max(smartMinMs.toDouble(), 0.0);
    final upper = math.max(floor, cap);
    return target.clamp(floor, upper).round();
  }
}
