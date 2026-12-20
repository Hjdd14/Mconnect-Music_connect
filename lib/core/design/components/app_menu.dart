import 'package:flutter/material.dart';

import '../../theme/app_text.dart';
import '../design_tokens.dart';

/// One row in an [showAppMenu] popup.
///
/// A plain data class (not a widget) so callers can describe a menu without
/// knowing how a menu is built, and so a test can assert the returned value.
@immutable
class AppMenuItem<T> {
  const AppMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.enabled = true,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool enabled;

  /// Renders the label in the theme's error colour. Used for "delete"/"clear"
  /// rows; it does **not** add a confirmation — that is the caller's job.
  final bool destructive;
}

/// Shows the redesign's context menu.
///
/// ## Why this widget exists
///
/// `showMenu` was called from five places with five different shapes: two passed
/// no shape at all (Material's 4 dp menu), one a 12 dp card, one an elevation-8
/// plate, and one a raw `PopupMenuButton`. This wrapper pins the menu's surface,
/// radius, padding and item height, and hands back the chosen value.
///
/// ## What differs between the two styles
///
/// * flat — an opaque [DesignTokens.overlay] plate, radius
///   [DesignTokens.tileRadius], elevation 6.
/// * glass — the same plate but [DesignTokens.overlay] already carries the glass
///   alpha, radius is the larger glass tile radius, and elevation is 0: an
///   elevation-tinted menu on a glass background reads as grey haze.
///
/// ## Invariants
///
/// * Built on [showMenu], so the barrier, focus trap, Escape-to-dismiss, keyboard
///   traversal and out-of-bounds repositioning are Material's, not ours.
/// * Items are always 48 dp tall: a menu row is a tap target.
class AppMenu {
  AppMenu._();

  /// Height of one menu row.
  static const double itemHeight = 48;

  static const EdgeInsets _menuPadding = EdgeInsets.symmetric(vertical: 8);
  static const EdgeInsets _itemPadding = EdgeInsets.symmetric(horizontal: 12);
  static const BoxConstraints _constraints = BoxConstraints(minWidth: 180);
  static const double _flatElevation = 6;
  static const double _glassElevation = 0;
  static const double _iconSize = 20;
  static const double _iconGap = 10;
}

/// Opens a popup menu anchored to [context] (or to [globalPosition]).
///
/// [position] wins when the caller already has a rectangle to anchor to; when
/// both are null the widget behind [context] is used, which is what a
/// "more" button wants.
Future<T?> showAppMenu<T>(
  BuildContext context, {
  required List<AppMenuItem<T>> items,
  RelativeRect? position,
  Offset? globalPosition,
  T? initialValue,
  String? semanticLabel,
  bool useRootNavigator = true,
}) {
  assert(items.isNotEmpty, 'a menu with no items cannot be opened');
  final tokens = DesignTokens.of(context);
  final scheme = Theme.of(context).colorScheme;
  final anchor = position ?? _anchorFrom(context, globalPosition);

  return showMenu<T>(
    context: context,
    position: anchor,
    useRootNavigator: useRootNavigator,
    initialValue: initialValue,
    semanticLabel: semanticLabel,
    elevation: tokens.glass ? AppMenu._glassElevation : AppMenu._flatElevation,
    color: tokens.overlay,
    surfaceTintColor: Colors.transparent,
    menuPadding: AppMenu._menuPadding,
    constraints: AppMenu._constraints,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.tileRadius),
      side: tokens.glass
          ? BorderSide(color: tokens.glassRim, width: tokens.rimWidth)
          : BorderSide.none,
    ),
    items: <PopupMenuEntry<T>>[
      for (final item in items)
        PopupMenuItem<T>(
          value: item.value,
          enabled: item.enabled,
          height: AppMenu.itemHeight,
          padding: AppMenu._itemPadding,
          child: Row(
            children: [
              if (item.icon != null) ...[
                Icon(
                  item.icon,
                  size: AppMenu._iconSize,
                  color: _foreground(scheme, item),
                ),
                const SizedBox(width: AppMenu._iconGap),
              ],
              Expanded(
                child: Text(
                  item.label,
                  style: AppText.body.copyWith(
                    color: _foreground(scheme, item),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

Color _foreground(ColorScheme scheme, AppMenuItem<Object?> item) {
  if (!item.enabled) return scheme.onSurface.withValues(alpha: 0.38);
  if (item.destructive) return scheme.error;
  return scheme.onSurface;
}

RelativeRect _anchorFrom(BuildContext context, Offset? globalPosition) {
  final overlay =
      Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
  final overlaySize = overlay?.size ?? MediaQuery.sizeOf(context);
  final bounds = Offset.zero & overlaySize;

  if (globalPosition != null) {
    return RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
      bounds,
    );
  }

  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize || !box.attached) {
    // Degenerate anchor (a zero-size widget, or one being rebuilt): drop the
    // menu at the vertical middle instead of throwing.
    return RelativeRect.fromRect(
      Rect.fromLTWH(0, overlaySize.height / 2, overlaySize.width, 0),
      bounds,
    );
  }
  final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
  final bottomRight = box.localToGlobal(
    box.size.bottomRight(Offset.zero),
    ancestor: overlay,
  );
  return RelativeRect.fromRect(Rect.fromPoints(topLeft, bottomRight), bounds);
}
