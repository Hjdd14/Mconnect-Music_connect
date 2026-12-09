import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/lyrics/lyrics_overlay_frame.dart';
import 'package:mconnect/features/floating_lyrics/data/floating_lyrics_models.dart';

/// 覆盖「自定义 + 智能时长」这条链路的持久化与序列化边界。
void main() {
  group('自定义时长不再被吸附到预设档位', () {
    test('任意 0-1000 的整数都原样保留', () {
      expect(FloatingLyricsSettings.clampAnimationDurationMs(237), 237);
      expect(FloatingLyricsSettings.clampAnimationDurationMs(1), 1);
      expect(FloatingLyricsSettings.clampAnimationDurationMs(999), 999);
      expect(TaskbarLyricsSettings.clampAnimationDurationMs(237), 237);
    });

    test('越界值被夹到 0 / 1000', () {
      expect(FloatingLyricsSettings.clampAnimationDurationMs(-40), 0);
      expect(FloatingLyricsSettings.clampAnimationDurationMs(5000), 1000);
    });
  });

  group('smartAnimationDuration 持久化', () {
    test('浮窗：JSON 往返保真', () {
      const settings = FloatingLyricsSettings(
        smartAnimationDuration: false,
        animationDurationMs: 237,
      );
      final restored = FloatingLyricsSettings.fromJson(settings.toJson());
      expect(restored.smartAnimationDuration, isFalse);
      expect(restored.animationDurationMs, 237);
    });

    test('浮窗：缺键按默认开启（老 Hive 记录）', () {
      final json = const FloatingLyricsSettings().toJson()
        ..remove('smartAnimationDuration');
      expect(
        FloatingLyricsSettings.fromJson(json).smartAnimationDuration,
        isTrue,
      );
    });

    test('任务栏：JSON 往返保真 + 缺键默认开启', () {
      const settings = TaskbarLyricsSettings(
        smartAnimationDuration: false,
        animationDurationMs: 260,
      );
      final restored = TaskbarLyricsSettings.fromJson(settings.toJson());
      expect(restored.smartAnimationDuration, isFalse);
      expect(restored.animationDurationMs, 260);

      final json = const TaskbarLyricsSettings().toJson()
        ..remove('smartAnimationDuration');
      expect(
        TaskbarLyricsSettings.fromJson(json).smartAnimationDuration,
        isTrue,
      );
    });

    test('copyWith 能单独改智能开关', () {
      const settings = FloatingLyricsSettings();
      expect(
        settings.copyWith(smartAnimationDuration: false).smartAnimationDuration,
        isFalse,
      );
      expect(settings.smartAnimationDuration, isTrue);
    });
  });

  group('帧协议', () {
    test('默认 -1 表示不覆盖 configure 的时长', () {
      expect(const LyricsOverlayFrame(text: 'x').transitionDurationMs, -1);
      expect(
        const LyricsOverlayFrame(text: 'x').toJson()['transitionDurationMs'],
        -1,
      );
    });

    test('每帧时长会进 JSON，且能被 copyWith 覆盖', () {
      final frame = const LyricsOverlayFrame(
        text: 'x',
      ).copyWith(transitionDurationMs: 180);
      expect(frame.toJson()['transitionDurationMs'], 180);
    });
  });
}
