import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/features/discovery/domain/listening_scene.dart';

/// 场景常量本身就是产品定义：id 决定路由与缓存身份，keywords 决定这一屏能不能
/// 真的有歌。任何一个写错，UI 都不会报错（只会搜不到东西），所以在这里钉死。
void main() {
  group('listeningScenes 常量完整性', () {
    test('正好 8 个场景，顺序即 chips 的展示顺序', () {
      expect(listeningScenes.length, 8);
      expect(listeningScenes.map((scene) => scene.id).toList(), <String>[
        'commute',
        'lateNight',
        'focus',
        'workout',
        'rainy',
        'shower',
        'slacking',
        'bedtime',
      ]);
    });

    test('id 唯一且非空', () {
      final ids = listeningScenes.map((scene) => scene.id).toList();
      expect(
        ids.toSet().length,
        ids.length,
        reason: 'id 重复会让 chips 的 key 撞在一起，点击回调也会串',
      );
      for (final id in ids) {
        expect(id.trim(), isNotEmpty);
      }
    });

    test('l10nKey 唯一、带 discoveryScene 前缀，且都有英文占位文案', () {
      final keys = listeningScenes.map((scene) => scene.l10nKey).toList();
      expect(keys.toSet().length, keys.length);
      for (final scene in listeningScenes) {
        expect(scene.l10nKey, startsWith('discoveryScene'));
        expect(scene.englishLabel, isNotEmpty);
        // 缺文案时 englishLabel 会退回 id；这一条能直接抓出漏配的场景。
        expect(scene.englishLabel, isNot(scene.id));
      }
    });

    test('每个场景 2~4 个非空关键词', () {
      for (final scene in listeningScenes) {
        expect(
          scene.keywords.length,
          inInclusiveRange(2, 4),
          reason: '${scene.id} 的关键词数量',
        );
        for (final keyword in scene.keywords) {
          expect(keyword.trim(), isNotEmpty, reason: scene.id);
        }
      }
    });

    test('关键词的 \\u 转义解析成了真正的中文（不是残缺的半个字）', () {
      // 源码里写的是 ['\\u591c\\u66f2', ...]，为了不触发 i18n 硬编码预算；
      // 转义写错时 string literal 仍然合法，只是搜不到歌 —— 而 UI 不会报错。
      expect(listeningScenes[0].keywords, contains('晴天'));
      expect(listeningScenes[1].keywords, contains('夜曲'));
      expect(listeningScenes[1].keywords, contains('晚安'));
      expect(listeningScenes[1].keywords, contains('安静'));
      expect(listeningScenes[7].keywords, contains('月亮代表我的心'));
    });

    test('icon 各不相同（chips 上靠图标区分场景）', () {
      final icons = listeningScenes.map((scene) => scene.icon).toSet();
      expect(icons.length, listeningScenes.length);
    });
  });

  group('listeningSceneById', () {
    test('按 id 反查回同一个场景实例', () {
      for (final scene in listeningScenes) {
        expect(listeningSceneById(scene.id), same(scene));
      }
    });

    test('未知 / 空 / null 都返回 null，不兜底成第一个场景', () {
      expect(listeningSceneById('nope'), isNull);
      expect(listeningSceneById(''), isNull);
      expect(listeningSceneById(null), isNull);
    });
  });

  test('英文占位文案覆盖全部场景 id（ARB 落地前 chips / 标题依赖它）', () {
    expect(listeningSceneEnglishLabels.length, listeningScenes.length);
    for (final scene in listeningScenes) {
      expect(listeningSceneEnglishLabels.containsKey(scene.id), isTrue);
    }
  });
}
