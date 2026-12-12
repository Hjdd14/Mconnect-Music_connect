import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// The two visual languages the app ships (2026-12-11 redesign).
///
/// * [DesignStyle.flat] - opaque tonal surfaces, hairline strokes, low shadows.
/// * [DesignStyle.glass] - translucent functional layers (navigation, bars,
///   sheets, mini player) over the app background, with a rim and a tint.
///
/// Both are *complete* styles: every page must be usable in either. The
/// difference is material and shape, never information architecture.
enum DesignStyle { flat, glass }

/// Compatibility surface for the pre-redesign names.
///
/// `UiStyle.material` was the flat Material look and `UiStyle.miux` the glass
/// one, so the old constants stay valid and every existing `case UiStyle.x:`
/// keeps compiling - the switched type is now [DesignStyle]. Persisted settings
/// are migrated in [UiStyleSettings.fromJson].
abstract final class UiStyle {
  UiStyle._();

  static const DesignStyle material = DesignStyle.flat;
  static const DesignStyle miuix = DesignStyle.glass;
  static const List<DesignStyle> values = DesignStyle.values;
}

const _settingsBox = 'settings';
const _androidKey = 'design_style_android';
const _windowsKey = 'design_style_windows';

/// Legacy key, still read once so an existing install keeps its choice.
const _legacyKey = 'ui_style';

@immutable
class UiStyleSettings {
  final DesignStyle style;

  const UiStyleSettings({this.style = DesignStyle.flat});

  UiStyleSettings copyWith({DesignStyle? style}) {
    return UiStyleSettings(style: style ?? this.style);
  }

  Map<String, dynamic> toJson() => {'style': style.name};

  /// Parses [raw] defensively.
  ///
  /// Accepts both the current names (`flat`/`glass`) and the pre-redesign ones
  /// (`material`/`miuix`); anything else falls back to [DesignStyle.flat].
  factory UiStyleSettings.fromJson(Object? raw) {
    return UiStyleSettings(style: designStyleFromName(raw));
  }

  @override
  bool operator ==(Object other) =>
      other is UiStyleSettings && other.style == style;

  @override
  int get hashCode => style.hashCode;

  @override
  String toString() => 'UiStyleSettings(style: $style)';
}

/// Maps a persisted value onto a [DesignStyle], tolerating the old names.
DesignStyle designStyleFromName(Object? raw) {
  switch (raw) {
    case 'flat':
    case 'material':
      return DesignStyle.flat;
    case 'glass':
    case 'miuix':
      return DesignStyle.glass;
    default:
      return DesignStyle.flat;
  }
}

/// User-selectable visual style, persisted per platform.
///
/// Android and Windows are stored under different keys: a user may want the
/// glass look on the phone and the flat look on the desktop (or the reverse),
/// and a single key would silently drag one platform into the other's choice.
final uiStyleProvider = StateNotifierProvider<UiStyleNotifier, UiStyleSettings>(
  (ref) => UiStyleNotifier(),
);

class UiStyleNotifier extends StateNotifier<UiStyleSettings> {
  Future<void> ready = Future.value();

  /// [initialStyle] seeds the state so tests can start from a known style.
  UiStyleNotifier({DesignStyle? initialStyle, bool? isDesktop})
    : _isDesktop = isDesktop ?? false,
      super(UiStyleSettings(style: initialStyle ?? DesignStyle.flat)) {
    if (initialStyle == null) _load();
  }

  final bool _isDesktop;

  String get _key => _isDesktop ? _windowsKey : _androidKey;

  void _load() {
    try {
      if (!Hive.isBoxOpen(_settingsBox)) return;
      final box = Hive.box(_settingsBox);
      final stored = box.get(_key) ?? box.get(_legacyKey);
      final parsed = UiStyleSettings.fromJson(stored);
      if (!mounted) return;
      state = parsed;
    } catch (e, s) {
      debugPrint('UiStyleNotifier load failed: $e');
      debugPrint('$s');
    }
  }

  Future<void> setStyle(DesignStyle style) async {
    state = state.copyWith(style: style);
    try {
      final box = await Hive.openBox(_settingsBox);
      await box.put(_key, state.style.name);
      // Keep the legacy key in sync so an older build (or a downgrade) still
      // opens in the style the user last chose. The legacy vocabulary is
      // `material`/`miux`, not `flat`/`glass` — writing the new names there
      // would make an older build fall back to its default.
      await box.put(
        _legacyKey,
        state.style == DesignStyle.glass ? 'miuix' : 'material',
      );
    } catch (e, s) {
      debugPrint('UiStyleNotifier save style failed: $e');
      debugPrint('$s');
    }
  }
}

/// Desktop-specific style selection.
///
/// Reads/writes `design_style_windows` through the same notifier shape as the
/// phone provider, so the settings UI is one widget for both platforms.
final desktopDesignStyleProvider =
    StateNotifierProvider<UiStyleNotifier, UiStyleSettings>(
      (ref) => UiStyleNotifier(isDesktop: true),
    );

