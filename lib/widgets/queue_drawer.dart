import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app.dart';
import '../models/track.dart';
import '../screens/now_playing_screen.dart';
import '../screens/blacklist_screen.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'mini_player.dart';
import 'play_mode_menu.dart';
import 'cover_art.dart';
import 'track_removal.dart';
import 'track_row.dart' show EqBars;

/// Opens the play queue as a panel sliding in from the left edge. Keeps the
/// current playback context visible while you browse, jump to any song, or
/// remove songs from the queue.
Future<void> openQueueDrawer(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭播放队列',
    barrierColor: Colors.black.withOpacity(0.36),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (ctx, _, __) => const _QueueDrawerPanel(),
    transitionBuilder: (ctx, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return Align(
        alignment: Alignment.centerLeft,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(-1, 0), end: Offset.zero).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _QueueDrawerPanel extends StatefulWidget {
  const _QueueDrawerPanel();

  @override
  State<_QueueDrawerPanel> createState() => _QueueDrawerPanelState();
}

class _QueueDrawerPanelState extends State<_QueueDrawerPanel> {
  static const double _rowExtent = 76;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final player = context.read<PlayerController>();
      final index = player.currentIndex;
      if (index > 1) {
        _scrollController.jumpTo(((index - 1) * _rowExtent).clamp(0, _scrollController.position.maxScrollExtent));
      }
    });
  }

  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _showTrackMenu(BuildContext context, Track track, int index, {required bool isCurrent}) async {
    final player = context.read<PlayerController>();
    final queue = player.queue;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.32),
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (ctx) {
        Widget item(IconData icon, String label, VoidCallback onTap, {Color? color, String? subtitle}) {
          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              Navigator.of(ctx).pop();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: (color ?? AppColors.ink).withOpacity(0.07), borderRadius: BorderRadius.circular(10)),
                    child: Icon(icon, size: 19, color: color ?? AppColors.inkSoft),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: AppText.body.copyWith(color: color ?? AppColors.ink, fontWeight: FontWeight.w600)),
                        if (subtitle != null) ...[
                          const SizedBox(height: 1),
                          Text(subtitle, style: AppText.caption.copyWith(fontSize: 11.5, height: 1.35)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 38, height: 4, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                    child: Row(
                      children: [
                        CoverArt(track: track, size: 48, radius: 12),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.h3),
                              const SizedBox(height: 2),
                              Text('${track.displayArtist} · ${isCurrent ? '正在播放' : track.sourceLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: AppColors.lineSoft),
                  const SizedBox(height: 6),
                  item(Icons.play_arrow_rounded, '播放这首歌', () => player.playTrack(track, queue: queue, index: index)),
                  if (!isCurrent)
                    item(Icons.queue_play_next_rounded, '下一首播放', () async {
                      final moved = await player.playNextInQueue(track);
                      if (context.mounted) showLuneSnack(context, moved ? '已移到下一首播放' : '这首歌在黑名单中，未加入队列');
                    }),
                  item(Icons.remove_circle_outline_rounded, '从播放队列移除', () => player.removeFromQueue(index)),
                  item(
                    Icons.block_rounded,
                    '移入黑名单',
                    () => blacklistTrackFlow(context, track),
                    subtitle: '以后不再加入这首歌，文件保留',
                  ),
                  item(
                    Icons.delete_forever_rounded,
                    track.isLocal ? '彻底移除（删除本地文件）' : '彻底移除',
                    () => removeTrackPermanentlyFlow(context, track),
                    color: AppColors.danger,
                    subtitle: track.isLocal ? '从曲库、歌单、队列移除并删除文件' : '从收藏、歌单、队列移除记录',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmClear(BuildContext context, int count) async {
    final ok = await showConfirmDialog(
      context,
      title: '清空播放队列？',
      message: '将停止播放并清空队列中的 $count 首歌曲。曲库和歌单不受影响。',
      confirmLabel: '清空',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<PlayerController>().clearQueue();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    // Rebuild only when the queue / playback state actually changes, never on
    // per-second position ticks.
    // Include the playback mode so the mode bar and header icon stay in sync
    // the instant the user switches between sequential / repeat / shuffle.
    context.select<PlayerController, String>(
      (p) => '${p.queue.length}|${p.currentIndex}|${p.current?.id}|${p.isPlaying}|${p.isLoading}|${p.repeat.name}|${p.shuffle}',
    );
    final player = context.read<PlayerController>();
    final library = context.watch<LibraryController>();
    final queue = player.queue;
    final currentIndex = player.currentIndex;
    final current = player.current;
    final total = queue.fold<Duration>(Duration.zero, (sum, t) => sum + (t.duration ?? Duration.zero));
    final dark = AppColors.isDark;

    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(top: topInset + 4),
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: BoxDecoration(
              color: dark ? AppColors.surface : const Color(0xFFFBFAFF),
              gradient: dark
                  ? null
                  : const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFEDE6FF), Color(0xFFF7F4FF), Color(0xFFFFFFFF), Color(0xFFFDFCFF)],
                      stops: [0.0, 0.26, 0.72, 1.0],
                    ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              boxShadow: AppShadows.floating,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                // --------------------------------------------------- Handle
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: dark ? const Color(0x33FFFFFF) : const Color(0xFFD3CFE6),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // --------------------------------------------------- Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
                  child: Row(
                    children: [
                      Icon(Icons.graphic_eq_rounded, size: 28, color: AppColors.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('播放队列', style: AppText.h2.copyWith(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
                            const SizedBox(height: 2),
                            Text(
                              queue.isEmpty
                                  ? '队列为空'
                                  : (currentIndex >= 0 && currentIndex < queue.length
                                      ? '当前播放 ${currentIndex + 1} / ${queue.length} 首 · 约 ${formatDurationLong(total)}'
                                      : '共 ${queue.length} 首 · 约 ${formatDurationLong(total)}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption.copyWith(fontSize: 12, color: AppColors.sub),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: dark ? AppColors.fill : Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: dark
                              ? null
                              : const [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 3))],
                        ),
                        child: PlayModeMenu(size: 40, background: Colors.transparent, foreground: player.shuffle || player.repeat != RepeatMode.off ? AppColors.accent : AppColors.inkSoft),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: dark ? AppColors.fill : Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: dark
                              ? null
                              : const [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 3))],
                        ),
                        child: IconCircleButton(
                          icon: Icons.close_rounded,
                          size: 40,
                          iconSize: 20,
                          background: Colors.transparent,
                          foreground: AppColors.inkSoft,
                          tooltip: '关闭',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                    ],
                  ),
                ),
                // ------------------------------------------- Play mode bar
                if (queue.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: dark ? AppColors.surfaceAlt : Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.line.withOpacity(0.6)),
                        boxShadow: dark
                            ? null
                            : const [BoxShadow(color: Color(0x0D171923), blurRadius: 14, offset: Offset(0, 4))],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _QueueModeOption(
                              icon: Icons.play_arrow_rounded,
                              label: '顺序播放',
                              selected: !player.shuffle && player.repeat == RepeatMode.off,
                              onTap: () => player.setPlayMode(repeat: RepeatMode.off, shuffle: false),
                            ),
                          ),
                          Expanded(
                            child: _QueueModeOption(
                              icon: Icons.repeat_rounded,
                              label: '列表循环',
                              selected: !player.shuffle && player.repeat == RepeatMode.all,
                              onTap: () => player.setPlayMode(repeat: RepeatMode.all, shuffle: false),
                            ),
                          ),
                          Expanded(
                            child: _QueueModeOption(
                              icon: Icons.repeat_one_rounded,
                              label: '单曲循环',
                              selected: !player.shuffle && player.repeat == RepeatMode.one,
                              onTap: () => player.setPlayMode(repeat: RepeatMode.one, shuffle: false),
                            ),
                          ),
                          Expanded(
                            child: _QueueModeOption(
                              icon: Icons.shuffle_rounded,
                              label: '随机播放',
                              selected: player.shuffle,
                              onTap: () => player.setPlayMode(repeat: RepeatMode.off, shuffle: true),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                // ----------------------------------------------------- Queue
                Expanded(
                  child: queue.isEmpty
                      ? EmptyState(
                          icon: Icons.queue_music_rounded,
                          title: '播放队列是空的',
                          message: '从曲库、搜索或歌单里播放任意歌曲，它就会出现在这里。',
                          action: SecondaryButton(label: '关闭', height: 38, onTap: () => Navigator.of(context).maybePop()),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                          itemExtent: _rowExtent,
                          itemCount: queue.length,
                          itemBuilder: (context, index) {
                            final track = queue[index];
                            final isCurrent = index == currentIndex;
                            return _QueueTile(
                              track: track,
                              index: index,
                              current: isCurrent,
                              playing: isCurrent && player.isPlaying,
                              loading: isCurrent && player.isLoading,
                              onTap: () {
                                lightHaptic();
                                player.playTrack(track, queue: queue, index: index);
                              },
                              onMore: () => _showTrackMenu(context, track, index, isCurrent: isCurrent),
                            );
                          },
                        ),
                ),
                // ------------------------------------------- Bottom actions
                if (queue.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: _QueueBottomAction(
                            icon: Icons.block_rounded,
                            label: library.blacklist.isEmpty ? '黑名单' : '黑名单 · ${library.blacklist.length}',
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(builder: (_) => const BlacklistScreen()),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _QueueBottomAction(
                            icon: Icons.delete_outline_rounded,
                            label: '清空队列',
                            onTap: () => _confirmClear(context, queue.length),
                          ),
                        ),
                      ],
                    ),
                  ),
                // ----------------------------------------------- Mini player
                if (current != null && queue.isNotEmpty)
                  SafeArea(
                    top: false,
                    child: MiniPlayer(
                      onOpen: () {
                        final rootCtx = LuneApp.rootKey.currentContext;
                        Navigator.of(context).maybePop();
                        if (rootCtx != null) openNowPlaying(rootCtx);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueModeOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _QueueModeOption({required this.icon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent;
    final fg = selected ? accent : AppColors.sub;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: ScaleTap(
      onTap: onTap,
      pressedScale: 0.96,
      child: AnimatedContainer(
        key: ValueKey('queue-mode-$label'),
        duration: const Duration(milliseconds: 180),
        height: double.infinity,
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? AppColors.accentDeep : fg,
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _QueueBottomAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _QueueBottomAction({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.97,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: dark ? AppColors.surfaceAlt : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppColors.line.withOpacity(0.6)),
          boxShadow: dark
              ? null
              : const [BoxShadow(color: Color(0x0D171923), blurRadius: 12, offset: Offset(0, 4))],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: AppColors.inkSoft),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.inkSoft),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  final Track track;
  final int index;
  final bool current;
  final bool playing;
  final bool loading;
  final VoidCallback onTap;
  final VoidCallback onMore;

  const _QueueTile({
    required this.track,
    required this.index,
    required this.current,
    required this.playing,
    required this.loading,
    required this.onTap,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    final accent = AppColors.accent;
    final warm = AppColors.accentWarm;
    final isFav = context.select<LibraryController, bool>((l) => l.isFavorite(track.id));
    final highlightText = dark ? const Color(0xFFA9C9F5) : AppColors.accentDeep;
    final eqColor = playing ? (dark ? const Color(0xFFA9C9F5) : accent) : (dark ? const Color(0xFF9B83F5) : AppColors.accentDeep);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: ScaleTap(
        onTap: onTap,
        pressedScale: 0.985,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
          decoration: BoxDecoration(
            gradient: current
                ? LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      accent.withOpacity(dark ? 0.24 : 0.16),
                      warm.withOpacity(dark ? 0.16 : 0.10),
                    ],
                  )
                : null,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: current ? accent.withOpacity(0.36) : Colors.transparent),
            boxShadow: current
                ? [
                    BoxShadow(color: accent.withOpacity(dark ? 0.24 : 0.18), blurRadius: 20, spreadRadius: -4, offset: const Offset(0, 6)),
                    BoxShadow(color: warm.withOpacity(dark ? 0.16 : 0.12), blurRadius: 18, spreadRadius: -6, offset: const Offset(0, 4)),
                  ]
                : null,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: Center(
                  child: current
                      ? EqBars(color: eqColor, size: 18)
                      : Text(
                          '${index + 1}'.padLeft(2, '0'),
                          style: AppText.caption.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.faint,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 6),
              _QueueCover(track: track, current: current, playing: playing, loading: loading, highlight: highLightColor(dark)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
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
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: current ? highlightText : AppColors.ink,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (isFav) ...[
                          const SizedBox(width: 5),
                          Icon(Icons.favorite_rounded, size: 12, color: dark ? const Color(0xFFB9A6F5) : AppColors.accent),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.displayArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.25, color: AppColors.sub),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatDuration(track.duration),
                style: AppText.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: dark ? AppColors.faint : AppColors.sub,
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onMore,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.more_horiz_rounded, size: 21, color: AppColors.sub),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Color highLightColor(bool dark) => dark ? const Color(0xFFA9C9F5) : AppColors.accent;
}

/// Cover with the same playing state overlay used by the local song list:
/// dark scrim, loading spinner / equalizer / pause icon and a highlighted ring.
class _QueueCover extends StatelessWidget {
  final Track track;
  final bool current;
  final bool playing;
  final bool loading;
  final Color highlight;
  const _QueueCover({required this.track, required this.current, required this.playing, required this.loading, required this.highlight});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: current ? highlight.withOpacity(0.32) : Colors.black.withOpacity(0.24),
            blurRadius: current ? 14 : 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CoverArt(track: track, size: 50, radius: 16),
            if (current)
              Container(
                color: const Color(0x4D080A12),
                alignment: Alignment.center,
                child: loading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: highlight),
                      )
                    : Icon(
                        playing ? Icons.graphic_eq_rounded : Icons.pause_rounded,
                        size: 18,
                        color: highlight,
                      ),
              ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: current ? highlight.withOpacity(0.6) : AppColors.line.withOpacity(0.5),
                    width: current ? 1.4 : 1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Frosted variant used on the now-playing backdrop for the queue trigger.
class QueueTriggerBadge extends StatelessWidget {
  final int count;
  const QueueTriggerBadge({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          color: AppColors.glass(0.6),
          child: Text('$count', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.inkSoft)),
        ),
      ),
    );
  }
}
