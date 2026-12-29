import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'cover_art.dart';
import 'track_actions.dart';

class TrackRow extends StatelessWidget {
  final Track track;
  final int? index;
  final bool showIndex;
  final bool showCover;
  final bool showAlbum;
  final bool dense;
  final String? playlistId;
  final Widget? trailing;
  final Widget? action;
  final VoidCallback? onTapOverride;
  final bool selectionMode;
  final bool selected;

  const TrackRow({
    super.key,
    required this.track,
    this.index,
    this.showIndex = false,
    this.showCover = true,
    this.showAlbum = true,
    this.dense = false,
    this.playlistId,
    this.trailing,
    this.action,
    this.onTapOverride,
    this.selectionMode = false,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final isFav = context.select<LibraryController, bool>((l) => l.isFavorite(track.id));
    final playback = context.select<PlayerController, ({String? id, bool playing, bool loading})>(
      (p) => (
        id: p.current?.id,
        playing: p.isPlaying,
        loading: p.isLoading && p.current?.id == track.id,
      ),
    );
    final isCurrent = playback.id == track.id;

    void handleTap() {
      if (onTapOverride != null) {
        onTapOverride!();
        return;
      }
      // Tapping a row plays that song without replacing the user's queue.
      // Replacing the whole queue is an explicit action ("使用此歌单" / "播放全部").
      unawaited(player.playTrackKeepQueue(track));
    }

    return ScaleTap(
      onTap: handleTap,
      onLongPress: () {
        if (!selectionMode) showTrackActions(context, track, playlistId: playlistId);
      },
      pressedScale: 0.992,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 7 : 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accentSoft.withOpacity(0.85)
              : (isCurrent ? AppColors.accentSoft.withOpacity(0.55) : Colors.transparent),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            if (selectionMode) ...[
              SizedBox(
                width: 28,
                child: Center(
                  child: Icon(
                    selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: selected ? AppColors.accent : AppColors.faint,
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ] else if (showIndex) ...[
              SizedBox(
                width: 28,
                child: Center(
                  child: isCurrent
                      ? (playback.playing
                          ? EqBars(color: AppColors.accent)
                          : Icon(Icons.play_arrow_rounded, size: 18, color: AppColors.accent))
                      : Text(
                          '${(index ?? 0) + 1}'.padLeft(2, '0'),
                          style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.faint),
                        ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (showCover) ...[
              Stack(
                children: [
                  CoverArt(track: track, size: dense ? 42 : 46, radius: 11),
                  if (isCurrent)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(playback.loading ? 0.35 : 0.18),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: playback.loading
                            ? const Center(
                                child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                ),
                              )
                            : Icon(
                                playback.playing ? Icons.graphic_eq_rounded : Icons.pause_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: isCurrent ? AppColors.accentDeep : AppColors.ink,
                          ),
                        ),
                      ),
                      if (isFav) ...[
                        const SizedBox(width: 5),
                        Icon(Icons.favorite_rounded, size: 12, color: AppColors.accent),
                      ],
                      if (!track.isLocal) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: AppColors.purpleSoft,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            track.sourceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.purple),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  LayoutBuilder(builder: (context, constraints) {
                    final withAlbum = showAlbum && constraints.maxWidth > 300 && track.album.isNotEmpty;
                    return Text(
                      withAlbum
                          ? '${track.displayArtist}  ·  ${track.displayAlbum}'
                          : track.displayArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(color: AppColors.sub),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatDuration(track.duration),
              style: AppText.caption.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            const SizedBox(width: 2),
            if (action != null) ...[
              action!,
              const SizedBox(width: 2),
            ],
            if (selectionMode)
              const SizedBox(width: 32)
            else
              trailing ??
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showTrackActions(context, track, playlistId: playlistId),
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.more_horiz_rounded, size: 20, color: AppColors.faint),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

/// Wraps rows in a white rounded card with hairline dividers on wide screens.
class TrackListCard extends StatelessWidget {
  final List<Track> tracks;
  final bool showIndex;
  final String? playlistId;
  final bool showAlbum;
  final EdgeInsetsGeometry padding;
  final Widget? Function(Track track)? actionBuilder;
  final bool selectionMode;
  final Set<String> selectedIds;
  final ValueChanged<String>? onToggleSelection;
  final VoidCallback? onToggleAllSelection;

  const TrackListCard({
    super.key,
    required this.tracks,
    this.showIndex = false,
    this.playlistId,
    this.showAlbum = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    this.actionBuilder,
    this.selectionMode = false,
    this.selectedIds = const {},
    this.onToggleSelection,
    this.onToggleAllSelection,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final card = width >= 700;
    final allSelected = tracks.isNotEmpty && tracks.every((t) => selectedIds.contains(t.id));
    final list = Column(
      children: [
        if (selectionMode)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
            child: Row(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onToggleAllSelection,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(allSelected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: AppColors.accent),
                      const SizedBox(width: 8),
                      Text(allSelected ? '取消全选' : '全选（${tracks.length} 首）', style: AppText.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
                    ],
                  ),
                ),
                const Spacer(),
                Text('已选 ${selectedIds.length} 首', style: AppText.caption.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        for (var i = 0; i < tracks.length; i++) ...[
          TrackRow(
            track: tracks[i],
            index: i,
            showIndex: showIndex,
            playlistId: selectionMode ? null : playlistId,
            showAlbum: showAlbum,
            action: selectionMode ? null : actionBuilder?.call(tracks[i]),
            selectionMode: selectionMode,
            selected: selectedIds.contains(tracks[i].id),
            onTapOverride: selectionMode ? () => onToggleSelection?.call(tracks[i].id) : null,
          ),
          if (i < tracks.length - 1 && card)
            Padding(
              padding: EdgeInsets.only(left: 68),
              child: Divider(height: 1, color: AppColors.lineSoft),
            ),
        ],
      ],
    );
    if (!card) return Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: list);
    return SoftCard(
      padding: padding,
      radius: 22,
      shadow: AppShadows.soft,
      child: list,
    );
  }
}

class EqBars extends StatefulWidget {
  final Color color;
  final double size;
  const EqBars({super.key, required this.color, this.size = 16});
  @override
  State<EqBars> createState() => EqBarsState();
}

class EqBarsState extends State<EqBars> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(0.4 + 0.5 * t, s),
              SizedBox(width: 1.5),
              _bar(0.9 - 0.45 * t, s),
              SizedBox(width: 1.5),
              _bar(0.5 + 0.4 * (1 - t), s),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(double factor, double s) => Container(
        width: (s * 0.16).clamp(2.0, 3.0),
        height: (s * 0.25) + (s * 0.66) * factor.clamp(0.0, 1.0),
        decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(2)),
      );
}
