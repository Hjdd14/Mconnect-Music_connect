import 'package:flutter/material.dart';

import '../design/components/app_sheet.dart';
import '../../l10n/l10n.dart';
import '../../models/song.dart';

/// Actions a song can offer from its long-press (or overflow) menu.
enum SongAction {
  playNext,
  addToPlaylist,
  download,
  toggleLike,
  copyLink,
  share,
}

/// Shared song action sheet.
///
/// The API is frozen here in Wave 0 so the content pages and the interaction
/// workstream can both call it without waiting for each other. This file owns
/// *presenting* the choices; the interaction workstream owns what each choice
/// does (and its tests), so a caller gets a [SongAction] back and dispatches it.
///
/// ## What the 2026-12-11 redesign changed, and what it did **not**
///
/// The sheet now goes through [showAppSheet], so its plate, top radius, scrim,
/// drag handle and "root navigator" rule come from the shared component instead
/// of this file's own `showModalBottomSheet` call. **The return protocol is
/// untouched**: tapping a row still pops the sheet with the same [SongAction]
/// value, and `isLocal`/`isLiked`/`isDownloaded` still decide the same rows.
/// Callers (`core/share/song_actions.dart`) switch on those six values, so a
/// renamed or re-routed value would be a silent behaviour change.
///
/// ## Why the rows are still [ListTile]s
///
/// A menu row is a *list row* (icon + label, 48 dp, no fill), not a button. Turning
/// the six rows into [AppButton]s would change the sheet from a menu into a
/// button stack — a layout change, which this batch deliberately does not make.
/// The material (plate, rim, radius, handle) is what moves to tokens here.
///
/// `useRootNavigator` note: [showAppSheet] defaults to the root navigator, which
/// is the fix for the v1.3.2 bug where a sheet pushed onto go_router's nested
/// navigator was painted under the bottom navigation capsules.
Future<SongAction?> showSongActionsSheet(
  BuildContext context, {
  required Song song,
  bool isLiked = false,
  bool isDownloaded = false,
  bool isLocal = false,
}) {
  return showAppSheet<SongAction>(
    context: context,
    builder: (sheetContext) {
      // Every song list in the app shows this menu, so its labels live in the
      // shared `common*` group (docs/i18n-migration-plan.md §1.2 rule 3) — later
      // batches only reference them instead of writing the same strings again.
      final l = sheetContext.l10n;
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                song.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(sheetContext).textTheme.titleSmall,
              ),
              subtitle: Text(
                song.artistNames,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Divider(height: 1),
            _ActionTile(
              icon: Icons.playlist_play,
              label: l.commonPlayNext,
              action: SongAction.playNext,
            ),
            if (!isLocal)
              _ActionTile(
                icon: Icons.playlist_add,
                label: l.commonAddToPlaylist,
                action: SongAction.addToPlaylist,
              ),
            if (!isLocal)
              _ActionTile(
                icon: isDownloaded
                    ? Icons.download_done
                    : Icons.download_outlined,
                label: isDownloaded ? l.commonDownloaded : l.commonDownload,
                action: SongAction.download,
                enabled: !isDownloaded,
              ),
            if (!isLocal)
              _ActionTile(
                icon: isLiked ? Icons.favorite : Icons.favorite_border,
                label: isLiked ? l.commonUnlike : l.commonLike,
                action: SongAction.toggleLike,
              ),
            _ActionTile(
              icon: Icons.link,
              label: l.commonCopyLink,
              action: SongAction.copyLink,
            ),
            if (!isLocal)
              _ActionTile(
                icon: Icons.share_outlined,
                // Reuses the existing `share` key (zh/en already translated).
                label: l.share,
                action: SongAction.share,
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.action,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final SongAction action;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      enabled: enabled,
      // Root navigator: the sheet lives on it (see showAppSheet), so the pop has
      // to target the same navigator that pushed it.
      onTap: enabled
          ? () => Navigator.of(context, rootNavigator: true).pop(action)
          : null,
    );
  }
}
