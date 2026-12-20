import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mconnect/core/router/player_route.dart';

/// `pushPlayerOnce` 的回归网。
///
/// 这个 helper 存在的理由见它自己的文档：桌面播放栏、桌面浮层面板、迷你胶囊三处
/// 入口过去都是裸 `context.push('/player')`，在播放页里再点一次就多压一层，
/// 用户按一次返回"没反应"、要按两次才回壳层。移动端胶囊早就踩过同一个坑
/// （`test/mini_player_open_guard_test.dart` 守着那一半）。
void main() {
  /// 搭一个最小路由：壳层一个按钮 + 播放页一个可数的 key。
  ///
  /// 用 `find.byKey(..., skipOffstage: false)` 数播放页而不是读
  /// `currentConfiguration`：imperative push 之后 delegate 的 configuration
  /// 仍停在壳层路由，只有页面树里会真的多出一层。
  Future<GoRouter> pumpHarness(
    WidgetTester tester, {
    required String initial,
  }) async {
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Builder(
              builder: (inner) => TextButton(
                onPressed: () => pushPlayerOnce(inner),
                child: const Text('打开播放页'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: playerRoutePath,
          builder: (context, state) => Scaffold(
            body: Column(
              children: [
                const SizedBox(key: Key('player-page')),
                Text('from=${state.uri.queryParameters['from'] ?? ''}'),
              ],
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('从壳层打开：压入一层播放页，并带上 from=来源', (tester) async {
    await pumpHarness(tester, initial: '/');
    await tester.tap(find.text('打开播放页'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('player-page'), skipOffstage: false),
      findsOneWidget,
    );
    expect(find.text('from=/'), findsOneWidget, reason: '来源要能回传，便于返回逻辑');
  });

  testWidgets('已经在播放页时再调用：不再压入第二层', (tester) async {
    final router = await pumpHarness(tester, initial: playerRoutePath);
    expect(
      find.byKey(const Key('player-page'), skipOffstage: false),
      findsOneWidget,
    );

    // 直接把 helper 挂在播放页里触发一次：这正是「在播放页点沉浸播放」的形状。
    final context = tester.element(find.byKey(const Key('player-page')));
    pushPlayerOnce(context);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('player-page'), skipOffstage: false),
      findsOneWidget,
      reason: '第二次 push 会让用户按一次返回"没反应"（桌面端旧行为）',
    );
    // 直接以 /player 为初始路由时它本身就是根，没有可返回的壳层；这里只验证
    // "没有多压一层"——如果 helper 真的 push 了，栈里会变成两层，而
    // canPop 会变 true。
    expect(
      router.canPop(),
      isFalse,
      reason: '多压一层会凭空造出可返回的栈，用户按一次返回就会回到同一个播放页',
    );
  });

  testWidgets('反证：裸 push 在播放页里会叠成两层（helper 守的就是这个）', (tester) async {
    // 这条不是"测试 helper"，而是把 helper 存在的理由钉成红灯：如果哪天有人把
    // helper 改回裸 push，上面两条会一起失效，而这条会继续说明失效的后果。
    await pumpHarness(tester, initial: '/');
    await tester.tap(find.text('打开播放页'));
    await tester.pumpAndSettle();

    final context = tester.element(find.byKey(const Key('player-page')));
    unawaited(context.push(playerRoutePath));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('player-page'), skipOffstage: false),
      findsNWidgets(2),
      reason: '裸 push 会压第二层：这正是"桌面端点两次、按一次返回没反应"的成因',
    );
  });

  testWidgets('从壳层进入后再从播放页调用：层数仍为 1', (tester) async {
    await pumpHarness(tester, initial: '/');
    await tester.tap(find.text('打开播放页'));
    await tester.pumpAndSettle();

    final context = tester.element(find.byKey(const Key('player-page')));
    pushPlayerOnce(context);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('player-page'), skipOffstage: false),
      findsOneWidget,
    );
  });
}
