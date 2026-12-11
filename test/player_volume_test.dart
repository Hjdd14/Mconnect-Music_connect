import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';

/// 音量 / 静音（2026-12 本轮）的回归网。
///
/// 不启动任何真实音频：控制器是一个只记录 setVolume 的假实现，与
/// player_provider_test.dart 里的 _FakeAudioController 同一形态（那边是私有类，
/// 不能跨文件复用，这里按同一份接口再写一个最小的）。
class _RecordingAudioController implements PlayerAudioController {
  final List<double> volumeChanges = [];
  double _volume = 1.0;
  bool _playing = false;

  @override
  bool get playing => _playing;

  @override
  Duration get position => Duration.zero;

  @override
  double get volume => _volume;

  @override
  Stream<Duration> get positionStream => const Stream.empty();

  @override
  Stream<Duration?> get durationStream => const Stream.empty();

  @override
  Stream<AudioPlaybackState> get playerStateStream => const Stream.empty();

  @override
  Future<void> stop() async {}

  @override
  Future<void> setUrl(String url) async {}

  @override
  Future<void> play() async {
    _playing = true;
  }

  @override
  Future<void> pause() async {
    _playing = false;
  }

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    volumeChanges.add(volume);
  }

  @override
  Future<void> applyEqualizer({
    required bool enabled,
    required List<double> bandGains,
  }) async {}

  @override
  Future<void> dispose() async {}
}

PlayerNotifier _notifier([_RecordingAudioController? controller]) {
  return PlayerNotifier(
    audioController: controller ?? _RecordingAudioController(),
    audioControllerFactory: _RecordingAudioController.new,
    keepAliveController: const NoopPlaybackKeepAliveController(),
    notificationController: const NoopPlaybackNotificationController(),
    stuckWatchdogInterval: Duration.zero,
    playbackHealthCheckInterval: Duration.zero,
  );
}

/// Lets the fire-and-forget continuation of a volume write run.
Future<void> _settle() async {
  await Future<void>.delayed(Duration.zero);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlayerState carries volume and mute', () {
    test('defaults are full volume and unmuted', () {
      const state = PlayerState();
      expect(state.volume, 1.0);
      expect(state.isMuted, isFalse);
    });

    test('copyWith round-trips both fields', () {
      const state = PlayerState();
      final quiet = state.copyWith(volume: 0.35, isMuted: true);
      expect(quiet.volume, 0.35);
      expect(quiet.isMuted, isTrue);
      // copyWith must not resurrect the old values on the untouched field.
      expect(quiet.copyWith(volume: 0.9).isMuted, isTrue);
    });

    test('different volumes are different states', () {
      const state = PlayerState();
      final loud = state.copyWith(volume: 0.8);
      final quiet = state.copyWith(volume: 0.3);
      expect(loud == quiet, isFalse);
      expect(loud.hashCode == quiet.hashCode, isFalse);
      expect(state == state.copyWith(volume: 1.0), isTrue);

      // 静音也必须参与相等：否则点静音按钮时 StateNotifier 认为"没变"，
      // 界面上的图标和滑条都不会跟着动。
      expect(state == state.copyWith(isMuted: true), isFalse);
    });
  });

  group('setVolume', () {
    test('state and controller agree', () async {
      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);
      addTearDown(notifier.dispose);

      await notifier.setVolume(0.5);

      expect(notifier.state.volume, 0.5);
      expect(notifier.state.isMuted, isFalse);
      expect(controller.volume, 0.5);
      expect(controller.volumeChanges.last, 0.5);
    });

    test('clamps out-of-range values instead of trusting the slider', () async {
      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);
      addTearDown(notifier.dispose);

      await notifier.setVolume(2.4);
      expect(notifier.state.volume, 1.0);
      expect(controller.volume, 1.0);

      await notifier.setVolume(-3);
      expect(notifier.state.volume, 0.0);
      expect(controller.volume, 0.0);
    });

    test('setting a level clears mute', () async {
      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);
      addTearDown(notifier.dispose);

      await notifier.setVolume(0.4);
      await notifier.toggleMute();
      expect(notifier.state.isMuted, isTrue);

      await notifier.setVolume(0.6);
      expect(notifier.state.isMuted, isFalse);
      expect(controller.volume, 0.6);
    });

    test('an unchanged level does not write the controller again', () async {
      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);
      addTearDown(notifier.dispose);

      await notifier.setVolume(0.5);
      final writes = controller.volumeChanges.length;
      await notifier.setVolume(0.5);
      expect(controller.volumeChanges.length, writes);
    });
  });

  group('toggleMute', () {
    test('mutes to zero and back without losing the level', () async {
      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);
      addTearDown(notifier.dispose);

      await notifier.setVolume(0.42);

      await notifier.toggleMute();
      expect(notifier.state.isMuted, isTrue);
      expect(notifier.state.volume, 0.42, reason: '静音必须保留用户电平');
      expect(controller.volume, 0.0);

      await notifier.toggleMute();
      expect(notifier.state.isMuted, isFalse);
      expect(controller.volume, 0.42);
    });

    test('starts from the default level', () async {
      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);
      addTearDown(notifier.dispose);

      await notifier.toggleMute();
      expect(controller.volume, 0.0);

      await notifier.toggleMute();
      expect(controller.volume, 1.0);
    });
  });

  group('fades and the volume watchdog respect the user level', () {
    test('a full fade envelope lands on the user volume, not on 1.0', () async {
      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);
      addTearDown(notifier.dispose);

      await notifier.setVolume(0.4);
      controller.volumeChanges.clear();

      // 关掉淡入淡出会让它把"满电平"写一次。换算必须发生在写控制器之前，
      // 否则取消淡入淡出就等于把音量悄悄拉回 100%。
      notifier.setFadeOptions(
        enabled: false,
        duration: const Duration(milliseconds: 200),
      );
      await _settle();

      expect(controller.volumeChanges, isNotEmpty);
      expect(controller.volumeChanges.last, 0.4);
    });

    test('muted swallows the fade envelope entirely', () async {
      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);
      addTearDown(notifier.dispose);

      await notifier.setVolume(0.7);
      await notifier.toggleMute();
      controller.volumeChanges.clear();

      notifier.setFadeOptions(
        enabled: false,
        duration: const Duration(milliseconds: 200),
      );
      await _settle();

      expect(controller.volumeChanges, isNotEmpty);
      expect(controller.volumeChanges.last, 0.0);
    });
  });

  group('persistence', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('mconnect_volume_test_');
      Hive.init(tempDir.path);
      await Hive.openBox('settings');
    });

    tearDown(() async {
      try {
        await Hive.close().timeout(const Duration(seconds: 3));
      } catch (_) {}
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('volume and mute reach the settings box', () async {
      final notifier = _notifier();
      addTearDown(notifier.dispose);

      await notifier.setVolume(0.33);
      await notifier.toggleMute();
      await _settle();

      final box = Hive.box('settings');
      expect(box.get('player_volume'), 0.33);
      expect(box.get('player_muted'), isTrue);
    });

    test('a fresh notifier restores what was stored and applies it', () async {
      final first = _notifier();
      await first.setVolume(0.25);
      await _settle();
      first.dispose();

      final controller = _RecordingAudioController();
      final second = _notifier(controller);
      addTearDown(second.dispose);
      await _settle();

      expect(second.state.volume, 0.25);
      expect(second.state.isMuted, isFalse);
      // 恢复不只是改 state：控制器也必须真的收到这个电平。
      expect(controller.volume, 0.25);
    });

    test('a stored mute comes back muted', () async {
      final first = _notifier();
      await first.setVolume(0.5);
      await first.toggleMute();
      await _settle();
      first.dispose();

      final controller = _RecordingAudioController();
      final second = _notifier(controller);
      addTearDown(second.dispose);
      await _settle();

      expect(second.state.isMuted, isTrue);
      expect(second.state.volume, 0.5);
      expect(controller.volume, 0.0);
    });

    test('a closed box never throws into the playback path', () async {
      await Hive.close();

      final controller = _RecordingAudioController();
      final notifier = _notifier(controller);

      await notifier.setVolume(0.8);
      await notifier.toggleMute();
      await _settle();

      expect(notifier.state.volume, 0.8);
      expect(notifier.state.isMuted, isTrue);
      expect(controller.volume, 0.0);
      notifier.dispose();
    });
  });
}
