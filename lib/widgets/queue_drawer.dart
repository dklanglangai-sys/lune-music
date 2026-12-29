import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../screens/blacklist_screen.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'cover_art.dart';
import 'play_mode_menu.dart';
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
  static const double _rowExtent = 68;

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

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final panelWidth = width >= 760 ? 420.0 : (width * 0.9).clamp(280.0, 420.0);
    final player = context.watch<PlayerController>();
    final library = context.watch<LibraryController>();
    final queue = player.queue;
    final currentIndex = player.currentIndex;

    return SafeArea(
      child: Align(
        alignment: Alignment.centerLeft,
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: panelWidth,
            height: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: const BorderRadius.horizontal(right: Radius.circular(28)),
              boxShadow: AppShadows.floating,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                // ---------------------------------------------------- Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text('播放队列', style: AppText.h2.copyWith(fontSize: 20)),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(8)),
                                  child: Text('$currentIndex'.replaceAll('-1', '0'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.accentDeep)),
                                ),
                                Text(' / ${queue.length} 首', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              queue.isEmpty ? '队列为空' : '点按任意歌曲即可切换播放 · 支持移除与黑名单',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption.copyWith(fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                      PlayModeMenu(
                        size: 36,
                        background: AppColors.fill,
                      ),
                      const SizedBox(width: 8),
                      IconCircleButton(
                        icon: Icons.close_rounded,
                        size: 36,
                        iconSize: 19,
                        background: AppColors.fill,
                        foreground: AppColors.inkSoft,
                        tooltip: '关闭',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppColors.lineSoft),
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
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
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
                              onRemove: () async {
                                await player.removeFromQueue(index);
                                if (context.mounted) showLuneSnack(context, '已从队列移除「${track.title}」');
                              },
                              onMore: () => _showTrackMenu(context, track, index, isCurrent: isCurrent),
                            );
                          },
                        ),
                ),
                // ---------------------------------------------------- Footer
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    border: Border(top: BorderSide(color: AppColors.lineSoft)),
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                  child: SafeArea(
                    top: false,
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(builder: (_) => const BlacklistScreen()),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                              child: Row(
                                children: [
                                  Icon(Icons.block_rounded, size: 16, color: AppColors.sub),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      library.blacklist.isEmpty ? '黑名单' : '黑名单 · ${library.blacklist.length}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (queue.isNotEmpty)
                          TextButton.icon(
                            onPressed: () async {
                              final ok = await showConfirmDialog(
                                context,
                                title: '清空播放队列？',
                                message: '将停止播放并清空队列中的 ${queue.length} 首歌曲。曲库和歌单不受影响。',
                                confirmLabel: '清空',
                                destructive: true,
                              );
                              if (!ok) return;
                              await player.clearQueue();
                              if (context.mounted) Navigator.of(context).maybePop();
                            },
                            icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                            label: const Text('清空队列', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.sub,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                      ],
                    ),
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

class _QueueTile extends StatelessWidget {
  final Track track;
  final int index;
  final bool current;
  final bool playing;
  final bool loading;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final VoidCallback onMore;

  const _QueueTile({
    required this.track,
    required this.index,
    required this.current,
    required this.playing,
    required this.loading,
    required this.onTap,
    required this.onRemove,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: ScaleTap(
        onTap: onTap,
        pressedScale: 0.985,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
          decoration: BoxDecoration(
            color: current ? AppColors.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: current ? Border.all(color: AppColors.accent.withOpacity(0.22)) : null,
          ),
          child: Row(
            children: [
              Stack(
                children: [
                  CoverArt(track: track, size: 46, radius: 12),
                  if (current)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(color: Colors.black.withOpacity(0.26), borderRadius: BorderRadius.circular(12)),
                        child: Center(
                          child: loading
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : playing
                                  ? const EqBars(color: Colors.white, size: 16)
                                  : const Icon(Icons.pause_rounded, size: 18, color: Colors.white),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        if (current) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(5)),
                            child: const Text('正在播放', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.body.copyWith(
                              fontSize: 14,
                              fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                              color: current ? AppColors.accentDeep : AppColors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${track.displayArtist}${track.isLocal ? '' : ' · ${track.sourceLabel}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              IconCircleButton(
                icon: Icons.more_horiz_rounded,
                size: 32,
                iconSize: 18,
                background: Colors.transparent,
                foreground: AppColors.sub,
                tooltip: '歌曲操作',
                onTap: onMore,
              ),
              IconCircleButton(
                icon: Icons.close_rounded,
                size: 32,
                iconSize: 17,
                background: Colors.transparent,
                foreground: AppColors.faint,
                tooltip: '从队列移除',
                onTap: onRemove,
              ),
            ],
          ),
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
