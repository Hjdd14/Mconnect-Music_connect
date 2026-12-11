import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/theme/app_radius.dart';
import 'package:mconnect/core/theme/app_theme.dart';
import 'package:mconnect/core/theme/miuix_theme.dart';
import 'package:mconnect/core/widgets/app_bottom_nav_bar.dart';

/// Extracts the corner radius of a shape so the assertions can state the
/// numeric Miuix spec instead of restating the implementation.
double _cornerRadius(ShapeBorder? shape) {
  expect(shape, isA<RoundedRectangleBorder>());
  final border = shape! as RoundedRectangleBorder;
  final radius = border.borderRadius;
  expect(radius, isA<BorderRadius>());
  final resolved = radius as BorderRadius;
  // All Miuix shapes are uniform; assert that so a lopsided shape cannot slip.
  expect(resolved.topLeft, resolved.topRight);
  expect(resolved.topLeft, resolved.bottomLeft);
  return resolved.topLeft.x;
}

/// Alpha of a resolved overlay colour, or null when the state paints nothing.
double? _overlayAlpha(WidgetStateProperty<Color?>? overlay, WidgetState state) {
  if (overlay == null) return null;
  return overlay.resolve(<WidgetState>{state})?.a;
}

void main() {
  const seed = Color(0xFFE91E63);

  group('miuixTheme overrides the Miuix shape specs', () {
    final theme = miuixTheme(brightness: Brightness.light, seedColor: seed);
    final scheme = theme.colorScheme;

    test('cards are flat with the Miuix card radius', () {
      expect(theme.cardTheme.elevation, 0);
      expect(_cornerRadius(theme.cardTheme.shape), miuixCardRadius);
    });

    test('list tiles keep Material defaults instead of fake overrides', () {
      // The slot used to set shape / contentPadding / minTileHeight: 56, and all
      // three are Material's own defaults, so the 16 dp radius never appeared on
      // screen. A shape is only visible once a tile has a fill, and filling every
      // tile paints an opaque plate over the wallpaper (the exact regression
      // AppTheme avoids by keeping the scaffold transparent) — so the honest fix
      // is no override at all. If someone re-adds one, this fails and forces the
      // decision to be re-made on purpose.
      expect(theme.listTileTheme.shape, isNull);
      expect(theme.listTileTheme.contentPadding, isNull);
      expect(theme.listTileTheme.minTileHeight, isNull);
      expect(
        theme.listTileTheme,
        AppTheme.light(seedColor: seed).listTileTheme,
        reason: 'the Miuix theme must not restate Material defaults',
      );
    });

    test('dialogs use the larger Miuix dialog radius', () {
      expect(_cornerRadius(theme.dialogTheme.shape), miuixDialogRadius);
    });

    test('dialogs are a real surface with no elevation tint', () {
      expect(theme.dialogTheme.elevation, 0);
      expect(theme.dialogTheme.backgroundColor, scheme.surfaceContainerHigh);
      // An elevation tint over the glass background stacks as a grey haze patch.
      expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
    });

    test('bottom sheets are Miuix-rounded and carry a drag handle', () {
      final border = theme.bottomSheetTheme.shape! as RoundedRectangleBorder;
      final radius = border.borderRadius as BorderRadius;
      expect(radius.topLeft.x, miuixSheetRadius);
      expect(radius.bottomLeft, Radius.zero);
      expect(theme.bottomSheetTheme.showDragHandle, isTrue);
      // A sheet with no background colour is transparent over the wallpaper and
      // its drag handle and content float on nothing.
      expect(
        theme.bottomSheetTheme.backgroundColor,
        scheme.surfaceContainerLow,
      );
    });

    test('popup menus are Miuix-rounded, flat-tinted and light', () {
      expect(_cornerRadius(theme.popupMenuTheme.shape), miuixCardRadius);
      expect(theme.popupMenuTheme.surfaceTintColor, Colors.transparent);
      expect(theme.popupMenuTheme.elevation, 2);
    });

    test('dividers keep a hairline inside a real gap', () {
      // space is the *box* the divider occupies. At 0.5 the separator had less
      // room than the line it draws, so every divider either vanished or touched
      // the neighbouring text.
      expect(theme.dividerTheme.space, miuixDividerSpace);
      expect(theme.dividerTheme.space, greaterThan(miuixDividerThickness));
      expect(theme.dividerTheme.thickness, miuixDividerThickness);
    });

    test('buttons share the tile radius and the Miuix minimum height', () {
      for (final style in [
        theme.filledButtonTheme.style,
        theme.elevatedButtonTheme.style,
        theme.outlinedButtonTheme.style,
        theme.textButtonTheme.style,
      ]) {
        expect(style, isNotNull);
        final size = style!.minimumSize?.resolve(<WidgetState>{});
        expect(size?.height, miuixButtonMinHeight);
        expect(
          _cornerRadius(style.shape?.resolve(<WidgetState>{})),
          miuixTileRadius,
        );
      }
    });

    test('but themes are pills', () {
      final chipShape = theme.chipTheme.shape;
      expect(chipShape, isA<StadiumBorder>());
      final segmented = theme.segmentedButtonTheme.style!.shape?.resolve(
        <WidgetState>{},
      );
      expect(segmented, isA<StadiumBorder>());
    });

    test('the tab indicator is a rounded pill and the divider is gone', () {
      final indicator = theme.tabBarTheme.indicator;
      expect(indicator, isA<BoxDecoration>());
      final radius = (indicator! as BoxDecoration).borderRadius;
      expect(radius, BorderRadius.circular(miuixTabIndicatorRadius));
      expect(theme.tabBarTheme.dividerColor, Colors.transparent);
    });

    test('the switch is outline-driven when off and filled when on', () {
      final switchTheme = theme.switchTheme;

      expect(
        switchTheme.trackOutlineColor!.resolve(<WidgetState>{}),
        scheme.outline,
      );
      expect(
        switchTheme.trackOutlineColor!.resolve(<WidgetState>{
          WidgetState.selected,
        }),
        Colors.transparent,
      );
      expect(
        switchTheme.trackColor!.resolve(<WidgetState>{WidgetState.selected}),
        scheme.primary,
      );
      expect(switchTheme.trackOutlineWidth!.resolve(<WidgetState>{}), 1.5);
    });

    test('checkbox and radio follow the seed colour', () {
      expect(
        theme.checkboxTheme.fillColor!.resolve(<WidgetState>{
          WidgetState.selected,
        }),
        scheme.primary,
      );
      expect(
        theme.checkboxTheme.fillColor!.resolve(<WidgetState>{}),
        Colors.transparent,
      );
      expect(
        _cornerRadius(theme.checkboxTheme.shape),
        AppRadius.xs,
        reason: 'a Material square checkbox reads as a platform control',
      );
      expect(
        theme.radioTheme.fillColor!.resolve(<WidgetState>{
          WidgetState.selected,
        }),
        scheme.primary,
      );
      expect(
        theme.radioTheme.fillColor!.resolve(<WidgetState>{}),
        scheme.outline,
      );
    });

    test('text selection uses the seed colour, not Material blue', () {
      expect(theme.textSelectionTheme.cursorColor, scheme.primary);
      expect(theme.textSelectionTheme.selectionHandleColor, scheme.primary);
      expect(
        theme.textSelectionTheme.selectionColor,
        scheme.primary.withValues(alpha: 0.24),
      );
    });

    test('input fields are filled and their hints are readable', () {
      expect(theme.inputDecorationTheme.filled, isTrue);
      expect(
        theme.inputDecorationTheme.fillColor,
        scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      );
      expect(
        theme.inputDecorationTheme.hintStyle?.color,
        scheme.onSurfaceVariant,
      );
      final border = theme.inputDecorationTheme.border;
      expect(border, isA<OutlineInputBorder>());
      expect(
        (border! as OutlineInputBorder).borderRadius.topLeft.x,
        miuixCardRadius,
      );
    });

    test('progress indicators share one stroke weight', () {
      expect(
        theme.progressIndicatorTheme.strokeWidth,
        miuixCircularStrokeWidth,
      );
      expect(theme.progressIndicatorTheme.linearMinHeight, 3);
      expect(
        theme.progressIndicatorTheme.linearTrackColor,
        scheme.surfaceContainerHighest,
      );
    });

    test('snackbars float with the tile radius', () {
      expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
      expect(_cornerRadius(theme.snackBarTheme.shape), miuixTileRadius);
    });
  });

  group('icons and press feedback', () {
    final theme = miuixTheme(brightness: Brightness.light, seedColor: seed);
    final scheme = theme.colorScheme;

    test('bare icons are 22 dp on the variant colour', () {
      expect(theme.iconTheme.size, miuixIconSize);
      expect(miuixIconSize, 22);
      expect(theme.iconTheme.color, scheme.onSurfaceVariant);
    });

    test('icon buttons are 40 dp plates with a 12 dp radius', () {
      final style = theme.iconButtonTheme.style;
      expect(style, isNotNull);
      expect(
        style!.fixedSize?.resolve(<WidgetState>{}),
        const Size(miuixIconButtonSize, miuixIconButtonSize),
      );
      expect(
        _cornerRadius(style.shape?.resolve(<WidgetState>{})),
        miuixIconButtonRadius,
      );
      expect(style.iconSize?.resolve(<WidgetState>{}), miuixIconButtonIconSize);
      expect(miuixIconButtonIconSize, lessThan(miuixIconSize));
      // The plate is 40 dp but the *tap* target must stay Material's 48 dp.
      expect(style.tapTargetSize, MaterialTapTargetSize.padded);
    });

    test('the splash is gone everywhere', () {
      expect(theme.splashFactory, same(NoSplash.splashFactory));
      // ...and the Material theme is untouched (invariant I-8): if AppTheme ever
      // starts inheriting the Miuix splash, the ripple disappears app-wide.
      for (final base in [
        AppTheme.light(seedColor: seed),
        AppTheme.dark(seedColor: seed),
      ]) {
        expect(base.splashFactory, isNot(same(NoSplash.splashFactory)));
      }
    });

    test('every pressable slot re-adds a press overlay', () {
      // Removing the splash without an overlay is "点了没反应": no ripple, no
      // highlight, no response at all. Every slot that lost the splash has to
      // carry its own overlay — this is the ratchet that keeps a future slot
      // from being added silently without one.
      final slots = <String, WidgetStateProperty<Color?>?>{
        'filledButton': theme.filledButtonTheme.style?.overlayColor,
        'elevatedButton': theme.elevatedButtonTheme.style?.overlayColor,
        'outlinedButton': theme.outlinedButtonTheme.style?.overlayColor,
        'textButton': theme.textButtonTheme.style?.overlayColor,
        'iconButton': theme.iconButtonTheme.style?.overlayColor,
      };
      expect(slots.values, everyElement(isNotNull));
      for (final entry in slots.entries) {
        expect(
          _overlayAlpha(entry.value, WidgetState.pressed),
          closeTo(miuixPressedOverlayAlpha, 1e-6),
          reason: 'no press feedback on ${entry.key}',
        );
        expect(
          _overlayAlpha(entry.value, WidgetState.hovered),
          closeTo(miuixPressedOverlayAlpha / 2, 1e-6),
          reason: 'no hover feedback on ${entry.key}',
        );
        expect(
          entry.value!.resolve(<WidgetState>{}),
          isNull,
          reason: 'resting state is tinted for ${entry.key}',
        );
      }
    });

    test('the overlay uses the foreground colour, not an arbitrary tint', () {
      expect(
        theme.filledButtonTheme.style!.overlayColor!.resolve(<WidgetState>{
          WidgetState.pressed,
        }),
        scheme.onSurface.withValues(alpha: miuixPressedOverlayAlpha),
      );
    });
  });

  group('the bottom bar never cuts the background off', () {
    // The app's scaffold background is transparent on purpose, so what shows
    // through the window (the launcher wallpaper or a custom background image) is
    // the real background. An opaque NavigationBar cut it off in a rectangle --
    // the "背景被切成一块" the user reported. Both styles must leave it see-through.
    for (final entry in {
      'light': AppTheme.light(seedColor: seed),
      'dark': AppTheme.dark(seedColor: seed),
    }.entries) {
      test('AppTheme.${entry.key} navigation bar is fully transparent', () {
        final barTheme = entry.value.navigationBarTheme;
        expect(barTheme.backgroundColor, Colors.transparent);
        // Material 3 tints surfaces by elevation; a non-transparent tint would
        // re-introduce a translucent fill even with a transparent colour.
        expect(barTheme.surfaceTintColor, Colors.transparent);
      });
    }

    test('the Miuix theme inherits the transparent bar', () {
      final miuix = miuixTheme(brightness: Brightness.dark, seedColor: seed);
      expect(miuix.navigationBarTheme.backgroundColor, Colors.transparent);
      expect(miuix.navigationBarTheme.surfaceTintColor, Colors.transparent);
    });

    testWidgets('the rendered NavigationBar paints no opaque fill', (
      tester,
    ) async {
      // Assert against the app's real bar rather than a hand-built one, so this
      // covers whatever the app actually paints.
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.dark(seedColor: seed),
            home: Scaffold(
              body: AppBottomNavBar(
                selectedIndex: 0,
                onDestinationSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // What the widget resolves, not just the theme slot: a widget-level
      // backgroundColor default could otherwise override the theme.
      final rendered = tester.widget<NavigationBar>(find.byType(NavigationBar));
      final resolvedBackground =
          rendered.backgroundColor ??
          Theme.of(tester.element(find.byType(NavigationBar)))
              .navigationBarTheme
              .backgroundColor;
      expect(
        resolvedBackground?.a,
        0.0,
        reason: 'an opaque bar would cut the background off in a rectangle',
      );
      expect(
        Theme.of(tester.element(find.byType(NavigationBar)))
            .navigationBarTheme
            .surfaceTintColor
            ?.a,
        0.0,
      );
    });
  });

  group('Material path is untouched (I-8)', () {
    test('AppTheme keeps its own card shape, not the Miuix one', () {
      final material = AppTheme.light(seedColor: seed);
      final miuix = miuixTheme(brightness: Brightness.light, seedColor: seed);

      // The two themes must not be interchangeable: if someone routes the
      // Material path through miuixTheme this fails.
      expect(_cornerRadius(material.cardTheme.shape), isNot(miuixCardRadius));
      expect(_cornerRadius(miuix.cardTheme.shape), miuixCardRadius);
    });

    test('AppTheme is unaffected by the presence of miuixTheme', () {
      final before = AppTheme.light(seedColor: seed);
      miuixTheme(brightness: Brightness.light, seedColor: seed);
      final after = AppTheme.light(seedColor: seed);

      expect(
        _cornerRadius(after.cardTheme.shape),
        _cornerRadius(before.cardTheme.shape),
      );
      expect(after.colorScheme.primary, before.colorScheme.primary);
      expect(after.splashFactory, before.splashFactory);
      expect(after.dividerTheme.space, before.dividerTheme.space);
    });

    test('importing the dark variant also honours brightness', () {
      final dark = miuixTheme(brightness: Brightness.dark, seedColor: seed);
      expect(dark.brightness, Brightness.dark);
      expect(_cornerRadius(dark.cardTheme.shape), miuixCardRadius);
    });

    test('the dark Miuix surfaces are built from the dark scheme', () {
      final dark = miuixTheme(brightness: Brightness.dark, seedColor: seed);
      expect(
        dark.dialogTheme.backgroundColor,
        dark.colorScheme.surfaceContainerHigh,
      );
      expect(
        dark.inputDecorationTheme.hintStyle?.color,
        dark.colorScheme.onSurfaceVariant,
      );
    });
  });
}
