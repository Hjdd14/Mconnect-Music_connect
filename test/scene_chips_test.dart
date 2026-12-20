import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/features/discovery/domain/listening_scene.dart';
import 'package:mconnect/features/discovery/presentation/pages/scene_songs_page.dart';
import 'package:mconnect/features/discovery/presentation/widgets/scene_chips.dart';
import 'package:mconnect/l10n/l10n.dart';
import 'package:mconnect/models/platform_type.dart';

/// chips 的渲染 / 回调，以及场景页的三种空态。
///
/// 场景页的用例也放在这个文件里：本轮作用域只批了 `listening_scene_test.dart`
/// 和 `scene_chips_test.dart` 两个测试文件，而这两组断言都是「不联网的展示层
/// 行为」。场景页**不做**网络测试（要搭三套平台假实现，收益远小于成本），
/// 只钉住「不白屏、不崩、空态可区分」这三件事。

/// 场景 chip 在 zh 下实际渲染的文案（ARB 的 `discoveryScene*` 键）。
///
/// 这里刻意用 `zhAppLocalizations` 而不是 widget 树里取 `context.l10n`：
/// 断言锚在"用户真正看到的字"上，比反过来断言"调用了哪个 getter"更抗重构。
String _zhSceneLabel(ListeningScene scene) => switch (scene.id) {
  'commute' => zhAppLocalizations.discoverySceneCommute,
  'lateNight' => zhAppLocalizations.discoverySceneLateNight,
  'focus' => zhAppLocalizations.discoverySceneFocus,
  'workout' => zhAppLocalizations.discoverySceneWorkout,
  'rainy' => zhAppLocalizations.discoverySceneRainy,
  'shower' => zhAppLocalizations.discoverySceneShower,
  'slacking' => zhAppLocalizations.discoverySceneSlacking,
  'bedtime' => zhAppLocalizations.discoverySceneBedtime,
  _ => scene.englishLabel,
};

void main() {
  group('SceneChips 渲染', () {
    testWidgets('每个场景一个 chip，标签与 key 对得上', (tester) async {
      await _pumpChips(tester, onSceneTap: (_) {});

      expect(find.byType(ActionChip), findsNWidgets(listeningScenes.length));
      for (final scene in listeningScenes) {
        final chip = find.byKey(ValueKey<String>('scene-chip-${scene.id}'));
        expect(chip, findsOneWidget, reason: scene.id);
        expect(
          find.descendant(of: chip, matching: find.text(_zhSceneLabel(scene))),
          findsOneWidget,
          reason: '\${scene.id} 的默认文案应当来自 listeningSceneLabel',
        );
      }
    });

    testWidgets('点击某个 chip 只回调它自己的场景', (tester) async {
      final taps = <ListeningScene>[];
      await _pumpChips(tester, onSceneTap: taps.add);

      await tester.tap(
        find.byKey(const ValueKey<String>('scene-chip-lateNight')),
      );
      await tester.pump();

      expect(taps.map((scene) => scene.id).toList(), <String>['lateNight']);
    });

    testWidgets('labelBuilder 可以覆盖文案（ARB 接线的落点）', (tester) async {
      await _pumpChips(
        tester,
        onSceneTap: (_) {},
        scenes: listeningScenes.take(2).toList(),
        labelBuilder: (context, scene) => 'L10N:/${scene.l10nKey}',
      );

      expect(find.text('L10N:/discoverySceneCommute'), findsOneWidget);
      expect(find.text('Commute'), findsNothing);
    });

    testWidgets('放进无界纵向约束里不炸（横滑行必须有固定高度）', (tester) async {
      // 发现页把它塞在 SingleChildScrollView 的 Column 里 —— 纵向约束是无界的。
      // 去掉 SceneChips.height 这种固定高度，这里会立刻变成
      // 'Vertical viewport was given unbounded height'。
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(children: <Widget>[SceneChips(onSceneTap: (_) {})]),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(SceneChips), findsOneWidget);
    });
  });

  group('SceneSongsPage 空态（注入假 loader，不联网）', () {
    testWidgets('一个平台都没登录：说清楚要先登录，不是白屏', (tester) async {
      await tester.pumpWidget(_pageApp(const SceneSongsResult()));
      await tester.pumpAndSettle();

      expect(
        find.text(zhAppLocalizations.discoverySceneSignedOutTitle),
        findsOneWidget,
      );
      expect(
        find.text(zhAppLocalizations.discoverySceneSignedOutMessage),
        findsOneWidget,
      );
      expect(
        find.text(zhAppLocalizations.discoverySceneEmptyTitle),
        findsNothing,
      );
      // 标题用的是场景文案，路由传对场景时用户看得见自己在哪。
      expect(find.text(_zhSceneLabel(listeningScenes.first)), findsOneWidget);
    });

    testWidgets('已登录但没搜到歌：给空态，不给失败态', (tester) async {
      await tester.pumpWidget(
        _pageApp(
          const SceneSongsResult(
            loggedInPlatforms: <PlatformType>[PlatformType.netease],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(zhAppLocalizations.discoverySceneEmptyTitle),
        findsOneWidget,
      );
      expect(
        find.text(zhAppLocalizations.discoverySceneLoadFailedTitle),
        findsNothing,
      );
      // 空态没有重试按钮（AsyncStateView 的契约：空心不提供 retry）。
      expect(find.byType(ElevatedButton), findsNothing);
    });

    testWidgets('已登录平台全部失败：失败态带重试，而不是伪装成没歌', (tester) async {
      await tester.pumpWidget(
        _pageApp(
          const SceneSongsResult(
            loggedInPlatforms: <PlatformType>[PlatformType.netease],
            errorsByPlatform: <PlatformType, String>{
              PlatformType.netease: 'boom',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(zhAppLocalizations.discoverySceneLoadFailedTitle),
        findsOneWidget,
      );
      expect(
        find.text(zhAppLocalizations.discoverySceneEmptyTitle),
        findsNothing,
      );
      expect(find.text('重试'), findsOneWidget);
    });

    testWidgets('loader 抛异常也落到失败态（不把红屏甩给用户）', (tester) async {
      await tester.pumpWidget(
        _pageApp(null, loader: (_) async => throw StateError('boom')),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(zhAppLocalizations.discoverySceneLoadFailedTitle),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

/// 把 chips 的视口放宽到能装下全部 8 个 chip。
///
/// 默认 800x600 的测试视口只会 build 出前几个（横滑 ListView 是懒加载的），
/// 断言「8 个都在」会假失败 —— 那不是渲染的问题，是视口的问题。
Future<void> _pumpChips(
  WidgetTester tester, {
  required ValueChanged<ListeningScene> onSceneTap,
  List<ListeningScene>? scenes,
  SceneChipLabelBuilder? labelBuilder,
}) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SceneChips(
          onSceneTap: onSceneTap,
          scenes: scenes ?? listeningScenes,
          labelBuilder: labelBuilder,
        ),
      ),
    ),
  );
}

Widget _pageApp(
  SceneSongsResult? result, {
  SceneSongsLoader? loader,
  ListeningScene? scene,
}) {
  return ProviderScope(
    child: MaterialApp(
      home: SceneSongsPage(
        scene: scene ?? listeningScenes.first,
        loader: loader ?? (_) async => result ?? const SceneSongsResult(),
      ),
    ),
  );
}
