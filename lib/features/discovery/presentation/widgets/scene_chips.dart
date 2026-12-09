import 'package:flutter/material.dart';

import '../../domain/listening_scene.dart';

/// 场景 chip 文案的解析函数（测试与 ARB 接线都用它替换默认实现）。
typedef SceneChipLabelBuilder = String Function(
  BuildContext context,
  ListeningScene scene,
);

/// 发现页的「场景 / 心情」横滑入口。
///
/// 刻意**不认识 provider、不取数据**：点一下就把场景交给 [onSceneTap]，由调用方
/// 决定 push 哪个路由。这样 widget 测试不需要登录态、不需要平台桩，渲染与回调
/// 可以独立验证（发现页本身是全 app 最重的一屏，不该为了测几个 chip 拖进整套
/// 平台适配器）。
class SceneChips extends StatelessWidget {
  const SceneChips({
    super.key,
    required this.onSceneTap,
    this.scenes = listeningScenes,
    this.labelBuilder,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
  });

  /// 点击回调。只传场景、不传 index：调用方按 [ListeningScene.id] 决定路由，
  /// 场景表换顺序时不会串味。
  final ValueChanged<ListeningScene> onSceneTap;

  /// 要渲染的场景，默认就是全部八个（测试可传子集）。
  final List<ListeningScene> scenes;

  /// 文案解析；默认走 [listeningSceneLabel]（当前返回英文占位）。
  final SceneChipLabelBuilder? labelBuilder;

  final EdgeInsetsGeometry padding;

  /// chips 行的固定高度。
  ///
  /// 必须是常量而不是靠内容撑开：横滑 `ListView` 在无界高度约束下会直接抛
  /// "Vertical viewport was given unbounded height"，而发现页把它放在
  /// `SingleChildScrollView` 的 Column 里，纵向约束恰恰是无界的。
  static const double height = 48;

  @override
  Widget build(BuildContext context) {
    final resolve = labelBuilder ?? listeningSceneLabel;
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: scenes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final scene = scenes[index];
          return ActionChip(
            // key 用 id：测试与 Lead 接线都靠它定位单个 chip。
            key: ValueKey<String>('scene-chip-${scene.id}'),
            avatar: Icon(scene.icon, size: 18),
            label: Text(resolve(context, scene)),
            onPressed: () => onSceneTap(scene),
          );
        },
      ),
    );
  }
}
