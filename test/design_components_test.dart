import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/components/app_badge.dart';
import 'package:mconnect/core/design/components/app_button.dart';
import 'package:mconnect/core/design/components/app_chip.dart';
import 'package:mconnect/core/design/components/app_dialog.dart';
import 'package:mconnect/core/design/components/app_menu.dart';
import 'package:mconnect/core/design/components/app_notice.dart';
import 'package:mconnect/core/design/components/app_search_field.dart';
import 'package:mconnect/core/design/components/app_sheet.dart';
import 'package:mconnect/core/design/components/app_skeleton.dart';
import 'package:mconnect/core/design/components/app_surface.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/design_tokens.dart';
import 'package:mconnect/core/design/glass_surface.dart';
import 'package:mconnect/core/theme/app_theme.dart';
import 'package:mconnect/l10n/app_localizations.dart';

/// Widget tests for the design component suite (2026-12-11 redesign).
///
/// The suite is not attached to any page yet, so these tests are the only thing
/// proving three claims the redesign depends on:
///
/// 1. the two styles produce **different materials** (flat = opaque + hairline,
///    glass = translucent + rim), not just different numbers;
/// 2. the glass **backdrop budget** is enforced by the component, so a page cannot
///    spend four blurs by stacking surfaces;
/// 3. the interaction contracts survive the restyle — a 44 dp button with a 48 dp
///    target, a menu/dialog that opens and closes, and a notice whose retry is
///    still an `ElevatedButton` (repository rule 1).
///
/// Everything is pumped through a real [ThemeData] built by [withDesignTokens],
/// because the components read tokens from the theme and must never need a
/// provider to be testable.
void main() {
  final lightScheme = AppTheme.light().colorScheme;
  final flatTokens = DesignTokens.flat(lightScheme);
  final glassTokens = DesignTokens.glass(lightScheme);

  setUp(GlassSurface.resetBudgetForTest);
  tearDown(GlassSurface.resetBudgetForTest);

  Widget host(DesignStyle style, Widget child) {
    return MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: withDesignTokens(AppTheme.light(), style),
      // `MaterialApp` wraps the theme in an `AnimatedTheme`; without this the
      // first frame after a style change still carries the *old* tokens, which
      // would make "flat vs glass" assert on a half-migrated tree.
      themeAnimationDuration: Duration.zero,
      home: Scaffold(body: Center(child: child)),
    );
  }

  group('AppSurface', () {
    testWidgets(
      'flat draws an opaque hairline plate, glass a translucent rimmed '
      'layer',
      (tester) async {
        await tester.pumpWidget(
          host(DesignStyle.flat, const AppSurface(child: Text('flat'))),
        );
        expect(find.byKey(AppSurface.flatDecorationKey), findsOneWidget);
        expect(find.byType(GlassSurface), findsNothing);

        final flatPlate = tester.widget<Container>(
          find.byKey(AppSurface.flatDecorationKey),
        );
        final flatDecoration = flatPlate.decoration! as BoxDecoration;
        expect(
          flatDecoration.color!.a,
          1.0,
          reason:
              'flat surfaces must stay opaque, otherwise the wallpaper shows '
              'through a plate that is pretending to be a card',
        );
        expect(flatDecoration.border, isNotNull);
        final flatRadius =
            (flatDecoration.borderRadius! as BorderRadius).topLeft.x;
        expect(flatRadius, flatTokens.cardRadius);

        await tester.pumpWidget(
          host(DesignStyle.glass, const AppSurface(child: Text('glass'))),
        );
        expect(
          find.byKey(AppSurface.flatDecorationKey),
          findsNothing,
          reason:
              'glass must go through GlassSurface; a hand-decorated plane '
              'would bypass the backdrop budget',
        );
        expect(find.byType(GlassSurface), findsOneWidget);

        final glassSurface = tester.widget<GlassSurface>(
          find.byType(GlassSurface),
        );
        final glassRadius =
            (glassSurface.borderRadius as BorderRadius).topLeft.x;
        expect(glassRadius, glassTokens.cardRadius);
        expect(
          glassRadius,
          greaterThan(flatRadius),
          reason: 'the glass style is the larger shape language',
        );
        expect(
          glassSurface.tint!.a,
          lessThan(1.0),
          reason: 'the glass tint must be translucent',
        );
      },
    );

    testWidgets('the three roles resolve different radii and fills', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DesignStyle.flat,
          Column(
            children: [
              AppSurface(
                key: const Key('role-card'),
                child: const Text('card'),
              ),
              AppSurface(
                key: const Key('role-panel'),
                role: AppSurfaceRole.panel,
                child: const Text('panel'),
              ),
              AppSurface(
                key: const Key('role-sheet'),
                role: AppSurfaceRole.sheet,
                child: const Text('sheet'),
              ),
            ],
          ),
        ),
      );

      BoxDecoration decorationOf(String key) {
        final box = tester.widget<Container>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byKey(AppSurface.flatDecorationKey),
          ),
        );
        return box.decoration! as BoxDecoration;
      }

      final card = decorationOf('role-card');
      final panel = decorationOf('role-panel');
      final sheet = decorationOf('role-sheet');

      expect(
        (card.borderRadius! as BorderRadius).topLeft.x,
        flatTokens.cardRadius,
      );
      expect(
        (panel.borderRadius! as BorderRadius).topLeft.x,
        flatTokens.sheetRadius,
      );
      expect(
        (sheet.borderRadius! as BorderRadius).topLeft.x,
        flatTokens.sheetRadius,
      );
      expect(card.color, flatTokens.raised);
      expect(panel.color, flatTokens.surface);
      expect(sheet.color, flatTokens.overlay);
    });
  });

  group('glass budget', () {
    testWidgets('three glass surfaces mount only two backdrops', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DesignStyle.glass,
          Column(
            children: [
              for (var i = 0; i < 3; i++)
                GlassSurface(
                  // blurOverride keeps the assertion about the *budget* — not
                  // about whether the test host advertises shader support.
                  blurOverride: true,
                  child: SizedBox(
                    width: 120,
                    height: 40,
                    child: Text('surface $i'),
                  ),
                ),
            ],
          ),
        ),
      );

      expect(find.byType(BackdropFilter), findsNWidgets(2));
      expect(GlassSurface.mountedBlurredSurfaces, 2);
    });

    testWidgets('a card can opt out of the backdrop budget', (tester) async {
      await tester.pumpWidget(
        host(
          DesignStyle.glass,
          const AppSurface(blur: false, child: Text('plain card')),
        ),
      );

      expect(find.byType(BackdropFilter), findsNothing);
      expect(GlassSurface.mountedBlurredSurfaces, 0);
      // The material still differs from flat: the surface is a translucent
      // GlassSurface, only the blur is skipped.
      expect(find.byType(GlassSurface), findsOneWidget);
      final surface = tester.widget<GlassSurface>(find.byType(GlassSurface));
      expect(surface.blurOverride, isFalse);
    });

    testWidgets('disposing a surface releases its budget slot', (tester) async {
      Widget stack(int count) => host(
        DesignStyle.glass,
        Column(
          children: [
            for (var i = 0; i < count; i++)
              GlassSurface(
                blurOverride: true,
                child: SizedBox(width: 120, height: 40, child: Text('$i')),
              ),
          ],
        ),
      );

      await tester.pumpWidget(stack(2));
      expect(GlassSurface.mountedBlurredSurfaces, 2);

      await tester.pumpWidget(stack(1));
      expect(
        GlassSurface.mountedBlurredSurfaces,
        1,
        reason: 'a popped sheet must not keep a budget slot forever',
      );
    });
  });

  group('AppButton', () {
    testWidgets('is 44 dp tall inside a 48 dp hit target', (tester) async {
      await tester.pumpWidget(
        host(DesignStyle.flat, AppButton(label: '播放全部', onPressed: () {})),
      );

      expect(AppButton.visualHeight, 44);
      expect(AppButton.minTouchTarget, 48);
      expect(tester.getSize(find.byType(AppButton)).height, 48);

      final inkWell = tester.widget<InkWell>(find.byType(InkWell));
      expect(inkWell.onTap, isNotNull);
    });

    testWidgets('a disabled button keeps its size and drops the tap handler', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(DesignStyle.flat, AppButton(label: '禁用', onPressed: null)),
      );

      expect(tester.getSize(find.byType(AppButton)).height, 48);
      expect(tester.widget<InkWell>(find.byType(InkWell)).onTap, isNull);
    });
  });

  group('AppChip / AppBadge', () {
    testWidgets('chip is a pill with a 48 dp target', (tester) async {
      await tester.pumpWidget(
        host(
          DesignStyle.flat,
          AppChip(label: '全部', selected: true, onTap: () {}),
        ),
      );

      expect(tester.getSize(find.byType(AppChip)).height, 48);

      final pill = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(AppChip),
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = pill.decoration! as BoxDecoration;
      expect(
        (decoration.borderRadius! as BorderRadius).topLeft.x,
        flatTokens.pillRadius,
      );
      expect(decoration.border, isNotNull);
    });

    testWidgets('glass chip takes the rim colour', (tester) async {
      await tester.pumpWidget(
        host(DesignStyle.glass, const AppChip(label: '全部')),
      );

      final pill = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(AppChip),
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = pill.decoration! as BoxDecoration;
      expect((decoration.border! as Border).top.color, glassTokens.glassRim);
    });

    testWidgets('badge is a non-interactive capsule', (tester) async {
      await tester.pumpWidget(
        host(
          DesignStyle.flat,
          const AppBadge(label: '无损', tone: AppBadgeTone.accent),
        ),
      );

      expect(tester.getSize(find.byType(AppBadge)).height, AppBadge.height);
      expect(find.byType(InkWell), findsNothing);
    });
  });

  group('menu', () {
    testWidgets(
      'opens with the shared item metrics and returns the chosen value',
      (tester) async {
        String? chosen;
        await tester.pumpWidget(
          host(
            DesignStyle.flat,
            Builder(
              builder: (context) => AppButton(
                label: '更多',
                onPressed: () async {
                  chosen = await showAppMenu<String>(
                    context,
                    items: const [
                      AppMenuItem(value: 'play', label: '下一首播放'),
                      AppMenuItem(
                        value: 'delete',
                        label: '删除',
                        destructive: true,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );

        await tester.tap(find.text('更多'));
        await tester.pumpAndSettle();

        expect(find.text('下一首播放'), findsOneWidget);
        final item = tester.widget<PopupMenuItem<String>>(
          find.ancestor(
            of: find.text('下一首播放'),
            matching: find.byType(PopupMenuItem<String>),
          ),
        );
        expect(item.height, AppMenu.itemHeight);

        await tester.tap(find.text('下一首播放'));
        await tester.pumpAndSettle();

        expect(find.text('下一首播放'), findsNothing);
        expect(chosen, 'play');
      },
    );
  });

  group('dialog', () {
    testWidgets('opens, reports the default action and closes', (tester) async {
      String? result;
      await tester.pumpWidget(
        host(
          DesignStyle.flat,
          Builder(
            builder: (context) => AppButton(
              label: '清空',
              onPressed: () async {
                result = await showAppDialog<String>(
                  context: context,
                  title: '清空播放队列',
                  message: '将停止播放并移除队列里的全部歌曲。',
                  actions: const [
                    AppDialogAction(label: '取消', value: 'cancel'),
                    AppDialogAction(label: '清空', value: 'ok', isDefault: true),
                  ],
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('清空'));
      await tester.pumpAndSettle();

      expect(find.text('清空播放队列'), findsOneWidget);
      expect(find.text('将停止播放并移除队列里的全部歌曲。'), findsOneWidget);

      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('清空')),
      );
      await tester.pumpAndSettle();

      expect(find.text('清空播放队列'), findsNothing);
      expect(result, 'ok');
    });
  });

  group('sheet', () {
    testWidgets('opens on the root navigator and dismisses on barrier tap', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DesignStyle.glass,
          Builder(
            builder: (context) => AppButton(
              label: '打开',
              onPressed: () {
                showAppSheet<void>(
                  context: context,
                  builder: (_) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('sheet body'),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('sheet body'), findsOneWidget);
      expect(find.byType(GlassSurface), findsWidgets);

      await tester.tapAt(const Offset(12, 12));
      await tester.pumpAndSettle();
      expect(find.text('sheet body'), findsNothing);
    });
  });

  group('search field', () {
    testWidgets('is 48 dp tall and clears through the controller + onChanged', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final changes = <String>[];

      await tester.pumpWidget(
        host(
          DesignStyle.flat,
          SizedBox(
            width: 320,
            child: AppSearchField(
              controller: controller,
              hintText: '搜索歌曲',
              onChanged: changes.add,
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(AppSearchField)).height, 48);
      expect(find.byIcon(Icons.close), findsNothing);

      await tester.enterText(find.byType(TextField), '晴天');
      await tester.pump();
      expect(find.byIcon(Icons.close), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();

      expect(controller.text, isEmpty);
      expect(changes.last, isEmpty);
    });
  });

  group('skeleton / notice', () {
    testWidgets('the skeleton list is one shimmer over token plates', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DesignStyle.glass,
          const SizedBox(height: 300, child: AppSkeletonList(rows: 3)),
        ),
      );

      expect(find.byKey(const Key('app-skeleton-list')), findsOneWidget);
      expect(find.byType(AppSkeleton), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('notice keeps the retry as an ElevatedButton', (tester) async {
      await tester.pumpWidget(
        host(
          DesignStyle.flat,
          AppNotice.error(message: '网易云榜单加载失败', onRetry: () {}),
        ),
      );

      expect(
        find.widgetWithText(ElevatedButton, '重试'),
        findsOneWidget,
        reason: 'repository rule 1: a retry is never a text button',
      );
    });
  });
}
