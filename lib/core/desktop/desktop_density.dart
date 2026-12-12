import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// How much breathing room the desktop pages get.
///
/// Three levels instead of a slider: each one maps to a concrete padding
/// multiplier, so a page cannot drift into a fourth unofficial density.
enum DesktopDensity { compact, standard, comfortable }

extension DesktopDensityX on DesktopDensity {
  double get factor => switch (this) {
    DesktopDensity.compact => 0.75,
    DesktopDensity.standard => 1.0,
    DesktopDensity.comfortable => 1.25,
  };
}

const _box = 'settings';
const _key = 'desktop_density';
const _widthKey = 'desktop_panel_width';

@immutable
class DesktopDensitySettings {
  final DesktopDensity density;
  final double panelWidth;

  const DesktopDensitySettings({
    this.density = DesktopDensity.standard,
    this.panelWidth = 340,
  });

  DesktopDensitySettings copyWith({
    DesktopDensity? density,
    double? panelWidth,
  }) {
    return DesktopDensitySettings(
      density: density ?? this.density,
      panelWidth: panelWidth ?? this.panelWidth,
    );
  }

  static const double minPanelWidth = 280;
  static const double maxPanelWidth = 480;

  factory DesktopDensitySettings.fromJson(Object? density, Object? width) {
    final parsed = DesktopDensity.values.firstWhere(
      (value) => value.name == density,
      orElse: () => DesktopDensity.standard,
    );
    final panel = width is num
        ? width.toDouble().clamp(minPanelWidth, maxPanelWidth)
        : 340.0;
    return DesktopDensitySettings(density: parsed, panelWidth: panel);
  }
}

final desktopDensityProvider =
    StateNotifierProvider<DesktopDensityNotifier, DesktopDensitySettings>(
      (ref) => DesktopDensityNotifier(),
    );

class DesktopDensityNotifier extends StateNotifier<DesktopDensitySettings> {
  DesktopDensityNotifier() : super(_restore()) {
    // Nothing else to do: the synchronous restore above is what a first frame
    // needs; writes are fire-and-forget.
  }

  static DesktopDensitySettings _restore() {
    try {
      if (!Hive.isBoxOpen(_box)) return const DesktopDensitySettings();
      final box = Hive.box(_box);
      return DesktopDensitySettings.fromJson(
        box.get(_key),
        box.get(_widthKey),
      );
    } catch (e) {
      debugPrint('DesktopDensityNotifier restore failed: $e');
      return const DesktopDensitySettings();
    }
  }

  Future<void> setDensity(DesktopDensity density) async {
    state = state.copyWith(density: density);
    await _persist();
  }

  Future<void> setPanelWidth(double width) async {
    final clamped = width.clamp(
      DesktopDensitySettings.minPanelWidth,
      DesktopDensitySettings.maxPanelWidth,
    );
    state = state.copyWith(panelWidth: clamped);
    await _persist();
  }

  Future<void> _persist() async {
    try {
      // `main.dart` opens the settings box before the app is built. When it is
      // not open (unit tests, early startup) there is nowhere to write and
      // opening it here would schedule Hive's write timers on whatever clock the
      // caller is on — in a widget test that clock is fake and the await never
      // completes. Skipping is the same policy the other settings providers use
      // for reads.
      if (!Hive.isBoxOpen(_box)) return;
      final box = Hive.box(_box);
      await box.put(_key, state.density.name);
      await box.put(_widthKey, state.panelWidth);
    } catch (e) {
      debugPrint('DesktopDensityNotifier save failed: $e');
    }
  }
}
