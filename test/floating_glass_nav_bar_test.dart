import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mconnect/app.dart';
import 'package:mconnect/core/design/glass_surface.dart';
import 'package:mconnect/core/platform/platform_utils.dart';
import 'package:mconnect/core/theme/app_background_provider.dart';
import 'package:mconnect/core/theme/ui_style_provider.dart';
import 'package:mconnect/core/widgets/floating_glass_nav_bar.dart';

/// The exact icon/label pairing the Material branch uses. Pinned here as data
/// so a drift in the Miuix bar is caught by this test rather than by an
/// unrelated screen test that happens to `find.byIcon`.
const _destinations = <({IconData icon, String label})>[
  (icon: Icons.search, label: '搜索'),
  (icon: Icons.explore, label: '发现'),
  (icon: Icons.library_music, label: '音乐库'),
  (icon: Icons.download, label: '下载'),
];

void main() {
  // The glass budget is a process-global counter; a surface left reserved by a
  // failed pump would silently degrade every later test in the file.
  setUp(GlassSurface.resetBudgetForTest);

  // `PlatformUtils` is process-global: leaving an override behind would leak
  // the platform into every later test in the same file (and, with -j 1, into
  // later files).
  tearDown(() => PlatformUtils.setDebugOverride(null));

  Widget host(Widget child, {TextScaler textScaler = TextScaler.noScaling}) {
    // The real shell hands the bar *loose* bottom-anchored constraints:
    // `home_screen.dart` drops it into `Positioned(left: 0, right: 0, bottom:
    // 0)` inside a `Stack`, so only the width is tight and the bar supplies its
    // own height. A tight-height parent (e.g. a bare `Align`) would clamp the
    // bar's height away — `BoxConstraints.enforce` can only shrink, never
    // loosen — and the test would measure something the app never builds.
    return MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: textScaler),
          child: Stack(
            children: [Positioned(left: 0, right: 0, bottom: 0, child: child)],
          ),
        ),
      ),
    );
  }

  group('structure', () {
    testWidgets('renders the four destinations with the Material pairing', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      for (final destination in _destinations) {
        expect(
          find.byIcon(destination.icon),
          findsOneWidget,
          reason: 'missing icon ${destination.icon}',
        );
        expect(
          find.text(destination.label),
          findsOneWidget,
          reason: 'missing label ${destination.label}',
        );
      }
    });

    testWidgets('every destination announces itself as a selectable button', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 2,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      for (final destination in _destinations) {
        final node = tester.getSemantics(
          find.bySemanticsLabel(destination.label),
        );
        expect(
          node.flagsCollection.isButton,
          isTrue,
          reason: '${destination.label} is not exposed as a button',
        );
      }

      // Must be disposed inside the body: `addTearDown` runs *after*
      // `_endOfTestVerifications`, which asserts that no handle is still live.
      handle.dispose();
    });

    testWidgets('the selected destination is the one marked selected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 3,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      final selected = tester.getSemantics(find.bySemanticsLabel('下载'));
      expect(selected.flagsCollection.isSelected, Tristate.isTrue);

      final unselected = tester.getSemantics(find.bySemanticsLabel('搜索'));
      expect(unselected.flagsCollection.isSelected, Tristate.isFalse);

      handle.dispose();
    });

    testWidgets('swapping selectedIndex only re-colours the glyphs', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );
      final firstColor = tester.widget<Icon>(find.byIcon(Icons.search)).color;

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 1,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      expect(
        tester.widget<Icon>(find.byIcon(Icons.search)).color,
        isNot(firstColor),
      );
      expect(tester.widget<Icon>(find.byIcon(Icons.explore)).color, firstColor);
    });

    testWidgets('every destination cell is at least a 48dp touch target', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      // The glyphs are 28dp; the target has to come from the cell, so measure
      // the padded cell rather than the icon.
      final barSize = tester.getSize(find.byKey(FloatingGlassNavBar.opaqueKey));
      expect(
        barSize.height,
        greaterThanOrEqualTo(48),
        reason: 'capsule is shorter than the 48dp minimum touch target',
      );

      final tapTargets = find.descendant(
        of: find.byKey(FloatingGlassNavBar.opaqueKey),
        matching: find.byType(GestureDetector),
      );
      expect(tapTargets, findsNWidgets(_destinations.length));
      for (var i = 0; i < _destinations.length; i++) {
        final size = tester.getSize(tapTargets.at(i));
        expect(
          size.height,
          greaterThanOrEqualTo(48),
          reason: 'cell $i is only ${size.height}dp tall',
        );
        expect(
          size.width,
          greaterThanOrEqualTo(48),
          reason: 'cell $i is only ${size.width}dp wide',
        );
      }
    });

    testWidgets('a scaled-up label is neither truncated nor clipped', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
          textScaler: const TextScaler.linear(2),
        ),
      );

      // The capsule's height is what buys the room; a fixed height would have
      // left the label to be ellipsised or clipped.
      final barSize = tester.getSize(find.byKey(FloatingGlassNavBar.opaqueKey));
      expect(barSize.height, FloatingGlassNavBar.minBarHeight * 2);

      for (final destination in _destinations) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(destination.label),
        );
        // The widget never asks for truncation in the first place...
        expect(paragraph.maxLines, isNull);
        expect(paragraph.overflow, TextOverflow.clip);

        // ...and the label really was painted in full: what the paragraph laid
        // out is what the same text needs on an unconstrained line, so nothing
        // was ellipsised into a narrower box.
        final painter = TextPainter(
          text: paragraph.text,
          textDirection: TextDirection.ltr,
          textScaler: const TextScaler.linear(2),
        )..layout();
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(painter.width - 0.5),
          reason: '${destination.label} was ellipsised',
        );
        expect(
          paragraph.size.height,
          greaterThanOrEqualTo(painter.height - 0.5),
          reason: '${destination.label} was vertically clipped',
        );
      }
    });
  });

  group('destination callbacks', () {
    for (var i = 0; i < _destinations.length; i++) {
      testWidgets('tapping ${_destinations[i].label} reports index $i', (
        tester,
      ) async {
        final tapped = <int>[];

        await tester.pumpWidget(
          host(
            FloatingGlassNavBar(
              selectedIndex: 0,
              onDestinationSelected: tapped.add,
              glassOverride: false,
            ),
          ),
        );

        await tester.tap(find.byIcon(_destinations[i].icon));
        await tester.pumpAndSettle();

        expect(tapped, [i]);
      });
    }
  });

  group('degraded (opaque) path', () {
    testWidgets('Windows never builds a shader or backdrop surface', (
      tester,
    ) async {
      PlatformUtils.setDebugOverride(AppPlatform.windows);

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(selectedIndex: 0, onDestinationSelected: (_) {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingGlassNavBar.opaqueKey), findsOneWidget);
      expect(find.byKey(FloatingGlassNavBar.glassKey), findsNothing);
      expect(find.byType(GlassTabBar), findsNothing);
      // These three are the whole cost of the glass path: a backdrop read, a
      // filtered layer, or the package's shader-backed surface.
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(AdaptiveGlass), findsNothing);
      expect(find.byType(AdaptiveLiquidGlassLayer), findsNothing);
      expect(find.byType(LightweightLiquidGlass), findsNothing);
    });

    testWidgets('the opaque surface still draws a surface, stroke and shadow', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(FloatingGlassNavBar.opaqueKey),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = box.decoration as BoxDecoration;

      expect(decoration.color, isNotNull);
      expect(decoration.border, isNotNull);
      expect((decoration.border! as Border).top.width, 1);
      expect(decoration.boxShadow, isNotEmpty);
      // Radius is a constant shape specifier, never interpolated.
      expect(
        (decoration.borderRadius! as BorderRadius).topLeft.x,
        FloatingGlassNavBar.barRadius,
      );
    });

    testWidgets('the surface colour is opaque', (tester) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(FloatingGlassNavBar.opaqueKey),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final color = (box.decoration as BoxDecoration).color!;
      expect(color.a, 1.0);
    });

    testWidgets('the unselected colour is onSurface at 72%, not the variant', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      final scheme = Theme.of(tester.element(find.byIcon(Icons.search)))
          .colorScheme;
      // onSurfaceVariant is roughly 60% of onSurface and disappears on the light
      // patches of a wallpaper; 72% keeps the unselected tab subordinate to the
      // selected one without losing it.
      final expectedUnselected = scheme.onSurface.withValues(alpha: 0.72);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.explore)).color,
        expectedUnselected,
      );
      expect(
        tester.widget<Icon>(find.byIcon(Icons.explore)).color,
        isNot(scheme.onSurfaceVariant),
      );
      // The label carries the same colour as its glyph, not a different one.
      expect(
        tester.widget<Text>(find.text('发现')).style?.color,
        expectedUnselected,
      );
      // ...and the selected tab keeps its own fill-foreground pairing.
      expect(
        tester.widget<Icon>(find.byIcon(Icons.search)).color,
        scheme.onSecondaryContainer,
      );
    });

    test('only Windows is excluded from the glass path', () {
      expect(FloatingGlassNavBar.useGlassFor(AppPlatform.windows), isFalse);
      for (final platform in const [
        AppPlatform.android,
        AppPlatform.ios,
        AppPlatform.macos,
        AppPlatform.linux,
      ]) {
        expect(
          FloatingGlassNavBar.useGlassFor(platform),
          isTrue,
          reason: '$platform should use the glass surface',
        );
      }
    });
  });

  group('glass path', () {
    testWidgets('a non-Windows platform builds GlassTabBar.bottom', (
      tester,
    ) async {
      PlatformUtils.setDebugOverride(AppPlatform.android);

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(selectedIndex: 0, onDestinationSelected: (_) {}),
        ),
      );
      await tester.pump();

      expect(find.byKey(FloatingGlassNavBar.glassKey), findsOneWidget);
      expect(find.byKey(FloatingGlassNavBar.opaqueKey), findsNothing);

      // The 1.0.0 replacement for the deleted `GlassBottomBar`. Asserting the
      // concrete type is what pins "no pre-1.0 API" here.
      expect(find.byType(GlassTabBar), findsOneWidget);
    });

    testWidgets('the glass bar renders the same four destinations', (
      tester,
    ) async {
      PlatformUtils.setDebugOverride(AppPlatform.android);

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(selectedIndex: 0, onDestinationSelected: (_) {}),
        ),
      );
      await tester.pump();

      // `GlassTabBar.bottom` paints its tabs through two layers — the base row
      // and a magnified "magic lens" overlay that the jelly clip reveals — so
      // an unselected tab's glyph appears twice while the selected tab's
      // appears once. The finder counts therefore depend on `selectedIndex`;
      // pinning a number here would be asserting package internals. What must
      // not drift is *which* icons and labels are present.
      for (final destination in _destinations) {
        expect(
          find.byIcon(destination.icon),
          findsAtLeastNWidgets(1),
          reason: 'missing icon ${destination.icon}',
        );
        expect(
          find.text(destination.label),
          findsAtLeastNWidgets(1),
          reason: 'missing label ${destination.label}',
        );
      }

      final tabs = tester.widget<GlassTabBar>(find.byType(GlassTabBar)).tabs;
      expect(
        tabs
            .map((tab) => (icon: ((tab.icon! as Icon).icon), label: tab.label))
            .toList(),
        _destinations.map((d) => (icon: d.icon, label: d.label)).toList(),
      );
    });

    testWidgets('the geometry matches the measured Miuix spec', (tester) async {
      PlatformUtils.setDebugOverride(AppPlatform.android);

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(selectedIndex: 0, onDestinationSelected: (_) {}),
        ),
      );
      await tester.pump();

      final bar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
      expect(bar.barHeight, FloatingGlassNavBar.minBarHeight);
      expect(bar.barBorderRadius, FloatingGlassNavBar.barRadius);
      expect(bar.iconSize, FloatingGlassNavBar.iconSize);
      expect(bar.horizontalPadding, FloatingGlassNavBar.innerPadding);
      expect(bar.spacing, FloatingGlassNavBar.innerPadding);
      expect(bar.tabs, hasLength(4));

      // 硬约束 (交付物 4): quality is passed explicitly. Leaving it null would
      // let `resolveQuality` fall back to the widget class default `premium`.
      expect(bar.quality, GlassQuality.standard);
      expect(bar.backgroundQuality, GlassQuality.standard);
    });

    testWidgets('the glass surface carries a shadow but no oversized stroke', (
      tester,
    ) async {
      PlatformUtils.setDebugOverride(AppPlatform.android);

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(selectedIndex: 0, onDestinationSelected: (_) {}),
        ),
      );
      await tester.pump();

      // No custom stroke: it used to be drawn on the full box, which sits
      // outside the capsule GlassTabBar paints, so users saw a second larger
      // outline around the bar (2026-12-12 screenshot). The package rim is the
      // only edge now.
      expect(
        find.byKey(FloatingGlassNavBar.glassStrokeKey),
        findsNothing,
        reason: '自绘描边会比胶囊大一圈，必须由包内 rim 承担边界',
      );

      // 12 dp shadow, same colour and offset as the opaque branch: the two paths
      // must read as the same object, one of them merely translucent. The shadow
      // now comes from the shared `GlassSurface`, so it is read off the widget
      // instead of a hand-rolled `DecoratedBox`.
      final surface = tester.widget<GlassSurface>(
        find.byKey(FloatingGlassNavBar.glassShadowKey),
      );
      final shadow = surface.shadows!.single;
      expect(shadow.blurRadius, 12);
      expect(shadow.spreadRadius, 0);
      expect(shadow.offset, const Offset(0, 4));
      expect(shadow.color, const Color(0x1A000000));

      // ⚠️ The surface must NOT blur here: `GlassTabBar` already owns the bar's
      // single backdrop layer, and a blur on top of it would sample the scene a
      // second time (see the comment on `_buildGlassBar`). This assertion is the
      // guard for that budget decision.
      expect(
        surface.blurOverride,
        isFalse,
        reason:
            'the bar keeps its one package-owned backdrop; a second one here '
            'would put three full-scene reads on the home screen',
      );

    });

    testWidgets('the glass bar takes no backdrop slot of its own', (
      tester,
    ) async {
      PlatformUtils.setDebugOverride(AppPlatform.android);
      GlassSurface.resetBudgetForTest();

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(selectedIndex: 0, onDestinationSelected: (_) {}),
        ),
      );
      await tester.pump();

      // The package's own layer is not a `BackdropFilter` widget (it is a raw
      // `BackdropFilterLayer`), so the *only* thing this asserts is that the
      // shared surface did not add a second, widget-level blur on top of it.
      expect(
        find.byType(BackdropFilter),
        findsNothing,
        reason: 'a wrapper blur would sample the scene twice for one capsule',
      );
      expect(
        GlassSurface.mountedBlurredSurfaces,
        0,
        reason:
            'the nav capsule must not consume the player\'s budget slot: the '
            'home screen allows exactly two backdrops (bar + mini player)',
      );

      // ...and the glass look still comes from the package.
      expect(find.byType(GlassTabBar), findsOneWidget);
    });

    testWidgets(
      'the glass bar uses the same unselected colour as the opaque one',
      (tester) async {
        PlatformUtils.setDebugOverride(AppPlatform.android);

        await tester.pumpWidget(
          host(
            FloatingGlassNavBar(
              selectedIndex: 0,
              onDestinationSelected: (_) {},
            ),
          ),
        );
        await tester.pump();

        final scheme = Theme.of(tester.element(find.byType(GlassTabBar)))
            .colorScheme;
        final bar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
        expect(
          bar.unselectedIconColor,
          scheme.onSurface.withValues(alpha: 0.72),
        );
        expect(bar.unselectedIconColor, isNot(scheme.onSurfaceVariant));
        expect(bar.selectedIconColor, scheme.onSecondaryContainer);
      },
    );

    testWidgets('glassOverride wins over the platform probe', (tester) async {
      PlatformUtils.setDebugOverride(AppPlatform.windows);

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: true,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(FloatingGlassNavBar.glassKey), findsOneWidget);

      // ...and the other way round, so the override is a genuine two-way seam.
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(FloatingGlassNavBar.opaqueKey), findsOneWidget);
    });

    testWidgets('side margins and bottom clearance match the spec', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
        ),
      );

      final screenWidth = tester.getSize(find.byType(MaterialApp)).width;
      final barRect = tester.getRect(find.byKey(FloatingGlassNavBar.opaqueKey));

      expect(barRect.left, FloatingGlassNavBar.sideMargin);
      expect(screenWidth - barRect.right, FloatingGlassNavBar.sideMargin);
      expect(
        tester.getSize(find.byType(Scaffold)).height - barRect.bottom,
        FloatingGlassNavBar.bottomMargin,
      );
    });

    testWidgets('a stale selectedIndex is clamped instead of asserted', (
      tester,
    ) async {
      PlatformUtils.setDebugOverride(AppPlatform.android);

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(selectedIndex: 99, onDestinationSelected: (_) {}),
        ),
      );
      await tester.pump();

      // GlassTabBar.bottom asserts `selectedIndex < tabs.length`; the clamp is
      // what keeps a stale index from taking the whole shell down.
      expect(
        tester.widget<GlassTabBar>(find.byType(GlassTabBar)).selectedIndex,
        3,
      );
    });
  });

  group('large text', () {
    testWidgets('height follows the label size, not the 1 dp scale', (
      tester,
    ) async {
      // Stands in for Android 14's non-linear scaler: a 1 dp span barely moves
      // while an 11 dp label grows by 1.6x. Deriving the factor from 1 dp (what
      // the bar used to do) reports ~1.0 here, so the capsule stayed 52 dp while
      // its label grew and was clipped.
      const scaler = _NonLinearTextScaler();

      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
          textScaler: scaler,
        ),
      );

      final barSize = tester.getSize(find.byKey(FloatingGlassNavBar.opaqueKey));
      expect(
        barSize.height,
        closeTo(FloatingGlassNavBar.minBarHeight * 1.6, 1e-6),
        reason: 'the capsule did not grow with its label',
      );
      expect(tester.takeException(), isNull);

      // barHeight() is what a page uses to reserve space above the bar. It has to
      // agree with what the bar actually built, which is only true while both go
      // through the same private scale function.
      final context = tester.element(find.byKey(FloatingGlassNavBar.opaqueKey));
      expect(
        FloatingGlassNavBar.barHeight(context),
        closeTo(barSize.height, 1e-6),
        reason: 'barHeight() and build() disagree at this text scale',
      );
    });

    testWidgets('growth is clamped at 2x', (tester) async {
      late BuildContext barContext;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(3)),
            child: Builder(
              builder: (context) {
                barContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      // Above 2x there is nothing left to grow into. Asserted on barHeight()
      // rather than on a rendered capsule on purpose: at 3x the *label* keeps
      // scaling, so no height the bar can reserve fits both the glyph and the
      // text — that is the OS asking for type the bar has nowhere to put, not
      // something growing again would fix.
      expect(
        FloatingGlassNavBar.barHeight(barContext),
        FloatingGlassNavBar.minBarHeight * 2,
      );
    });

    testWidgets('a shrunken scale never shrinks the bar', (tester) async {
      await tester.pumpWidget(
        host(
          FloatingGlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            glassOverride: false,
          ),
          textScaler: const TextScaler.linear(0.8),
        ),
      );

      // Below 1x the cell would drop under the 48 dp touch minimum.
      final barSize = tester.getSize(find.byKey(FloatingGlassNavBar.opaqueKey));
      expect(barSize.height, FloatingGlassNavBar.minBarHeight);
    });
  });

  group('app shell glass scopes', () {
    // `MconnectApp.buildGlassShell` is the exact function `MaterialApp.router`'s
    // `builder` calls. Invoking it directly keeps the assertion about the glass
    // infrastructure instead of about Hive, media_kit and the auth session
    // restore, all of which pumping the whole app would drag in.
    Widget shell(DesignStyle style) {
      final container = ProviderContainer(
        overrides: [
          appBackgroundSettingsProvider.overrideWith(
            (ref) => _NoBackgroundNotifier(),
          ),
        ],
      );
      addTearDown(container.dispose);

      return UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => MconnectApp.buildGlassShell(
              context,
              const SizedBox(key: Key('routed-content')),
              style,
            ),
          ),
        ),
      );
    }

    testWidgets('DesignStyle.flat adds no glass wrapper (invariant I-8)', (
      tester,
    ) async {
      await tester.pumpWidget(shell(DesignStyle.flat));

      expect(find.byKey(glassMaterialAncestorKey), findsNothing);
      expect(find.byType(GlassAdaptiveScope), findsNothing);
      // ...but the shell content is still built, and no *extra* full-screen
      // Material plate was introduced.
      expect(find.byKey(const Key('routed-content')), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const Key('routed-content')),
          matching: find.byType(Material),
        ),
        findsNothing,
      );
    });

    testWidgets(
      'DesignStyle.glass installs the glass scope behind a Material',
      (tester) async {
        await tester.pumpWidget(shell(DesignStyle.glass));

        expect(find.byType(GlassAdaptiveScope), findsOneWidget);
        expect(find.byKey(glassMaterialAncestorKey), findsOneWidget);
        expect(find.byKey(const Key('routed-content')), findsOneWidget);

        // The injected Material is the transparency bridge the package needs; a
        // default (`canvas`) Material would paint an opaque plate over the
        // background shell.
        expect(
          tester.widget<Material>(find.byKey(glassMaterialAncestorKey)).type,
          MaterialType.transparency,
        );
        // It must be an *ancestor* of the routed content, not a sibling.
        expect(
          find.ancestor(
            of: find.byKey(const Key('routed-content')),
            matching: find.byKey(glassMaterialAncestorKey),
          ),
          findsOneWidget,
        );
      },
    );
  });
}

/// A stand-in for Android 14's non-linear text scaler: a 1 dp span barely moves
/// while a real label grows by 1.6x. [TextScaler.linear] cannot express that,
/// which is exactly why the bar may not derive its growth factor from 1 dp.
class _NonLinearTextScaler extends TextScaler {
  const _NonLinearTextScaler();

  @override
  double scale(double fontSize) => fontSize >= 8 ? fontSize * 1.6 : fontSize;

  @override
  double get textScaleFactor => 1.6;
}

class _NoBackgroundNotifier extends AppBackgroundSettingsNotifier {
  _NoBackgroundNotifier() {
    state = const AppBackgroundSettings();
  }
}
