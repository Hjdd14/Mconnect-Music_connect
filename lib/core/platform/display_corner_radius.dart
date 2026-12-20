import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const MethodChannel _displayChannel = MethodChannel(
  'com.mconnect.mconnect/display',
);

/// Physical screen corner radius in logical pixels, or null when the platform
/// cannot report it (Android < 12, non-Android, or no rounded corners).
///
/// Only Android knows this through `WindowInsets.getRoundedCorner`. The full
/// screen player uses it to shape its liquid-glass rim so the highlight follows
/// the physical display edge instead of being clipped by it.
Future<double?> readDisplayCornerRadius() async {
  if (!Platform.isAndroid) return null;
  try {
    final value = await _displayChannel.invokeMethod<num>(
      'getRoundedCornerRadius',
    );
    final radius = value?.toDouble();
    if (radius == null || !radius.isFinite || radius <= 0 || radius > 200) {
      return null;
    }
    return radius;
  } on MissingPluginException {
    return null;
  } catch (_) {
    return null;
  }
}

/// Cached for the app session: the physical corner radius does not change
/// while the device is held in portrait and the player page mounts often.
final displayCornerRadiusProvider = FutureProvider<double?>(
  (ref) => readDisplayCornerRadius(),
);
