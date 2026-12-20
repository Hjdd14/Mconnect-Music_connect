import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// R5: Android predictive back.
///
/// Two separate things have to hold, and only one of them is a manifest flag:
///
/// 1. `MainActivity` must NOT opt in to predictive back: with the opt-in the
///    system back on a secondary page finished the Activity and dropped to the
///    launcher instead of popping the go_router page (2026-12-17);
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
  test('MainActivity keeps the legacy back dispatch so go_router can pop', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();

    // Regression (2026-12-17): opting MainActivity into predictive back
    // (`enableOnBackInvokedCallback="true"`, added in R5) made the Android
    // system back button on a secondary page finish the Activity and drop to
    // the launcher instead of popping the page. Without the opt-in the button
    // goes through FlutterActivity.onBackPressed -> Flutter popRoute ->
    // go_router's nested navigator, which returns to the previous page.
    final activity = RegExp(
      r'<activity\s+android:name="\.MainActivity"[\s\S]*?>',
    ).firstMatch(manifest);
    expect(activity, isNotNull, reason: 'MainActivity 的 <activity> 块不见了');
    // Must be explicitly FALSE, not merely absent: on Android 15+ apps
    // targeting SDK 35+ opt into predictive back by default even without the
    // attribute. Absent fixed Android 13/14 second-level pages but left
    // third-level pages (playlist detail) finishing the Activity. An explicit
    // false forces the legacy onBackPressed -> Flutter popRoute path on every
    // Android version, which pops one nested navigator page per back press at
    // any depth.
    expect(
      activity!.group(0),
      contains('android:enableOnBackInvokedCallback="false"'),
      reason: '必须显式关闭预测返回，否则 Android 15+ 仍会跳过 Flutter 弹栈',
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
