import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// 全屏播放页的路由路径。
///
/// 放在这里而不是某个 widget 文件里：桌面播放栏、浮层面板、迷你胶囊三处都要用
/// 同一个字面量，散落定义迟早会有一处写成 '/Player' 而静默失效。
const String playerRoutePath = '/player';

/// 打开全屏播放页，**已经在播放页时什么都不做**。
///
/// 为什么需要这个守卫：`/player` 是压在壳层之上的整页路由，每次裸 `push` 都会
/// 再压一层。移动端迷你胶囊早就踩过并修过（连点十次 → 十层播放页，每层自带全屏
/// 模糊与自己的定时器，直接卡死），但桌面播放栏、桌面浮层面板与它们的三处入口
/// 一直是裸 push：在播放页里再点一次"沉浸播放"，整栈就多一层，用户按一次返回
/// 看起来"没反应"，要按两次才回得到壳层。
///
/// 这里**只做路径判断**，不做时间冷却：仓库自带的回归测试会在几毫秒内
/// 「打开 → 关掉 → 再打开」，任何冷却都会让第二次打开失效。连点竞态那一半由
/// `MiniPlayerBar` 自己的 `_pushInFlight` 负责（它需要 per-instance 状态，
/// 放在无状态 helper 里做不到）。
void pushPlayerOnce(BuildContext context) {
  final here = GoRouterState.of(context).uri;
  if (here.path == playerRoutePath) return;
  context.push(
    Uri(
      path: playerRoutePath,
      queryParameters: {'from': here.toString()},
    ).toString(),
  );
}
