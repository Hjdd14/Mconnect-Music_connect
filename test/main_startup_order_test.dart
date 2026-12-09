import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 启动链护栏（源码级）。
///
/// 为什么是"读源码断言顺序"而不是"跑一遍 main"：
/// `_bootstrap()` 直接执行会去碰 Hive 目录、SecurityContext、audio_service 的
/// 平台通道，在测试环境里根本跑不起来（也没有任何地方能注入假实现）。而这里要
/// 守住的恰恰是**语句的先后关系**——那正是最容易在重构里被静默打乱、且没有任何
/// 现有测试能发现的东西。仓库里 `version_sync_test.dart` 已经用过同一手法
/// （扫源码守文档一致性），这里沿用。
///
/// 背景：冷启动曾在 `runApp` 之前串行 await 六件事，其中
/// (a) CA bundle 与 Hive 打开互不相关却串行；
/// (b) home-screen widget bridge 有一次平台通道往返，却挡在第一帧前面。
/// 这两处已在 v1.7.0 收敛，本文件防止它们退回去。
void main() {
  final source = File('lib/main.dart').readAsStringSync();

  int indexOf(String needle) {
    final at = source.indexOf(needle);
    expect(at, isNot(-1), reason: 'main.dart 里找不到：$needle');
    return at;
  }

  test('CA bundle 与 Hive 打开在同一个 Future.wait 里并行，而不是串行 await', () {
    // 串行写法：两个独立 await 各占一行。
    expect(
      source.contains('await installBundledCaBundle();'),
      isFalse,
      reason: 'installBundledCaBundle 不应再单独 await —— 它应与 _openSettingsBox 并行',
    );
    expect(
      source.contains('await _openSettingsBox();'),
      isFalse,
      reason: '_openSettingsBox 不应再单独 await —— 它应与 installBundledCaBundle 并行',
    );

    // 并行写法：两个调用作为表达式出现在同一个 Future.wait 列表里。
    final waitAt = indexOf('await Future.wait<void>([');
    final caAt = indexOf('installBundledCaBundle(),');
    final boxAt = indexOf('_openSettingsBox(),');
    expect(
      caAt,
      greaterThan(waitAt),
      reason: 'installBundledCaBundle() 必须在 Future.wait 列表内',
    );
    expect(
      boxAt,
      greaterThan(waitAt),
      reason: '_openSettingsBox() 必须在 Future.wait 列表内',
    );
  });

  test('diagnostics 初始化仍在 Hive 之后（Windows 曾因次序反转卡死目录读取）', () {
    final boxAt = indexOf('_openSettingsBox(),');
    final diagnosticsAt = indexOf('diagnostics.initialize()');
    expect(
      diagnosticsAt,
      greaterThan(boxAt),
      reason: 'diagnostics.initialize 必须晚于 Hive box 打开，否则 Windows 桌面起不来',
    );
  });

  // 真正的首帧入口是 _bootstrap 里那次 runApp(ProviderScope(...))；main() 的
  // catch 分支还有一个 runApp(_StartupErrorApp(...))，用 'runApp(' 会匹配到它。
  const realRunApp = 'runApp(\n    ProviderScope(';

  test('WidgetBridge 初始化挪到 runApp 之后且不被 await', () {
    final runAppAt = indexOf(realRunApp);
    final bridgeAt = indexOf('WidgetBridge.initialize(');
    expect(
      bridgeAt,
      greaterThan(runAppAt),
      reason: 'widget bridge 要平台通道往返，不能挡在第一帧前面',
    );
    expect(
      source.contains('unawaited(') &&
          source.contains('WidgetBridge.initialize('),
      isTrue,
      reason: 'WidgetBridge.initialize 必须包在 unawaited(...) 里',
    );
  });

  test('BackgroundAudioInitializer 仍留在 runApp 之前（播放前必须就绪）', () {
    final audioAt = indexOf('BackgroundAudioInitializer.initialize(');
    final runAppAt = indexOf(realRunApp);
    expect(
      audioAt,
      lessThan(runAppAt),
      reason: 'audio_service 会话必须在首帧前绑定，不能被挪到 runApp 之后',
    );
  });
}
