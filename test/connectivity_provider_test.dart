import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/connectivity_provider.dart';

/// 切网抖动必须只产出一次状态，否则首页/榜单会被打成请求风暴。
///
/// 这是真实场景：Android 在 WiFi ↔ 4G 之间切换时会连发多次 connectivity 事件。
/// `Stream.distinct()` 挡不住 false→true→false 的来回抖，所以这里自己实现
/// "窗口内只认最终落点"。
void main() {
  const gap = Duration(milliseconds: 40);

  test('窗口内的同值抖动只产出一次', () async {
    final source = StreamController<bool>();
    final emitted = <bool>[];
    final sub = debounceDistinct(source.stream, gap).listen(emitted.add);

    source.add(true);
    source.add(true);
    source.add(true);
    await Future<void>.delayed(gap * 3);

    expect(emitted, [true], reason: '三次同值事件必须只产出一次');
    await sub.cancel();
    await source.close();
  });

  test('切网过程中只产出最终落点（false→true→false 不产出中间态）', () async {
    final source = StreamController<bool>();
    final emitted = <bool>[];
    final sub = debounceDistinct(source.stream, gap).listen(emitted.add);

    source.add(false);
    await Future<void>.delayed(gap ~/ 4);
    source.add(true);
    await Future<void>.delayed(gap ~/ 4);
    source.add(false);
    await Future<void>.delayed(gap * 3);

    expect(
      emitted,
      [false],
      reason: '三次抖动只应产出最终落点一次；中间那个 true 绝不能漏出去，否则消费方会白刷一轮',
    );
    await sub.cancel();
    await source.close();
  });

  test('稳定后的真实变化会被产出，且不与上次值重复', () async {
    final source = StreamController<bool>();
    final emitted = <bool>[];
    final sub = debounceDistinct(source.stream, gap).listen(emitted.add);

    source.add(false);
    await Future<void>.delayed(gap * 3);
    source.add(true);
    await Future<void>.delayed(gap * 3);
    source.add(true);
    await Future<void>.delayed(gap * 3);

    expect(emitted, [false, true]);
    await sub.cancel();
    await source.close();
  });

  test('关闭时把尚未 settle 的值补发出来，不丢最后一次状态', () async {
    final source = StreamController<bool>();
    final emitted = <bool>[];
    final sub = debounceDistinct(source.stream, gap).listen(emitted.add);

    source.add(true);
    await source.close();
    await Future<void>.delayed(gap ~/ 2);

    expect(emitted, [true]);
    await sub.cancel();
  });
}
