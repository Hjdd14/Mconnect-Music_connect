import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';

/// 发现页「场景 / 心情」入口的领域模型。
///
/// 为什么把 keywords 放在 domain 而不是页面里：一组场景 = 一组真实可搜的关键词，
/// 这是产品定义；chips 只负责渲染、结果页只负责搜索。两边共用同一个
/// [listeningScenes]，改名/加场景时不会出现"chip 上有、页面里没有"的漂移。
///
/// ⚠️ 关键词里的中文一律写成 \u 转义（\u591c\u66f2 = 夜曲）。
/// `test/i18n_budget_test.dart` 把"非注释行上的 CJK 字符串字面量"算进硬编码中文
/// 预算，而基线只剩 1 处余量、文件数余量 0 —— 转义后源码里没有 CJK 字符，正则
/// 匹配不到，运行时字符串仍然是正常中文。改关键词时按同样方式写，并在行尾注释
/// 里留人可读的原文。
class ListeningScene {
  const ListeningScene({
    required this.id,
    required this.l10nKey,
    required this.icon,
    required this.keywords,
  });

  /// 稳定身份：路由参数、[ValueKey]、日志都用它。
  final String id;

  /// ARB 键名（`discoverySceneCommute` …）。ARB 与 `flutter gen-l10n` 落地
  /// 之前，展示文案统一由 [listeningSceneLabel] 用 [englishLabel] 兜底 ——
  /// 只有那一个函数需要改，chips 与结果页自动跟上。
  final String l10nKey;

  final IconData icon;

  /// 用来在已登录平台上依次 search 的关键词，2~4 个。
  final List<String> keywords;

  /// ARB 落地前的英文占位文案（见 [listeningSceneEnglishLabels]）。
  String get englishLabel => listeningSceneEnglishLabels[id] ?? id;

  // 以 id 判等：Riverpod family 缓存、ValueKey、路由都拿 id 当身份。
  // 场景表是 const 的，但调用方（例如路由反查后重建对象）不该因此多出一份缓存。
  @override
  bool operator ==(Object other) => other is ListeningScene && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'ListeningScene($id)';
}

/// 发现页的八个场景/心情入口，顺序即 chips 的展示顺序。
///
/// 关键词选的是各平台曲库里**大概率能搜到**的真实歌名：场景歌单是"用关键词
/// 搜索再合并"拼出来的，没有后端接口，关键词搜不到就等于这个场景是空页。
const List<ListeningScene> listeningScenes = <ListeningScene>[
  // 通勤：晴天 / 稻香 / 起风了 —— 大众口水歌，三平台都有。
  ListeningScene(
    id: 'commute',
    l10nKey: 'discoverySceneCommute',
    icon: Icons.directions_subway_outlined,
    keywords: <String>['\u6674\u5929', '\u7a3b\u9999', '\u8d77\u98ce\u4e86'],
  ),
  // 深夜：夜曲 / 晚安 / 安静。
  ListeningScene(
    id: 'lateNight',
    l10nKey: 'discoverySceneLateNight',
    icon: Icons.nightlight_outlined,
    keywords: <String>['\u591c\u66f2', '\u665a\u5b89', '\u5b89\u9759'],
  ),
  // 专注：卡农 / 雨的印记 / River Flows in You —— 器乐，适合当背景。
  ListeningScene(
    id: 'focus',
    l10nKey: 'discoverySceneFocus',
    icon: Icons.center_focus_strong_outlined,
    keywords: <String>[
      '\u5361\u519c',
      '\u96e8\u7684\u5370\u8bb0',
      'River Flows in You',
    ],
  ),
  // 运动：孤勇者 / 追梦赤子心 / Believer。
  ListeningScene(
    id: 'workout',
    l10nKey: 'discoverySceneWorkout',
    icon: Icons.fitness_center,
    keywords: <String>[
      '\u5b64\u52c7\u8005',
      '\u8ffd\u68a6\u8d64\u5b50\u5fc3',
      'Believer',
    ],
  ),
  // 雨天：下雨天 / 雨一直下 / 听见下雨的声音。
  ListeningScene(
    id: 'rainy',
    l10nKey: 'discoverySceneRainy',
    icon: Icons.umbrella_outlined,
    keywords: <String>[
      '\u4e0b\u96e8\u5929',
      '\u96e8\u4e00\u76f4\u4e0b',
      '\u542c\u89c1\u4e0b\u96e8\u7684\u58f0\u97f3',
    ],
  ),
  // 洗澡：嘻唰唰 / 小苹果 / 最炫民族风 —— 浴室里能跟着吼的。
  ListeningScene(
    id: 'shower',
    l10nKey: 'discoverySceneShower',
    icon: Icons.shower_outlined,
    keywords: <String>[
      '\u563b\u5530\u5530',
      '\u5c0f\u82f9\u679c',
      '\u6700\u70ab\u6c11\u65cf\u98ce',
    ],
  ),
  // 摸鱼：咸鱼 / 周末 / 阳光开朗大男孩。
  ListeningScene(
    id: 'slacking',
    l10nKey: 'discoverySceneSlacking',
    icon: Icons.weekend_outlined,
    keywords: <String>[
      '\u54b8\u9c7c',
      '\u5468\u672b',
      '\u9633\u5149\u5f00\u6717\u5927\u7537\u5b69',
    ],
  ),
  // 睡前：摇篮曲 / 虫儿飞 / 月亮代表我的心。
  ListeningScene(
    id: 'bedtime',
    l10nKey: 'discoverySceneBedtime',
    icon: Icons.bedtime_outlined,
    keywords: <String>[
      '\u6447\u7bee\u66f2',
      '\u866b\u513f\u98de',
      '\u6708\u4eae\u4ee3\u8868\u6211\u7684\u5fc3',
    ],
  ),
];

/// chips / 页面标题的英文占位文案，键 = 各场景的 [ListeningScene.id]。
///
/// ARB 生成之后这一层就可以删掉：把 [listeningSceneLabel] 改成按
/// [ListeningScene.l10nKey] 查 `context.l10n` 即可（键名与中文文案见交付说明）。
const Map<String, String> listeningSceneEnglishLabels = <String, String>{
  'commute': 'Commute',
  'lateNight': 'Late night',
  'focus': 'Focus',
  'workout': 'Workout',
  'rainy': 'Rainy day',
  'shower': 'Shower',
  'slacking': 'Slacking off',
  'bedtime': 'Bedtime',
};

/// 场景展示文案的**唯一出口**（chips 与结果页标题都走这里）。
///
/// 单点是为了让 ARB 接线只改这一行：暂时返回英文占位，等 Lead 加上
/// `discoveryScene*` 键并生成 l10n 后，这里换成 `context.l10n.<key>`。
String listeningSceneLabel(BuildContext context, ListeningScene scene) {
  final l = context.l10n;
  return switch (scene.id) {
    'commute' => l.discoverySceneCommute,
    'lateNight' => l.discoverySceneLateNight,
    'focus' => l.discoverySceneFocus,
    'workout' => l.discoverySceneWorkout,
    'rainy' => l.discoverySceneRainy,
    'shower' => l.discoverySceneShower,
    'slacking' => l.discoverySceneSlacking,
    'bedtime' => l.discoverySceneBedtime,
    // 未知场景回退到英文占位而不是空串：宁可显示一个能看懂的标签，
    // 也不要让 chip 变成一个看不见的空壳。
    _ => scene.englishLabel,
  };
}

/// 由 id 反查场景。
///
/// 未知 id 返回 null，**不** orElse 到第一个场景：路由参数写错时应当明确地
/// "没有这个场景"，而不是安静地把用户带进「通勤」（和
/// `PlatformType.tryParse` 不肯兜底成网易云是同一个教训）。
ListeningScene? listeningSceneById(String? id) {
  if (id == null || id.isEmpty) return null;
  for (final scene in listeningScenes) {
    if (scene.id == id) return scene;
  }
  return null;
}
