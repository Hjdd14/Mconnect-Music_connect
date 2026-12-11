import 'package:flutter/material.dart';

import 'app_radius.dart';
import 'app_theme.dart';

/// Corner radius Miuix uses for cards and input fields.
const double miuixCardRadius = AppRadius.xl;

/// Corner radius of the floating bottom navigation capsule (阶段 B/C).
const double miuixNavBarRadius = AppRadius.xxl;

/// Corner radius for buttons, chips and grouped row fills.
const double miuixTileRadius = AppRadius.lg;

/// Corner radius for the dialog surface.
///
/// The one radius the shared scale does not carry: a phone dialog is a floating
/// plate rather than a sheet, and Miuix draws it rounder than [AppRadius.xxl].
const double miuixDialogRadius = 32;

/// Corner radius for the top of a modal bottom sheet.
const double miuixSheetRadius = AppRadius.xxl;

/// Corner radius for the tab indicator pill.
const double miuixTabIndicatorRadius = AppRadius.md;

/// Minimum height for Miuix buttons.
const double miuixButtonMinHeight = 40;

/// Default glyph size for a bare [Icon] under the Miuix theme.
///
/// Material's 24 dp reads heavy at this density, and 22 is the size the rest of
/// the app already hand-rolls on rows and toolbars.
const double miuixIconSize = 22;

/// Size of an [IconButton]'s painted surface.
///
/// 40 dp of ink inside a 48 dp padded tap target: the surface gets smaller and
/// quieter, the thing you can actually hit does not.
const double miuixIconButtonSize = 40;

/// Glyph size inside an [IconButton].
///
/// Two dp below [miuixIconSize] so a 20 dp glyph still looks centred inside its
/// 40 dp plate instead of filling it edge to edge.
const double miuixIconButtonIconSize = 20;

/// Corner radius of an [IconButton]'s state overlay.
const double miuixIconButtonRadius = AppRadius.md;

/// Alpha of the pressed / hovered state overlay.
const double miuixPressedOverlayAlpha = 0.08;

/// Space a [Divider] reserves around its hairline.
///
/// Was 0.5, which is *smaller than the line itself*: [Divider] sizes its box to
/// [DividerThemeData.space], so a 0.5 dp space collapsed every separator into a
/// sub-pixel bar with no breathing room — the divider either vanished or touched
/// the neighbouring text. 8 dp is a real gap around a 0.5 dp hairline.
const double miuixDividerSpace = 8;

/// Thickness of a [Divider]'s hairline.
const double miuixDividerThickness = 0.5;

/// Stroke width of a [CircularProgressIndicator].
const double miuixCircularStrokeWidth = 3;

const EdgeInsets _buttonPadding = EdgeInsets.symmetric(
  horizontal: 20,
  vertical: 10,
);

/// The state overlay every Miuix control paints on press.
///
/// [NoSplash] removes the ink ripple on purpose — a ripple bleeding through the
/// liquid-glass chrome is exactly the Material tell the Miuix style is trying not
/// to have — but the splash was the *only* feedback several controls had. With no
/// splash **and** no overlay, a Miuix button or icon button gives no response at
/// all ("点了没反应"). So every interactive slot below sets an overlayColor by
/// hand: 8% of the foreground on press, 4% on hover/focus.
WidgetStateProperty<Color?> _stateOverlay(Color color) {
  return WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.pressed)) {
      return color.withValues(alpha: miuixPressedOverlayAlpha);
    }
    if (states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.focused)) {
      return color.withValues(alpha: miuixPressedOverlayAlpha / 2);
    }
    return null;
  });
}

/// Miuix-flavoured theme built *on top of* the existing Material theme.
///
/// The Miuix visual language is a **shape and surface** language rather than a
/// different colour system, so this stays a [ThemeData.copyWith] overlay on
/// [AppTheme]: the colour scheme (and therefore the user's chosen seed colour),
/// typography and component behaviour are inherited verbatim. Only the slots that
/// materially change how a widget reads are overridden.
///
/// What is overridden and why:
/// * [ThemeData.cardTheme] — flat, [miuixCardRadius] corners.
/// * [ThemeData.inputDecorationTheme] — the same radius, plus a filled plate and
///   an [ColorScheme.onSurfaceVariant] hint so an empty field is visible on a
///   busy glass background instead of being a hairline with nothing inside.
/// * the four button themes — [miuixTileRadius] corners, a 40 dp minimum height
///   and (because [ThemeData.splashFactory] is [NoSplash]) an explicit press
///   overlay.
/// * [ThemeData.iconTheme] / [ThemeData.iconButtonTheme] — 22 dp glyphs, 40 dp
///   plates with a 12 dp radius and a press overlay.
/// * [ThemeData.switchTheme] / [ThemeData.sliderTheme] /
///   [ThemeData.checkboxTheme] / [ThemeData.radioTheme] — thinner,
///   outline-driven controls matching the flat-surface language.
/// * [ThemeData.chipTheme] / [ThemeData.segmentedButtonTheme] /
///   [ThemeData.tabBarTheme] — pill shapes.
/// * [ThemeData.dialogTheme] / [ThemeData.bottomSheetTheme] /
///   [ThemeData.popupMenuTheme] — the Miuix radii, a real surface colour and
///   **elevation 0 / no surface tint**: elevation-tinted surfaces stack on the
///   glass background as grey haze patches.
/// * [ThemeData.textSelectionTheme] — the seed colour, so a selection does not
///   read as Material blue inside a Miuix surface.
/// * [ThemeData.dividerTheme] — a hairline inside a real 8 dp gap (see
///   [miuixDividerSpace]).
/// * [ThemeData.progressIndicatorTheme] — 3 dp circular stroke, matching the
///   linear bar.
///
/// Deliberately **not** overridden: [ThemeData.listTileTheme]. It used to set
/// shape, contentPadding and minTileHeight: 56, and all three are byte-for-byte
/// Material's own defaults (EdgeInsets.symmetric(horizontal: 16), and 56 dp is
/// [ListTile]'s one-line tile height), so the 16 dp radius never appeared
/// anywhere on screen. Making it appear needs a tileColor, and a filled tile
/// would paint an opaque rounded plate over the wallpaper — the exact regression
/// [AppTheme] avoids by keeping scaffoldBackgroundColor transparent. Pages that do
/// fill a row already own that fill and round it with [miuixTileRadius].
///
/// Everything else is inherited so that the Material path (I-8) is untouched:
/// this function is only ever consulted when the user selected [UiStyle.miuix].
///
/// [base] defaults to [AppTheme.light]/[AppTheme.dark] for [brightness], which
/// keeps call sites simple while still allowing a caller to pass an already
/// computed theme.
ThemeData miuixTheme({
  required Brightness brightness,
  required Color seedColor,
  ThemeData? base,
}) {
  final resolvedBase =
      base ??
      (brightness == Brightness.dark
          ? AppTheme.dark(seedColor: seedColor)
          : AppTheme.light(seedColor: seedColor));

  final scheme = resolvedBase.colorScheme;
  const tileShape = RoundedRectangleBorder(borderRadius: AppRadius.lgAll);
  final buttonStyle = ButtonStyle(
    shape: const WidgetStatePropertyAll<OutlinedBorder>(tileShape),
    minimumSize: const WidgetStatePropertyAll(Size(0, miuixButtonMinHeight)),
    padding: const WidgetStatePropertyAll(_buttonPadding),
    visualDensity: VisualDensity.standard,
    overlayColor: _stateOverlay(scheme.onSurface),
  );

  return resolvedBase.copyWith(
    // ── Surfaces ────────────────────────────────────────────────────────────
    cardTheme: resolvedBase.cardTheme.copyWith(
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.xlAll),
    ),
    // No listTileTheme: see the doc comment above — the previous three keys were
    // Material's own defaults, i.e. invisible no-ops.
    inputDecorationTheme: resolvedBase.inputDecorationTheme.copyWith(
      border: const OutlineInputBorder(borderRadius: AppRadius.xlAll),
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),
    dividerTheme: resolvedBase.dividerTheme.copyWith(
      thickness: miuixDividerThickness,
      space: miuixDividerSpace,
    ),
    dialogTheme: resolvedBase.dialogTheme.copyWith(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(miuixDialogRadius)),
      ),
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    bottomSheetTheme: resolvedBase.bottomSheetTheme.copyWith(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetTop),
      backgroundColor: scheme.surfaceContainerLow,
      showDragHandle: true,
      dragHandleColor: scheme.onSurfaceVariant.withValues(alpha: 0.4),
    ),
    popupMenuTheme: resolvedBase.popupMenuTheme.copyWith(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.xlAll),
      surfaceTintColor: Colors.transparent,
      elevation: 2,
    ),

    // ── Icons ───────────────────────────────────────────────────────────────
    iconTheme: IconThemeData(
      size: miuixIconSize,
      color: scheme.onSurfaceVariant,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        // The painted plate is 40 dp; tapTargetSize: padded keeps the hit area
        // at Material's 48 dp, so shrinking the ink does not shrink the target.
        fixedSize: const WidgetStatePropertyAll(
          Size(miuixIconButtonSize, miuixIconButtonSize),
        ),
        shape: const WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
        ),
        iconSize: const WidgetStatePropertyAll(miuixIconButtonIconSize),
        tapTargetSize: MaterialTapTargetSize.padded,
        overlayColor: _stateOverlay(scheme.onSurface),
      ),
    ),

    // ── Buttons ─────────────────────────────────────────────────────────────
    //
    // Paired with splashFactory: NoSplash below. Every one of these carries the
    // overlayColor from _stateOverlay; removing the splash without adding the
    // overlay is what makes a control feel dead.
    splashFactory: NoSplash.splashFactory,
    filledButtonTheme: FilledButtonThemeData(
      style:
          resolvedBase.filledButtonTheme.style?.merge(buttonStyle) ??
          buttonStyle,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: (resolvedBase.elevatedButtonTheme.style ?? const ButtonStyle())
          .merge(buttonStyle)
          .copyWith(elevation: const WidgetStatePropertyAll(0)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: (resolvedBase.outlinedButtonTheme.style ?? const ButtonStyle())
          .merge(buttonStyle)
          .copyWith(
            side: WidgetStatePropertyAll(
              BorderSide(color: scheme.outlineVariant),
            ),
          ),
    ),
    textButtonTheme: TextButtonThemeData(
      style:
          resolvedBase.textButtonTheme.style?.merge(buttonStyle) ?? buttonStyle,
    ),

    // ── Selection controls ──────────────────────────────────────────────────
    //
    // The Miuix switch is an outlined track with a filled thumb rather than
    // Material's fully-filled track, so the outline carries the "on" state
    // colour and the track only fills while selected.
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return Colors.transparent;
        }
        return scheme.outline;
      }),
      trackOutlineWidth: const WidgetStatePropertyAll(1.5),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return scheme.primary;
        }
        return scheme.surfaceContainerHighest;
      }),
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return scheme.onPrimary;
        }
        return scheme.outline;
      }),
      overlayColor: _stateOverlay(scheme.onSurface),
    ),
    checkboxTheme: resolvedBase.checkboxTheme.copyWith(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.xsAll),
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return scheme.primary;
        }
        return Colors.transparent;
      }),
      side: BorderSide(color: scheme.outline, width: 1.5),
      overlayColor: _stateOverlay(scheme.onSurface),
    ),
    radioTheme: resolvedBase.radioTheme.copyWith(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return scheme.primary;
        }
        return scheme.outline;
      }),
      overlayColor: _stateOverlay(scheme.onSurface),
    ),
    sliderTheme: resolvedBase.sliderTheme.copyWith(
      trackHeight: 4,
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: 0.12),
      showValueIndicator: ShowValueIndicator.onlyForDiscrete,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: scheme.primary,
      selectionColor: scheme.primary.withValues(alpha: 0.24),
      selectionHandleColor: scheme.primary,
    ),
    progressIndicatorTheme: resolvedBase.progressIndicatorTheme.copyWith(
      linearTrackColor: scheme.surfaceContainerHighest,
      linearMinHeight: 3,
      strokeWidth: miuixCircularStrokeWidth,
    ),

    // ── Pills ───────────────────────────────────────────────────────────────
    chipTheme: resolvedBase.chipTheme.copyWith(
      shape: const StadiumBorder(),
      side: BorderSide(color: scheme.outlineVariant),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: (resolvedBase.segmentedButtonTheme.style ?? const ButtonStyle())
          .merge(
            ButtonStyle(
              shape: const WidgetStatePropertyAll(StadiumBorder()),
              minimumSize: const WidgetStatePropertyAll(
                Size(0, miuixButtonMinHeight),
              ),
            ),
          ),
    ),
    tabBarTheme: resolvedBase.tabBarTheme.copyWith(
      indicator: BoxDecoration(
        borderRadius: BorderRadius.circular(miuixTabIndicatorRadius),
        color: scheme.primary.withValues(alpha: 0.14),
      ),
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      labelColor: scheme.primary,
      unselectedLabelColor: scheme.onSurfaceVariant,
    ),

    // ── Feedback ────────────────────────────────────────────────────────────
    snackBarTheme: resolvedBase.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.lgAll),
    ),
    tooltipTheme: resolvedBase.tooltipTheme.copyWith(
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: AppRadius.mdAll,
      ),
    ),
  );
}
