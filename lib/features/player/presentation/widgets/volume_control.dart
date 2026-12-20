import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/l10n.dart';
import '../providers/player_provider.dart';

/// The glyph that reflects the current level.
///
/// Mute and "slider dragged to zero" share the crossed-out icon on purpose: from
/// the listener's side they are the same silence, and showing an un-muted icon
/// while nothing is audible is the kind of detail users read as a bug.
IconData volumeIconFor(double volume, bool isMuted) {
  if (isMuted || volume <= 0.001) return Icons.volume_off;
  if (volume < 0.5) return Icons.volume_down;
  return Icons.volume_up;
}

/// The app's one volume control, in the two shapes the chrome needs.
///
/// * [VolumeControl.hover] — a mute button that grows a 96 dp slider while the
///   pointer is over it. Used by the desktop player bar, where a permanently
///   visible slider would eat the seek bar's width.
/// * [VolumeControl.expanded] — the same button with the slider always visible.
///   Used by the desktop now-playing panel and the immersive page, which have
///   vertical room to spare.
///
/// Both write through [PlayerNotifier.setVolume] / [PlayerNotifier.toggleMute],
/// i.e. the notifier owns clamp, persistence and the controller write; this
/// widget never talks to the audio backend.
class VolumeControl extends ConsumerStatefulWidget {
  /// Mute toggle. Also the accessible name of the control.
  static const Key muteButtonKey = Key('volume-control-mute');

  /// The slider itself, so a test can drag it without depending on layout.
  static const Key sliderKey = Key('volume-control-slider');

  /// Whether the slider only appears on hover.
  final bool expandOnHover;

  /// Width of the slider when it is shown.
  final double sliderWidth;

  /// Glyph size of the mute button.
  final double iconSize;

  /// Desktop bar shape: the slider grows on hover.
  const VolumeControl.hover({
    super.key,
    this.sliderWidth = 96,
    this.iconSize = 20,
  }) : expandOnHover = true;

  /// Panel / immersive-page shape: the slider is always visible.
  const VolumeControl.expanded({
    super.key,
    this.sliderWidth = 120,
    this.iconSize = 20,
  }) : expandOnHover = false;

  @override
  ConsumerState<VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends ConsumerState<VolumeControl> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final volume = ref.watch(playerProvider.select((s) => s.volume));
    final isMuted = ref.watch(playerProvider.select((s) => s.isMuted));

    return MouseRegion(
      onEnter: (_) {
        if (!widget.expandOnHover || _hovered) return;
        setState(() => _hovered = true);
      },
      onExit: (_) {
        if (!widget.expandOnHover || !_hovered) return;
        setState(() => _hovered = false);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: VolumeControl.muteButtonKey,
            tooltip: isMuted
                ? context.l10n.playerUnmute
                : context.l10n.playerMute,
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                unawaited(ref.read(playerProvider.notifier).toggleMute()),
            icon: Icon(
              volumeIconFor(volume, isMuted),
              size: widget.iconSize,
              color: isMuted
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (widget.expandOnHover)
            AnimatedSize(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              child: _hovered
                  ? SizedBox(
                      width: widget.sliderWidth,
                      child: _VolumeSlider(volume: volume, isMuted: isMuted),
                    )
                  : const SizedBox.shrink(),
            )
          else
            SizedBox(
              width: widget.sliderWidth,
              child: _VolumeSlider(volume: volume, isMuted: isMuted),
            ),
        ],
      ),
    );
  }
}

/// A compact icon button that opens the volume popup.
///
/// This is the mobile full-screen shape: the transport row already holds five
/// controls, and a 96 dp slider inside it would either squeeze the play button
/// or overflow at 360 dp. The button sits with the secondary controls instead and
/// opens a popup, so nothing in the transport row moves.
class VolumeControlButton extends ConsumerWidget {
  final double iconSize;

  /// Compact density (40 dp plate instead of 48). Used in an app bar that already
  /// carries five other actions: at 360 dp the difference is the whole title.
  final bool compact;

  const VolumeControlButton({
    super.key,
    this.iconSize = 22,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(playerProvider.select((s) => s.volume));
    final isMuted = ref.watch(playerProvider.select((s) => s.isMuted));

    return IconButton(
      key: VolumeControl.muteButtonKey,
      tooltip: context.l10n.playerVolume,
      visualDensity: compact ? VisualDensity.compact : null,
      onPressed: () => unawaited(showVolumeDialog(context)),
      icon: Icon(
        volumeIconFor(volume, isMuted),
        size: iconSize,
        color: isMuted
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Opens the compact volume popup used on narrow layouts.
Future<void> showVolumeDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final l10n = dialogContext.l10n;
      return AlertDialog(
        title: Text(l10n.playerVolume),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        content: Consumer(
          builder: (context, ref, _) {
            final volume = ref.watch(playerProvider.select((s) => s.volume));
            final isMuted = ref.watch(playerProvider.select((s) => s.isMuted));
            return Row(
              children: [
                IconButton(
                  tooltip: isMuted ? l10n.playerUnmute : l10n.playerMute,
                  onPressed: () =>
                      unawaited(ref.read(playerProvider.notifier).toggleMute()),
                  icon: Icon(volumeIconFor(volume, isMuted)),
                ),
                Expanded(
                  child: _VolumeSlider(volume: volume, isMuted: isMuted),
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(MaterialLocalizations.of(dialogContext).okButtonLabel),
          ),
        ],
      );
    },
  );
}

/// The slider shared by all three shapes.
///
/// While muted it reads 0 and any drag instantly un-mutes, because
/// [PlayerNotifier.setVolume] clears the mute flag: a drag is an explicit "this
/// is how loud I want it", and leaving the mute on would make the slider a no-op.
class _VolumeSlider extends ConsumerWidget {
  final double volume;
  final bool isMuted;

  const _VolumeSlider({required this.volume, required this.isMuted});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 2,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      ),
      child: Slider(
        key: VolumeControl.sliderKey,
        value: isMuted ? 0 : volume.clamp(0.0, 1.0),
        onChanged: (next) =>
            unawaited(ref.read(playerProvider.notifier).setVolume(next)),
      ),
    );
  }
}
