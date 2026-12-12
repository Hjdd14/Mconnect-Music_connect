import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// R5: Android predictive back.
///
/// Two separate things have to hold, and only one of them is a manifest flag:
///
/// 1. `MainActivity` opts in with `android:enableOnBackInvokedCallback="true"`
///    (without it Android 13+ keeps the legacy `onBackPressed` dispatch and the
///    predictive-back animation never appears);
/// 2. the player screen must **not** intercept the system back. The page already
///    has its own swipe-down-to-close gesture, and the old bug class in this app
///    is an interceptor that consumes back and traps the user on a route whose
///    only visible exit is a gesture. So this file pins "no PopScope" as a
///    decision, not an accident.
///
/// These are source assertions on purpose: the manifest is not loaded by a widget
/// test, and a grep-style guard is the only thing that fails when someone
/// re-adds a `PopScope` six months from now.
void main() {
  test('MainActivity opts into predictive back', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();

    expect(
      manifest,
      contains('android:enableOnBackInvokedCallback="true"'),
      reason: 'Android 13+ 只有在 activity 上声明该属性时才会走 predictive back',
    );

    // The attribute must be on MainActivity, not on <application> (where it is
    // not a valid attribute and would be ignored at runtime).
    final activity = RegExp(
      r'<activity\s+android:name="\.MainActivity"[\s\S]*?>',
    ).firstMatch(manifest);
    expect(activity, isNotNull, reason: 'MainActivity 的 <activity> 块不见了');
    expect(
      activity!.group(0),
      contains('android:enableOnBackInvokedCallback="true"'),
    );

    final application = RegExp(r'<application\s[\s\S]*?>').firstMatch(manifest);
    expect(
      application?.group(0),
      isNot(contains('enableOnBackInvokedCallback')),
    );
  });

  test('播放页不拦截系统返回（下滑关闭仍是页面自己的退出路径）', () {
    final player = File(
      'lib/features/player/presentation/screens/player_screen.dart',
    ).readAsStringSync();

    expect(
      player,
      isNot(contains('PopScope')),
      reason:
          '拦截返回会让"下滑关闭"从手势退路变成唯一退路，'
          '一旦手势失效用户就困在播放页',
    );
    expect(player, isNot(contains('WillPopScope')));
    expect(player, isNot(contains('onPopInvoked')));

    // The gesture itself must stay: it is the documented exit path.
    expect(player, contains('_handleDismissDragUpdate'));
    expect(player, contains('_handleDismissDragEnd'));
    expect(player, contains('_returnToSource'));
  });
}
