import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/lyrics/lyrics_progress.dart';
import 'package:mconnect/lyrics/models/lyrics_line.dart';

LyricsLine _line(String text, int startMs) {
  return LyricsLine(
    timestamp: Duration(milliseconds: startMs),
    text: text,
  );
}

void main() {
  group('末字保满（kSweepCompleteLeadMs）', () {
    const nextMs = 4000;
    final line = _line('这是一句用来测试染色收尾的歌词', 0);

    test('距下一句还有 80ms 时返回 1.0', () {
      final fraction = playedFraction(
        line,
        const Duration(milliseconds: nextMs - 80),
        nextTimestamp: const Duration(milliseconds: nextMs),
      );
      expect(fraction, 1.0);
    });

    test('距下一句 79 / 40 / 1 / 0 ms 都是 1.0', () {
      for (final remain in <int>[79, 40, 1, 0]) {
        final fraction = playedFraction(
          line,
          Duration(milliseconds: nextMs - remain),
          nextTimestamp: const Duration(milliseconds: nextMs),
        );
        expect(fraction, 1.0, reason: 'remain=$remain');
      }
    });

    test('距下一句 200ms 时仍按比例（不受影响）', () {
      final fraction = playedFraction(
        line,
        const Duration(milliseconds: nextMs - 200),
        nextTimestamp: const Duration(milliseconds: nextMs),
      );
      expect(fraction, closeTo(0.95, 0.001));
    });

    test('中段进度不被抬高', () {
      final fraction = playedFraction(
        line,
        const Duration(milliseconds: 1000),
        nextTimestamp: const Duration(milliseconds: nextMs),
      );
      expect(fraction, closeTo(0.25, 0.001));
    });

    test('还没开始唱时是 0', () {
      final fraction = playedFraction(
        line,
        const Duration(milliseconds: -500),
        nextTimestamp: const Duration(milliseconds: nextMs),
      );
      expect(fraction, 0.0);
    });

    test('没有下一句时用 fallback 时长，末尾同样补满', () {
      final lone = _line('最后一句', 0);
      expect(
        playedFraction(lone, const Duration(milliseconds: 4000 - 50)),
        1.0,
      );
    });
  });
}
