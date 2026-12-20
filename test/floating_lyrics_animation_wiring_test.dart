import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/core/lyrics/lyrics_animation_catalog.dart';
import 'package:mconnect/core/lyrics/lyrics_overlay_config.dart';
import 'package:mconnect/core/lyrics/lyrics_overlay_frame.dart';
import 'package:mconnect/core/lyrics/lyrics_overlay_sink.dart';
import 'package:mconnect/features/floating_lyrics/data/floating_lyrics_models.dart';
import 'package:mconnect/features/floating_lyrics/data/sinks/android_floating_lyrics_sink.dart';
import 'package:mconnect/features/floating_lyrics/data/sinks/desktop_lyrics_sinks.dart';
import 'package:mconnect/features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/lyrics/models/lyrics_line.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';

/// 2026-12-03 用户反馈：设置里选了「淡入 + 220ms」，实际歌词瞬间跳到下一行。
///
/// 这条链路有四个可断的接头，任何一处断了都表现为「设置了但没动画」：
///   1. 设置页 → FloatingLyricsSettings（写入的是不是同一个 provider）；
///   2. settings → LyricsOverlayConfig.toJson（三个键有没有序列化出去）；
///   3. Dart → 原生 configure/update（帧是不是带着这三个键，且只在行变化时发）；
///   4. 原生 ParseLineTransition（字符串 id 必须逐字一致，否则静默回落）。
///
/// 这里把 1~3 钉住；4 用「读一次 C++ 源里的 id 表」的源码契约测试钉住
/// （只在含 windows/runner 的检出上有意义，否则跳过而不是假装通过）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'mconnect_lyrics_anim_test_',
    );
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.mconnect.mconnect/floating_lyrics'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.mconnect.mconnect/taskbar_lyrics'),
          null,
        );
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('设置 → 配置序列化', () {
    test('行动画、时长、窗口动画原样进入 LyricsOverlayConfig.toJson', () {
      const settings = FloatingLyricsSettings(
        lineAnimation: LyricsLineTransition.fade,
        animationDurationMs: 220,
        easing: LyricsEasing.easeOut,
        windowAnimation: LyricsWindowTransition.fade,
        reduceMotion: false,
      );

      final json = settings.toOverlayConfig().toJson();

      expect(json['lineAnimation'], 'fade');
      expect(json['animationDurationMs'], 220);
      expect(json['easing'], 'easeOut');
      expect(json['windowAnimation'], 'fade');
      expect(
        json['reduceMotion'],
        false,
        reason: 'reduceMotion=true 时原生把任何动画都降级成硬切',
      );
      expect(settings.toOverlayConfig().animationsEnabled, isTrue);
    });

    test('reduceMotion 会关掉动画开关，但它不该默认是开的', () {
      const settings = FloatingLyricsSettings(reduceMotion: true);

      expect(settings.toOverlayConfig().animationsEnabled, isFalse);
      expect(settings.toOverlayConfig().toJson()['reduceMotion'], isTrue);
      // 默认值必须是「不减少动态效果」，否则用户选什么都看不到。
      expect(const FloatingLyricsSettings().reduceMotion, isFalse);
      expect(const TaskbarLyricsSettings().reduceMotion, isFalse);
    });

    test('预设时长吸附后仍是 220，不会被静默改成 0', () {
      expect(
        FloatingLyricsSettings.clampAnimationDurationMs(220),
        220,
        reason: '220 本来就在可选列表里；被吸附成 0 就是「无动画」',
      );
      expect(LyricsAnimationCatalog.supportedDurationsMs, contains(220));
    });
  });

  group('sink 通道参数', () {
    test('悬浮歌词的 configure/update 都带三个动画键', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('com.mconnect.mconnect/floating_lyrics');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return true;
          });

      final sink = WindowsFloatingLyricsSink(channel: channel);
      const config = LyricsOverlayConfig(
        surface: LyricsSurface.floating,
        enabled: true,
        lineAnimation: LyricsLineTransition.fade,
        animationDurationMs: 220,
        easing: LyricsEasing.easeOut,
        windowAnimation: LyricsWindowTransition.fade,
        reduceMotion: false,
      );

      await sink.configure(config);
      await sink.update(
        const LyricsOverlayFrame(text: '新的一行', revision: 3),
        config,
      );

      final configureArgs =
          calls.firstWhere((call) => call.method == 'configure').arguments
              as Map<Object?, Object?>;
      expect(configureArgs['lineAnimation'], 'fade');
      expect(configureArgs['animationDurationMs'], 220);
      expect(configureArgs['reduceMotion'], false);

      final updateArgs =
          calls.firstWhere((call) => call.method == 'update').arguments
              as Map<Object?, Object?>;
      expect(
        updateArgs['lineAnimation'],
        'fade',
        reason: '浮窗的 update 也带样式：原生每次 update 都会重读自己的配置',
      );
      expect(updateArgs['animationDurationMs'], 220);
      expect(updateArgs['text'], '新的一行');
    });

    test('任务栏 configure 带动画键，update 只发帧（200ms 热路径省带宽）', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('com.mconnect.mconnect/taskbar_lyrics');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return true;
          });

      final sink = WindowsTaskbarLyricsSink(channel: channel);
      const config = LyricsOverlayConfig(
        surface: LyricsSurface.taskbar,
        enabled: true,
        lineAnimation: LyricsLineTransition.slideLeft,
        animationDurationMs: 200,
        reduceMotion: false,
      );

      await sink.configure(config);
      await sink.update(
        const LyricsOverlayFrame(text: '任务栏一行', revision: 4),
        config,
      );

      final configureArgs =
          calls.firstWhere((call) => call.method == 'configure').arguments
              as Map<Object?, Object?>;
      expect(configureArgs['lineAnimation'], 'slideLeft');
      expect(configureArgs['animationDurationMs'], 200);
      expect(configureArgs['reduceMotion'], false);

      final updateArgs =
          calls.firstWhere((call) => call.method == 'update').arguments
              as Map<Object?, Object?>;
      expect(updateArgs.containsKey('lineAnimation'), isFalse);
      expect(updateArgs['text'], '任务栏一行');
    });
  });

  group('同步循环 → 原生', () {
    test('行变化时推给原生的一帧带着设置里的动画参数', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('com.mconnect.mconnect/floating_lyrics');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return true;
          });

      const document = LyricsDocument(
        lines: [
          LyricsLine(timestamp: Duration.zero, text: '第一行'),
          LyricsLine(timestamp: Duration(seconds: 10), text: '第二行'),
        ],
      );
      final player = _AnimTestPlayerNotifier();
      final container = ProviderContainer(
        overrides: [
          playerProvider.overrideWith((ref) => player),
          lyricsProvider.overrideWith((ref) async => document),
          // Windows 的 sink 只在 Windows 上由 provider 产出；这里注入同一个
          // 实现，让测试跑的就是桌面那条通道。
          desktopLyricsSinksProvider.overrideWith(
            (ref) => <LyricsOverlaySink>[
              WindowsFloatingLyricsSink(channel: channel),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(lyricsProvider.future);
      container.read(floatingLyricsSyncProvider);

      final notifier = container.read(floatingLyricsProvider.notifier);
      await notifier.setLineAnimation(LyricsLineTransition.fade);
      await notifier.setAnimationDurationMs(220);
      await notifier.setEnabled(true);
      await pumpEventQueue();

      player.setPosition(const Duration(seconds: 11));
      await pumpEventQueue();

      final updates = calls
          .where((call) => call.method == 'update')
          .map((call) => call.arguments as Map<Object?, Object?>)
          .toList();
      expect(updates, isNotEmpty);
      final lined = updates.firstWhere((args) => args['text'] == '第二行');
      expect(lined['lineAnimation'], 'fade');
      expect(lined['animationDurationMs'], 220);
      expect(lined['reduceMotion'], false);
      expect(
        lined['lineIndex'],
        1,
        reason: '原生只靠 lineIndex 判断 seek；跳变若被当成 seek 就会跳过动画',
      );
    });

    test('原生侧的行动画/窗口动画 id 与 Dart 枚举逐字一致（防静默回落）', () {
      final source = File('windows/runner/lyrics/lyrics_types.h');
      if (!source.existsSync()) {
        // 非 Windows 检出（或裁剪过的 CI）没有 C++ 源：跳过，而不是假装通过。
        markTestSkipped('windows/runner/lyrics 不在这个检出里');
        return;
      }
      final text = source.readAsStringSync();
      for (final transition in LyricsLineTransition.values) {
        final id = transition.id;
        expect(
          text.contains('"$id"') || text.contains("'$id'"),
          isTrue,
          reason:
              '原生 LineTransitionName 里没有 $id：ParseLineTransition 会静默回落，'
              '用户看到的就是「设置没生效」',
        );
      }
      for (final window in LyricsWindowTransition.values) {
        final id = window.id;
        expect(
          text.contains('"$id"') || text.contains("'$id'"),
          isTrue,
          reason: '原生 WindowTransitionName 里没有 $id',
        );
      }
    });
  });

  group('遗留 / 原生默认值（真正的"设置了没作用"入口）', () {
    test('Android 遗留 sink 把动画设置带进模型（Kotlin 侧另说）', () {
      const config = LyricsOverlayConfig(
        surface: LyricsSurface.floating,
        enabled: true,
        lineAnimation: LyricsLineTransition.slideLeft,
        animationDurationMs: 300,
        easing: LyricsEasing.overshoot,
        windowAnimation: LyricsWindowTransition.slideFromBottom,
        reduceMotion: false,
      );

      final settings = AndroidFloatingLyricsSink.settingsFromConfig(config);
      expect(
        settings.lineAnimation,
        LyricsLineTransition.slideLeft,
        reason: 'settingsFromConfig 原来只搬样式，动画设置在这一层就被丢光了',
      );
      expect(settings.animationDurationMs, 300);
      expect(settings.easing, LyricsEasing.overshoot);
      expect(settings.windowAnimation, LyricsWindowTransition.slideFromBottom);
      expect(settings.reduceMotion, isFalse);

      // 遗留 map 本身按设计冻结（lyrics_sink_dispatch_test 守着），
      // 所以这里只锁"模型带到了位"，不再断言 map 里多出键。
      final json = const FloatingLyricsPayload(text: '一行').toJson(settings);
      expect(json['text'], '一行');
    });

    test('LyricsOverlayConfig 不显式给 reduceMotion 时默认是"播动画"', () {
      const config = LyricsOverlayConfig(
        surface: LyricsSurface.floating,
        lineAnimation: LyricsLineTransition.fade,
        animationDurationMs: 220,
      );
      expect(
        config.reduceMotion,
        isFalse,
        reason: '默认 true 会让任何忘了传该字段的构造点静默变成硬切',
      );
      expect(config.animationsEnabled, isTrue);
    });

    test('原生默认值不是硬切（reduce_motion 默认 false + 构造预配置不传 true）', () {
      final types = File('windows/runner/lyrics/lyrics_types.h');
      final animation = File('windows/runner/lyrics/lyrics_animation.h');
      final window = File('windows/runner/lyrics/floating_lyrics_window.cpp');
      if (!types.existsSync() ||
          !animation.existsSync() ||
          !window.existsSync()) {
        markTestSkipped('windows/runner/lyrics 不在这个检出里');
        return;
      }

      expect(
        RegExp(r'bool\s+reduce_motion\s*=\s*true\s*;')
            .hasMatch(types.readAsStringSync()),
        isFalse,
        reason:
            'FloatingLyricsStyle 默认 true → 任何不带 reduceMotion 的载荷（遗留 map、'
            '旧 Dart 构建、configure 之前的帧）都会被原生当成"用户要求硬切"',
      );
      expect(
        RegExp(r'bool\s+reduce_motion_\s*=\s*true\s*;')
            .hasMatch(animation.readAsStringSync()),
        isFalse,
        reason: '两个 animator 的成员默认值同样是硬切',
      );
      expect(
        RegExp(r'line_animator_\.Configure\([\s\S]{0,120}?true\);')
            .hasMatch(window.readAsStringSync()),
        isFalse,
        reason: '构造函数的预配置传 true → 首次 Configure 之前收到的第一帧会硬切',
      );
    });
  });
}

class _AnimTestPlayerNotifier extends PlayerNotifier {
  _AnimTestPlayerNotifier()
    : super(
        audioController: _AnimTestAudioController(),
        audioControllerFactory: () => _AnimTestAudioController(),
      ) {
    state = state.copyWith(
      currentSong: _animTestSong,
      playlist: const <Song>[_animTestSong],
      currentIndex: 0,
      position: Duration.zero,
      duration: const Duration(minutes: 3),
    );
  }

  void setPosition(Duration position) {
    state = state.copyWith(position: position);
  }
}

const _animTestSong = Song(
  id: 'anim-test-song',
  platform: PlatformType.netease,
  name: 'Anim Test',
  artists: [Artist(id: 'artist', name: 'Artist')],
  duration: Duration(minutes: 3),
);

class _AnimTestAudioController implements PlayerAudioController {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _playerStateController =
      StreamController<AudioPlaybackState>.broadcast();

  @override
  bool get playing => false;

  @override
  Duration get position => Duration.zero;

  @override
  double get volume => 1.0;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<AudioPlaybackState> get playerStateStream =>
      _playerStateController.stream;

  @override
  Future<void> stop() async {}

  @override
  Future<void> setUrl(String url) async {}

  @override
  Future<void> play() async {
    _playerStateController.add(
      const AudioPlaybackState(
        playing: true,
        processingState: just_audio.ProcessingState.ready,
      ),
    );
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> applyEqualizer({
    required bool enabled,
    required List<double> bandGains,
  }) async {}

  @override
  Future<void> dispose() async {
    await _positionController.close();
    await _durationController.close();
    await _playerStateController.close();
  }
}
