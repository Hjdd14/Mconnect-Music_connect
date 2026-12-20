import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mconnect/core/desktop/desktop_theme.dart';
import 'package:mconnect/core/desktop/desktop_tokens.dart';
import 'package:mconnect/core/theme/app_theme.dart';

/// 「字体统一」的机器护栏（用户 2026-12-03 反馈：有的粗有的细）。
///
/// 这一组断言锁的不是“好看”，而是三条**结构性**约束——任何一条被破坏，
/// 界面上就会出现两种字体或两档以上的粗细：
///
/// 1. 每个排版 token 自己带 `fontFamily`/`fontFamilyFallback`。
///    只靠 `ThemeData(fontFamily:)` 是不够的：`desktop_theme.dart` 用
///    `textTheme.copyWith(...)` 覆盖了 6 个槽位，被覆盖的槽位会把根主题
///    注入的 family **丢掉**（copyWith 是替换不是 merge），于是这些槽位
///    回落到引擎默认字体，和其余槽位形成两种字体。
/// 2. 三个主题出口（桌面 / 手机亮 / 手机暗）用的是同一套 family。
/// 3. 字重只允许 w400 与 w700 —— 中文字体 `Microsoft YaHei UI` 只有
///    Regular/Bold 两个真面；引入 w500/w600 会让同一行里的中英文落到
///    不同面（拉丁有 Semibold、中文只能 Bold 或合成加粗），这正是
///    “有的粗有的细”的来源。
void main() {
  /// 允许的字重：只有真面存在的两档（用数值比较，FontWeight 没有值相等语义）。
  const allowedWeights = <int>[400, 700];

  /// 主 family：Windows 10/11 自带，且 Regular + Bold 都是真面（无合成加粗）。
  const expectedFamily = 'Microsoft YaHei UI';

  final tokens = <String, TextStyle>{
    'DesktopText.display': DesktopText.display,
    'DesktopText.headline': DesktopText.headline,
    'DesktopText.title': DesktopText.title,
    'DesktopText.body': DesktopText.body,
    'DesktopText.bodyStrong': DesktopText.bodyStrong,
    'DesktopText.caption': DesktopText.caption,
  };

  group('DesktopText 常量族', () {
    test('六个排版 token 都显式声明同一个 fontFamily', () {
      for (final entry in tokens.entries) {
        expect(
          entry.value.fontFamily,
          DesktopText.family,
          reason: '${entry.key} 没有显式声明 fontFamily，会回落到引擎默认字体',
        );
        expect(DesktopText.family, expectedFamily);
      }
    });

    test('六个排版 token 的 fontFamilyFallback 都非空', () {
      for (final entry in tokens.entries) {
        expect(
          entry.value.fontFamilyFallback,
          isNotNull,
          reason: '${entry.key} 缺少 fontFamilyFallback：换台没装主字体的机器会直接显示方框/宋体',
        );
        expect(entry.value.fontFamilyFallback, isNotEmpty);
      }
    });

    test('字重只允许 w400 / w700（禁止合成加粗面）', () {
      for (final entry in tokens.entries) {
        expect(
          allowedWeights.contains(entry.value.fontWeight?.value),
          isTrue,
          reason:
              '${entry.key} 的字重是 ${entry.value.fontWeight}；'
              'Microsoft YaHei UI 只有 Regular/Bold 两个真面，'
              '其它字重会让中英文落到不同的面，重新引入“有的粗有的细”',
        );
      }
    });

    test('字号与行高保持原值（本次只统一字体，不改排版尺寸）', () {
      expect(DesktopText.display.fontSize, 30);
      expect(DesktopText.headline.fontSize, 22);
      expect(DesktopText.title.fontSize, 16);
      expect(DesktopText.body.fontSize, 14);
      expect(DesktopText.bodyStrong.fontSize, 14);
      expect(DesktopText.caption.fontSize, 12);
    });
  });

  group('桌面主题', () {
    final theme = desktopTheme(
      brightness: Brightness.dark,
      seedColor: const Color(0xFFE91E63),
    );

    test('被 copyWith 覆盖的 textTheme 槽位不能丢字体', () {
      final slots = <String, TextStyle?>{
        'displayLarge': theme.textTheme.displayLarge,
        'headlineMedium': theme.textTheme.headlineMedium,
        'titleMedium': theme.textTheme.titleMedium,
        'bodyMedium': theme.textTheme.bodyMedium,
        'bodySmall': theme.textTheme.bodySmall,
        'labelLarge': theme.textTheme.labelLarge,
      };
      for (final entry in slots.entries) {
        expect(
          entry.value?.fontFamily,
          DesktopText.family,
          reason:
              'textTheme.${entry.key} 的 family 与 DesktopText 不一致（主题把常量覆盖回去了）',
        );
        expect(entry.value?.fontFamilyFallback, isNotEmpty);
      }
    });

    test('全部 15 个 textTheme 槽位都在同一字体栈、且字重只有两档', () {
      // 未被 `copyWith` 替换的槽位只由 `ThemeData(fontFamily:)` 注入 family，
      // 而 Material 会给 titleSmall/labelMedium 这类槽位塞 w500 —— 在只有
      // Regular/Bold 的中文字体上那会被画成 Regular，"标题比正文还细"。
      final slots = <String, TextStyle?>{
        'displayLarge': theme.textTheme.displayLarge,
        'displayMedium': theme.textTheme.displayMedium,
        'displaySmall': theme.textTheme.displaySmall,
        'headlineLarge': theme.textTheme.headlineLarge,
        'headlineMedium': theme.textTheme.headlineMedium,
        'headlineSmall': theme.textTheme.headlineSmall,
        'titleLarge': theme.textTheme.titleLarge,
        'titleMedium': theme.textTheme.titleMedium,
        'titleSmall': theme.textTheme.titleSmall,
        'bodyLarge': theme.textTheme.bodyLarge,
        'bodyMedium': theme.textTheme.bodyMedium,
        'bodySmall': theme.textTheme.bodySmall,
        'labelLarge': theme.textTheme.labelLarge,
        'labelMedium': theme.textTheme.labelMedium,
        'labelSmall': theme.textTheme.labelSmall,
      };
      expect(slots, hasLength(15));
      for (final entry in slots.entries) {
        expect(
          entry.value?.fontFamily,
          DesktopText.family,
          reason: 'textTheme.${entry.key} 不在统一字体栈上',
        );
        expect(
          entry.value?.fontFamilyFallback,
          isNotEmpty,
          reason: 'textTheme.${entry.key} 缺 fontFamilyFallback',
        );
        expect(
          allowedWeights.contains(entry.value?.fontWeight?.value),
          isTrue,
          reason:
              'textTheme.${entry.key} 的字重是 ${entry.value?.fontWeight}，'
              '只有 w400/w700 在 Microsoft YaHei UI 上有真面',
        );
      }
    });

    test('AppBar 标题显式带 family（它不继承 DefaultTextStyle）', () {
      final titleStyle = theme.appBarTheme.titleTextStyle;
      expect(titleStyle, isNotNull);
      expect(titleStyle!.fontFamily, DesktopText.family);
      expect(titleStyle.fontFamilyFallback, isNotEmpty);
      expect(allowedWeights.contains(titleStyle.fontWeight?.value), isTrue);
    });
  });

  group('真实渲染链路', () {
    testWidgets('Material 下的 DefaultTextStyle 带上统一字体', (tester) async {
      // 主题里写对 family 还不够：Text 默认从 DefaultTextStyle 合并，
      // 而 Material/Scaffold 是用 textTheme.bodyMedium 去铺这层的。
      // 这条断言把它们串起来——bodyMedium 丢了 family，整棵子树就回默认字体。
      late TextStyle ambient;
      await tester.pumpWidget(
        MaterialApp(
          theme: desktopTheme(
            brightness: Brightness.dark,
            seedColor: const Color(0xFFE91E63),
          ),
          // 必须让 Builder 落在 Material 的子树里：Material 才是把
          // textTheme.bodyMedium 铺成 DefaultTextStyle 的那一层。
          // （测试框架在 app 根节点铺的是它自己的 monospace，不是主题样式。）
          home: Material(
            child: Builder(
              builder: (context) {
                ambient = DefaultTextStyle.of(context).style;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(ambient.fontFamily, DesktopText.family);
      expect(ambient.fontFamilyFallback, isNotEmpty);
    });
  });

  group('手机主题与桌面同源', () {
    for (final entry in <String, ThemeData>{
      'AppTheme.light': AppTheme.light(),
      'AppTheme.dark': AppTheme.dark(),
    }.entries) {
      test('${entry.key} 使用同一 family/fallback', () {
        final theme = entry.value;
        expect(theme.textTheme.bodyMedium?.fontFamily, DesktopText.family);
        expect(theme.textTheme.bodyMedium?.fontFamilyFallback, isNotEmpty);
        final titleStyle = theme.appBarTheme.titleTextStyle;
        expect(titleStyle?.fontFamily, DesktopText.family);
        expect(allowedWeights.contains(titleStyle?.fontWeight?.value), isTrue);
      });
    }
  });
}
