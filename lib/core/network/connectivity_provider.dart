import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 设备是否"有网"（radio 状态，不代表某个接口一定可达）。
///
/// 抽象成接口是为了能在测试里注入 —— `connectivity_plus` 走的是平台通道，
/// widget 测试里拿不到真事件。
abstract class ConnectivityProbe {
  Future<bool> checkOnline();
  Stream<bool> get onlineChanges;
}

/// 真实实现：把 `connectivity_plus` 的 `List<ConnectivityResult>` 压成 bool。
///
/// 只要列表里出现一个非 `none` 的结果就算在线 —— 双栈（WiFi + 蜂窝）同时
/// 存在时插件会给出两个结果，任何一个可路由就够用。
class PluginConnectivityProbe implements ConnectivityProbe {
  PluginConnectivityProbe([Connectivity? connectivity])
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  static bool _isOnline(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  @override
  Future<bool> checkOnline() async =>
      _isOnline(await _connectivity.checkConnectivity());

  @override
  Stream<bool> get onlineChanges =>
      _connectivity.onConnectivityChanged.map(_isOnline);
}

/// 注入点：测试用 `overrideWithValue` 换成假探针。
final connectivityProbeProvider = Provider<ConnectivityProbe>(
  (ref) => PluginConnectivityProbe(),
);

/// 全局网络状态流。
///
/// 为什么必须防抖：Android 在 WiFi ↔ 4G 切换时会连发多次事件（有时 3~5 次，
/// 间隔几十毫秒）。直接拿它去 `ref.invalidate` 首页/榜单的 provider，就是一次
/// 请求风暴 —— `download_provider.dart` 里那段"只在有积压时才订阅"的注释
/// 已经在防同一个东西。这里统一做去重 + 防抖，消费方不必各自处理。
final networkStatusProvider = StreamProvider<bool>((ref) async* {
  final probe = ref.watch(connectivityProbeProvider);
  yield await probe.checkOnline();
  yield* debounceDistinct(probe.onlineChanges, const Duration(seconds: 1));
});

/// 去重 + 防抖：窗口内只保留最后一个目标值，且与上次产出的值相同就不产出。
///
/// 与 `Stream.distinct()` 的区别：distinct 只能过滤"值和上一个完全相同"的连续
/// 事件，挡不住 false→true→false 这种来回抖；这里以 `gap` 为窗口，窗口内只认
/// 最终落点，因此切网过程中不会产出中间状态。
Stream<bool> debounceDistinct(Stream<bool> source, Duration gap) {
  final controller = StreamController<bool>();
  Timer? timer;
  bool? pending;
  bool? lastEmitted;
  StreamSubscription<bool>? subscription;

  void settle() {
    final value = pending;
    if (value == null || value == lastEmitted) return;
    lastEmitted = value;
    if (!controller.isClosed) controller.add(value);
  }

  subscription = source.listen(
    (value) {
      // 与"正在等待的那个值"相同就不重置计时，否则持续抖动会永远settle不了。
      if (value == pending) return;
      pending = value;
      timer?.cancel();
      timer = Timer(gap, settle);
    },
    onError: (Object error, StackTrace stack) {
      if (!controller.isClosed) controller.addError(error, stack);
    },
    onDone: () {
      timer?.cancel();
      settle();
      if (!controller.isClosed) controller.close();
    },
  );

  controller.onCancel = () {
    timer?.cancel();
    subscription?.cancel();
  };
  return controller.stream;
}
