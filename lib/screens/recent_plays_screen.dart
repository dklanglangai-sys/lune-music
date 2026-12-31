import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/player_controller.dart';
import '../services/stats_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/track_actions.dart';
import '../widgets/track_row.dart' show EqBars;
import 'now_playing_screen.dart';

/// Detailed "最近播放" page: summary card, numbered timeline list with relative
/// time and per-track actions, plus the closing quote bar. Shared by the home
/// "更多" entry, 我的 → 最近播放 and 设置 → 最近播放.
class RecentPlaysScreen extends StatelessWidget {
  const RecentPlaysScreen({super.key});

  Future<void> _clearAll(BuildContext context, int count) async {
    final ok = await showConfirmDialog(
      context,
      title: '清空最近播放？',
      message: '将清除最近听过的 $count 首歌曲记录，曲库和歌单不受影响。',
      confirmLabel: '清空',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await context.read<ListeningStatsController>().clearRecent();
    if (context.mounted) {
      showLuneSnack(context, '已清空最近播放记录', success: true, icon: Icons.delete_sweep_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = context.watch<ListeningStatsController>();
    final currentId = context.select<PlayerController, String?>((p) => p.current?.id);
    final playing = context.select<PlayerController, bool>((p) => p.isPlaying);
    final padding = pagePadding(context);
    final dark = AppColors.isDark;

    // Same song may appear once per day in history; the page lists each song
    // once using its most recent play time.
    final seen = <String>{};
    final entries = <RecentPlay>[];
    for (final e in stats.recentPlays) {
      if (!seen.add(e.track.id)) continue;
      entries.add(e);
    }
    final total = entries.fold<Duration>(Duration.zero, (sum, e) => sum + (e.track.duration ?? Duration.zero));

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? [AppColors.bg, AppColors.bg, AppColors.bg]
                : [const Color(0xFFF1ECFF), const Color(0xFFF8F6FF), AppColors.bg],
            stops: const [0.0, 0.42, 1.0],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: padding,
            child: PageBody(
              maxWidth: 780,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _header(context, entries.length),
                  const SizedBox(height: 18),
                  _summaryCard(context, entries.length, total),
                  const SizedBox(height: 16),
                  if (entries.isEmpty)
                    SoftCard(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
                      radius: 22,
                      child: Row(
                        children: [
                          Icon(Icons.history_rounded, size: 22, color: AppColors.faint),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '还没有最近播放记录，去首页挑一首歌开始聆听吧。',
                              style: AppText.caption.copyWith(fontSize: 12.5, height: 1.45),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...List.generate(entries.length, (i) {
                      return _row(context, entries[i], i, currentId: currentId, playing: playing);
                    }),
                  const SizedBox(height: 12),
                  _quoteBar(context),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, int count) {
    return Row(
      children: [
        IconCircleButton(
          icon: Icons.arrow_back_rounded,
          size: 44,
          iconSize: 22,
          background: AppColors.surface,
          tooltip: '返回',
          onTap: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('最近播放', style: AppText.h1.copyWith(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
              const SizedBox(height: 2),
              Text('记录你最近听过的歌曲', style: AppText.caption.copyWith(fontSize: 12.5)),
            ],
          ),
        ),
        IconCircleButton(
          icon: Icons.delete_outline_rounded,
          size: 44,
          iconSize: 22,
          background: AppColors.surface,
          tooltip: '清空最近播放',
          onTap: count == 0 ? null : () => _clearAll(context, count),
        ),
      ],
    );
  }

  Widget _summaryCard(BuildContext context, int count, Duration total) {
    final dark = AppColors.isDark;
    final accent = AppColors.accent;
    final warm = AppColors.accentWarm;
    final titleColor = dark ? Colors.white : const Color(0xFF2A2350);
    final subColor = dark ? Colors.white.withOpacity(0.68) : const Color(0xFF5A5180);
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        height: 96,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [Color.lerp(accent, const Color(0xFF14131D), 0.62)!, Color.lerp(warm, const Color(0xFF0F1018), 0.70)!]
                : [const Color(0xFFE9E0FF), const Color(0xFFD7C8FB)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -6,
              top: -26,
              child: _VinylDisc(size: 148, dark: dark),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 96, 0),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(dark ? 0.10 : 0.55),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(Icons.graphic_eq_rounded, size: 22, color: dark ? accent : const Color(0xFF7A5DD6)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '最近播放 · $count 首',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: titleColor, letterSpacing: -0.2),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '累计播放 ${formatDurationLong(total)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: subColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, RecentPlay entry, int index, {required String? currentId, required bool playing}) {
    final track = entry.track;
    final dark = AppColors.isDark;
    final isCurrent = currentId == track.id;
    final accent = AppColors.accent;
    final highlightText = dark ? const Color(0xFFA9C9F5) : AppColors.accentDeep;
    final player = context.read<PlayerController>();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: ScaleTap(
        onTap: () => _openTrack(context, player, track),
        pressedScale: 0.985,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(8, 9, 2, 9),
          decoration: BoxDecoration(
            gradient: isCurrent
                ? LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      accent.withOpacity(dark ? 0.24 : 0.13),
                      AppColors.accentWarm.withOpacity(dark ? 0.12 : 0.04),
                    ],
                  )
                : null,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: isCurrent ? accent.withOpacity(0.28) : Colors.transparent),
            boxShadow: isCurrent
                ? [BoxShadow(color: accent.withOpacity(dark ? 0.16 : 0.12), blurRadius: 18, spreadRadius: -4, offset: const Offset(0, 6))]
                : null,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: Center(
                  child: isCurrent
                      ? EqBars(color: playing ? highlightText : accent, size: 18)
                      : Text(
                          '${index + 1}'.padLeft(2, '0'),
                          style: AppText.caption.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.faint,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 6),
              CoverArt(track: track, size: 54, radius: 16, shadow: true),
              const SizedBox(width: 12),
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
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: isCurrent ? highlightText : AppColors.ink,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (!track.isLocal) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: isCurrent ? highlightText.withOpacity(0.8) : accent.withOpacity(0.55)),
                            ),
                            child: Text(
                              'HQ',
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                                color: isCurrent ? highlightText : accent,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.displayArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(fontSize: 12.5, height: 1.25, color: AppColors.sub),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatRecentPlayedAt(entry.playedAtMs),
                style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.faint),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showTrackActions(context, track),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.more_vert_rounded, size: 20, color: AppColors.sub),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tapping a history row always opens the player page and starts playback,
  /// even for songs that failed previously (or were blacklisted): the tap is
  /// an explicit choice, and the current track is set synchronously so the
  /// player page never opens on an empty/black screen.
  void _openTrack(BuildContext context, PlayerController player, Track track) {
    unawaited(player.playTrackKeepQueue(track, ignoreBlacklist: true));
    openNowPlaying(context);
  }

  Widget _quoteBar(BuildContext context) {
    final accent = AppColors.accent;
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [accent.withOpacity(0.13), accent.withOpacity(0.03)],
        ),
        border: Border.all(color: accent.withOpacity(0.12)),
      ),
      child: Row(
        children: [
          Icon(Icons.music_note_rounded, size: 22, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '“音乐，记录每一个动人的瞬间”',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
            ),
          ),
          Icon(Icons.waves_rounded, size: 22, color: accent.withOpacity(0.35)),
        ],
      ),
    );
  }
}

class _VinylDisc extends StatelessWidget {
  final double size;
  final bool dark;
  const _VinylDisc({required this.size, required this.dark});

  @override
  Widget build(BuildContext context) {
    final ring = Colors.white.withOpacity(dark ? 0.16 : 0.55);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withOpacity(dark ? 0.20 : 0.72),
                  Colors.white.withOpacity(dark ? 0.05 : 0.28),
                ],
              ),
              border: Border.all(color: ring, width: 1.2),
            ),
          ),
          Container(
            width: size * 0.72,
            height: size * 0.72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(dark ? 0.06 : 0.22),
              border: Border.all(color: ring, width: 1),
            ),
          ),
          Container(
            width: size * 0.46,
            height: size * 0.46,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(dark ? 0.12 : 0.42)),
          ),
          Container(
            width: size * 0.12,
            height: size * 0.12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dark ? Colors.white.withOpacity(0.35) : Colors.white.withOpacity(0.9),
            ),
          ),
          Positioned(
            right: size * 0.04,
            bottom: size * 0.20,
            child: Transform.rotate(
              angle: -0.72,
              child: Container(
                width: size * 0.42,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(dark ? 0.25 : 0.7),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
