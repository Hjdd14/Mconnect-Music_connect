import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design/components/app_badge.dart';
import '../../../../core/design/components/app_sheet.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../models/audio_quality.dart';
import '../providers/player_provider.dart';
import '../providers/quality_provider.dart';

/// Bottom sheet for selecting audio quality.
///
/// ## Material (2026-12-11 redesign)
///
/// The plate, scrim, top radius and drag handle are [showAppSheet]'s; this file
/// used to hand-roll all four (a 16 dp radius, an `outlineVariant` handle and the
/// Material default scrim). The list rows stay [ListTile]s — a chooser row is a
/// row, and replacing it with a button would move every option 8 dp and change
/// how the sheet reads. The "Hi-Fi" marker is now [AppBadge], so its capsule,
/// colour role and 11 dp label come from the component instead of a local
/// `Container` with a 4 dp radius.
///
/// **Selection protocol is unchanged**: tapping a row pops the sheet first, then
/// calls `switchQuality` on the next frame — the order matters, because
/// `switchQuality` can rebuild this sheet's provider tree while it is closing.
void showQualitySheet(BuildContext context) {
  unawaited(
    showAppSheet<void>(
      context: context,
      builder: (_) => const QualityBottomSheet(),
    ),
  );
}

class QualityBottomSheet extends ConsumerWidget {
  const QualityBottomSheet({super.key});

  String _bitrateLabel(AudioQuality q) {
    if (q.isLossless) return '无损';
    final kbps = q.bitrate ~/ 1000;
    return '${kbps}kbps';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final currentQuality = ref.watch(
      playerProvider.select((s) => s.currentQuality),
    );
    final song = ref.watch(playerProvider.select((s) => s.currentSong));
    final qualitiesAsync = ref.watch(availableQualitiesProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Title
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text('音质选择', style: AppText.section)),
              if (song != null)
                Flexible(
                  child: Text(
                    song.name,
                    style: AppText.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        // Quality list
        qualitiesAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          error: (_, _) => Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '加载失败',
              style: AppText.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          data: (qualities) {
            if (qualities.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '暂无可用音质',
                  style: AppText.body.copyWith(color: scheme.onSurfaceVariant),
                ),
              );
            }

            final highestLevel = qualities
                .map((q) => q.level)
                .reduce((a, b) => a.index >= b.index ? a : b);

            return ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: qualities.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final q = qualities[index];
                final isSelected = q.level == currentQuality;

                return ListTile(
                  leading: Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: isSelected ? scheme.primary : scheme.outline,
                    size: 20,
                  ),
                  title: Text(
                    song == null
                        ? q.level.displayName
                        : q.level.displayNameFor(song.platform),
                    style: TextStyle(
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: isSelected ? scheme.primary : null,
                    ),
                  ),
                  subtitle: Text(
                    '${_bitrateLabel(q)} · ${q.format.toUpperCase()}',
                    style: AppText.caption.copyWith(
                      color: isSelected
                          ? scheme.primary.withValues(alpha: 0.7)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: q.isLossless
                      ? const AppBadge(
                          label: 'Hi-Fi',
                          tone: AppBadgeTone.accent,
                        )
                      : null,
                  onTap: () {
                    final playerNotifier = ref.read(playerProvider.notifier);
                    Navigator.pop(context);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      playerNotifier.switchQuality(
                        q.level,
                        preferHighest: q.level == highestLevel,
                      );
                    });
                  },
                );
              },
            );
          },
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
