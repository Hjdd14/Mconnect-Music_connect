import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/lyrics/lyrics_transition_duration.dart';

void main() {
  int resolve({
    bool smart = true,
    int manual = 220,
    int startMs = 0,
    int? nextMs = 4000,
    String text = '一句普通的歌词',
    int delta = 1,
  }) {
    return LyricsTransitionDuration.resolve(
      smart: smart,
      manualMs: manual,
      lineStart: Duration(milliseconds: startMs),
      nextStart: nextMs == null ? null : Duration(milliseconds: nextMs),
      text: text,
      lineIndexDelta: delta,
    );
  }

  group('手动模式', () {
    test('关闭智能时原样返回用户输入（不再吸附到预设档位）', () {
      expect(resolve(smart: false, manual: 237), 237);
      expect(resolve(smart: false, manual: 1), 1);
      expect(resolve(smart: false, manual: 0), 0);
      expect(resolve(smart: false, manual: 1000), 1000);
    });

    test('超出 0–1000 的输入被夹紧', () {
      expect(resolve(smart: false, manual: -50), 0);
      expect(resolve(smart: false, manual: 5000), 1000);
    });
  });

  group('智能模式', () {
    test('跳行（拖动进度条）直接硬切', () {
      expect(resolve(delta: 5), 0);
      expect(resolve(delta: 1), greaterThan(0));
    });

    test('用户把时长关成 0 时，智能模式也返回 0', () {
      expect(resolve(manual: 0), 0);
    });

    test('没有下一句时回退到用户值（并受 600ms 上限约束）', () {
      expect(resolve(nextMs: null, manual: 300), 300);
      expect(resolve(nextMs: null, manual: 900), 600);
      expect(resolve(nextMs: null, manual: 0), 0);
    });

    test('短句不会超过 35% 占比，且不低于 120ms', () {
      // 该句 400ms：公式算 96ms → 被 120ms 下限抬起来
      expect(resolve(nextMs: 400, text: '短'), 120);
      // 该句 300ms：35% = 105ms → 仍然被下限抬到 120ms
      expect(resolve(nextMs: 300, text: '短'), 120);
      // 该句 600ms 且字数多：0.22*600+24*4 = 228，但 35% 只有 210 → 被上限压到 210
      expect(
        resolve(nextMs: 600, text: '这是一句相当长的歌词文本内容用于测试占比上限'),
        210,
      );
    });

    test('长句有 600ms 上限', () {
      expect(resolve(nextMs: 12000, text: '很长' * 30), 600);
    });

    test('同样的句长下，字数多的句子时长略长', () {
      // 2000ms 的句子：短文本 448ms、长文本 508ms，都没顶到 600ms 上限
      final short = resolve(nextMs: 2000, text: '短句');
      final long = resolve(nextMs: 2000, text: '这是一句明显更长的歌词文本内容');
      expect(long, greaterThan(short));
    });

    test('正常句长落在 120–600 之间', () {
      for (final span in <int>[600, 1000, 2000, 3500, 8000]) {
        final value = resolve(nextMs: span);
        expect(value, inInclusiveRange(120, 600), reason: 'span=$span');
      }
    });

    test('句长非法（下一句早于当前句）时退化为手动手时长的夹紧值', () {
      expect(resolve(startMs: 5000, nextMs: 4000, manual: 250), 250);
    });
  });
}
