import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/share/song_actions.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/widgets/song_cover.dart';
import '../../../../core/widgets/song_row.dart';
import '../../../../models/song.dart';
import '../../../../models/toplist.dart';
import '../../../download/presentation/widgets/download_button.dart';

/// One chart row: 本期名次 + 涨跌箭头 + 歌曲信息.
///
/// The movement badge is the reason [RankedSong] exists: QQ reports each song's
/// previous position, so the chart is not just an ordered list. Long-press opens
/// the shared song-actions menu (下一首播放 / 添加到歌单 / 下载 / 喜欢 / 复制链接 /
/// 分享) — the same menu the playlist pages use, which previously only existed
/// on one screen.
class RankedSongTile extends ConsumerWidget {
  const RankedSongTile({
    super.key,
    required this.ranked,
    required this.accent,
    required this.onTap,
    this.playlist,
    this.index,
  });

  final RankedSong ranked;
  final Color accent;
  final VoidCallback onTap;

  /// The full chart, for "play from here". Falls back to the single song.
  final List<Song>? playlist;
  final int? index;

  Song get song => ranked.song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 行交给共享 SongRow（边距、点击/长按、标题与副标题字阶、封面占位），
    // 这一行只保留榜单特有的东西：名次块 + 涨跌角标。
    //
    // 名次在左、封面紧随其后。榜单行以前只有那个数字方块，300 首全是
    // "只有名次没有封面"——数据层本来就有封面（网易云 al.picUrl / QQ
    // albummid / 酷狗 trans_param.union_cover），只是这一行没画。名次块和
    // 封面合成一个 leadingCover 传进去，所以 "名次在左" 的次序不变。
    return SongRow(
      song: song,
      leadingCover: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RankBadge(rank: ranked.rank, accent: accent),
          const SizedBox(width: 10),
          _ChartCover(song: song, accent: accent),
        ],
      ),
      // 专辑名单独一行（SongRow 的 secondaryLabel），副标题仍是歌手。
      secondaryLabel: song.album?.name,
      trailing: [
        RankMovementBadge(
          rankChange: ranked.rankChange,
          isNew: ranked.isNew,
          rankValue: ranked.rankValue,
        ),
        const SizedBox(width: 4),
        DownloadButton(song: song, size: 22),
      ],
      onTap: onTap,
      onLongPress: () => showSongActionsMenu(context, ref, song: song),
    );
  }
}

class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.rank, required this.accent});

  final int rank;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isTop = rank <= 3;
    final cs = Theme.of(context).colorScheme;
    return Container(
      // 34 (not 38): the cover needs the room, and 3-digit ranks still fit.
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: isTop
            ? accent.withValues(alpha: 0.16)
            : cs.surfaceContainerHighest,
        borderRadius: AppRadius.xsAll,
      ),
      alignment: Alignment.center,
      child: Text(
        '$rank',
        style: AppText.subtitle.copyWith(
          color: isTop ? accent : cs.onSurfaceVariant,
          fontWeight: isTop ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}

/// 榜单行的封面：46×46、圆角走 AppRadius.xs，固定尺寸保证滚动时不跳动。
///
/// 三平台的封面来源不同（网易云 al.picUrl、QQ albummid、酷狗
/// trans_param.union_cover），所以这里只认 Song.coverUrl；缺图与加载失败都落到
/// SongCover 的 accent@12% 占位 —— 和其它歌曲行是同一份实现，不再各画一套。
class _ChartCover extends StatelessWidget {
  const _ChartCover({required this.song, required this.accent});

  final Song song;
  final Color accent;

  static const double _size = 46;

  @override
  Widget build(BuildContext context) {
    // The key stays on the cover so "rank left, cover right" and the fixed
    // 46×46 box remain assertable (see ranked_song_tile_cover_test.dart).
    return SongCover(
      key: const ValueKey('ranked-song-cover'),
      url: song.coverUrl,
      size: _size,
      radius: AppRadius.xs,
      accent: accent,
    );
  }
}

/// 涨跌箭头: 正数上升（绿）、负数下降（红）、0 持平（横线）、新上榜（新）.
///
/// null movement means the platform did not report a previous position (QQ's
/// score-ordered charts, 网易云/酷狗); a raw rankValue such as 11% is shown
/// instead of inventing an arrow.
class RankMovementBadge extends StatelessWidget {
  const RankMovementBadge({
    super.key,
    required this.rankChange,
    this.isNew,
    this.rankValue,
  });

  final int? rankChange;
  final bool? isNew;
  final String? rankValue;

  /// Up / down colours. Both are fixed brand-ish green/red because a chart
  /// arrow must read the same in either theme (a theme-derived pair flips
  /// meaning between light and dark).
  static const Color _up = Color(0xFF2E9E5B);
  static const Color _down = Color(0xFFD9534F);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (isNew == true) {
      return const _Badge(text: '新', color: _up, background: Color(0x1A2E9E5B));
    }

    final change = rankChange;
    if (change == null) {
      final value = rankValue;
      if (value == null || value.isEmpty || value == '0') {
        return const SizedBox(width: 4);
      }
      return Text(
        value,
        style: AppText.label.copyWith(color: cs.onSurfaceVariant),
      );
    }
    if (change == 0) {
      return Text(
        '—',
        style: AppText.caption.copyWith(color: cs.onSurfaceVariant),
      );
    }

    final up = change > 0;
    final color = up ? _up : _down;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          up ? Icons.arrow_drop_up : Icons.arrow_drop_down,
          color: color,
          size: 20,
        ),
        Text('${change.abs()}', style: AppText.label.copyWith(color: color)),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.text,
    required this.color,
    required this.background,
  });

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadius.xsAll,
      ),
      child: Text(
        text,
        style: AppText.label.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
