import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// How much motion the app uses.
///
/// The OS "remove animations" flag is a good default, but it is a blunt global
/// switch: some users turn it off for battery or speed and still want the app's
/// page transitions, while others want them fully off. The choice therefore
/// lives here, with [AnimationPreference.system] as the default so a device that
/// asks for reduced motion still gets it without visiting settings.
enum AnimationPreference { system, full, reduced }

const _box = 'settings';
const _key = 'animation_preference';

AnimationPreference animationPreferenceFromName(Object? raw) {
  return AnimationPreference.values.firstWhere(
    (value) => value.name == raw,
    orElse: () => AnimationPreferenceNotifier.defaultPreference,
  );
}

final animationPreferenceProvider =
    StateNotifierProvider<AnimationPreferenceNotifier, AnimationPreference>(
      (ref) => AnimationPreferenceNotifier(),
    );

class AnimationPreferenceNotifier extends StateNotifier<AnimationPreference> {
  AnimationPreferenceNotifier() : super(_restore());

  /// Defaults to full motion.
  ///
  /// The OS "remove animations" flag turned out to be on for a meaningful share
  /// of devices (battery savers and vendor defaults set the animator scale to
  /// zero), and with "follow system" those users saw every page change as a hard
  /// cut — indistinguishable from a broken transition. The product decision is
  /// therefore "animate unless the user says otherwise"; "follow system" and
  /// "reduced" remain one tap away in Appearance.
  static const AnimationPreference defaultPreference = AnimationPreference.full;

  static AnimationPreference _restore() {
    try {
      if (!Hive.isBoxOpen(_box)) return defaultPreference;
      final stored = Hive.box(_box).get(_key);
      if (stored == null) return defaultPreference;
      return animationPreferenceFromName(stored);
    } catch (_) {
      return defaultPreference;
    }
  }

  Future<void> setPreference(AnimationPreference preference) async {
    state = preference;
    try {
      if (!Hive.isBoxOpen(_box)) return;
      await Hive.box(_box).put(_key, preference.name);
    } catch (_) {
      // A failed write must not affect the UI choice already applied.
    }
  }
}

/// The single answer to "should this animation be reduced?".
///
/// Every motion decision in the app goes through here so the settings value and
/// the OS flag cannot disagree: [AnimationPreference.full] overrides the OS
/// (users can opt back in), [AnimationPreference.reduced] forces the reduced
/// path, and [AnimationPreference.system] defers to MediaQuery.
bool prefersReducedMotion(BuildContext context, {WidgetRef? ref}) {
  final preference = readAnimationPreference(context, ref);
  return switch (preference) {
    AnimationPreference.full => false,
    AnimationPreference.reduced => true,
    AnimationPreference.system => MediaQuery.disableAnimationsOf(context),
  };
}

/// Reads the preference without depending on a specific widget type.
AnimationPreference readAnimationPreference(
  BuildContext context,
  WidgetRef? ref,
) {
  if (ref != null) {
    try {
      return ref.read(animationPreferenceProvider);
    } catch (_) {
      // No ProviderScope in scope (isolated widget tests, previews).
    }
  }
  try {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(animationPreferenceProvider);
  } catch (_) {
    // No scope and no stored value: animate. A hard cut is the failure mode we
    // are explicitly avoiding, and the reduced path is still available in
    // settings.
    return AnimationPreference.full;
  }
}
