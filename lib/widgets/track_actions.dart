import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import '../services/download_controller.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../services/queue_duplicate_policy.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'cover_art.dart';
import 'download_actions.dart';
import 'track_removal.dart';
import 'track_share.dart';

Future<void> showTrackActions(
  BuildContext context,
  Track track, {
  String? playlistId,
  bool removeFromLibraryInsteadOfFavorite = false,
  /// The playback page hides the local "导出到文件夹" entry (exporting is not
  /// a playback action); other lists keep it.
  bool allowExport = true,
}) async {
  final library = context.read<LibraryController>();
  final player = context.read<PlayerController>();
  final isFav = library.isFavorite(track.id);
  final download = context.read<DownloadController>();
  final downloaded = download.isDownloaded(track, library);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) {
      Widget item(IconData icon, String label, VoidCallback onTap, {Color? color, String? trailing}) {
        return _SheetAction(
          icon: icon,
          label: label,
          color: color,
          trailing: trailing,
          onTap: () {
            Navigator.of(ctx).pop();
            onTap();
          },
        );
      }

      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(28),
            boxShadow: AppShadows.floating,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                  child: Row(
                    children: [
                      CoverArt(track: track, size: 52, radius: 12),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.h3),
                            const SizedBox(height: 2),
                            Text(
                              '${track.displayArtist} · ${track.isLocal ? '本地音乐' : track.sourceLabel}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppColors.lineSoft),
                const SizedBox(height: 6),
                item(Icons.play_arrow_rounded, '立即播放', () {
                  player.playTrackKeepQueue(track);
                }),
                // 单曲分享已取消：入口默认隐藏（见 track_share.dart 的 kTrackShareEnabled），保留代码方便日后恢复。
                if (kTrackShareEnabled)
                  item(Icons.ios_share_rounded, '分享这首歌', () => showShareTrackSheet(context, track), color: AppColors.accent),
                item(Icons.queue_play_next_rounded, '下一首播放', () async {
                  final result = await player.playNextInQueueDetailed(track);
                  if (context.mounted) showLuneSnack(context, _queueAddMessage(result, next: true));
                }),
                item(Icons.playlist_add_rounded, '添加到播放队列', () async {
                  final result = await player.addToQueueDetailed(track);
                  if (context.mounted) showLuneSnack(context, _queueAddMessage(result));
                }),
                item(
                  isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  isFav ? '取消收藏' : '收藏到「我喜欢的音乐」',
                  () async {
                    await library.toggleFavorite(track);
                    if (context.mounted) {
                      showLuneSnack(context, isFav ? '已取消收藏' : '已收藏到「我喜欢的音乐」');
                    }
                  },
                  color: isFav ? AppColors.accent : null,
                ),
                if (track.isLocal) ...[
                  if (allowExport)
                    item(
                      Icons.file_copy_rounded,
                      '导出到文件夹…',
                      () => showDownloadDialog(context, track),
                    ),
                ] else if (downloaded)
                  item(
                    Icons.check_circle_rounded,
                    '已下载到本地',
                    () => showLuneSnack(context, '「${track.title}」已下载到本地，播放时会优先使用本地文件', success: true, icon: Icons.download_done_rounded),
                    color: AppColors.green,
                  )
                else
                  item(
                    Icons.download_rounded,
                    '下载到本地…',
                    () => showDownloadDialog(context, track),
                  ),
                if (playlistId == null)
                  item(Icons.playlist_add_check_circle_outlined, '添加到歌单…', () {
                    showPlaylistPicker(context, track);
                  })
                else
                  item(Icons.playlist_remove_rounded, '从当前歌单移除', () async {
                    await library.removeFromPlaylist(playlistId, track.id);
                    if (context.mounted) showLuneSnack(context, '已从歌单移除');
                  }),
                item(
                  Icons.block_rounded,
                  '移入黑名单（以后不再加入）',
                  () => blacklistTrackFlow(context, track),
                ),
                item(
                  Icons.delete_outline_rounded,
                  track.isLocal ? '彻底移除（删除本地文件）…' : '彻底移除…',
                  () => removeTrackPermanentlyFlow(context, track),
                  color: const Color(0xFFE5484D),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

String _queueAddMessage(QueueAddResult result, {bool next = false}) {
  switch (result) {
    case QueueAddResult.added:
      return next ? '已添加到播放队列的下一首' : '已添加到播放队列';
    case QueueAddResult.replaced:
      return '已用这首替换队列中的同名歌曲';
    case QueueAddResult.keptExisting:
      return '队列中已有同名歌曲，已保留最先加入的';
    case QueueAddResult.blocked:
      return '这首歌在黑名单中，未加入队列';
    case QueueAddResult.cancelled:
      return '已取消加入队列';
  }
}

class _SheetAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final String? trailing;
  const _SheetAction({required this.icon, required this.label, required this.onTap, this.color, this.trailing});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: (color ?? AppColors.ink).withOpacity(0.07),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 19, color: color ?? AppColors.inkSoft),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: AppText.body.copyWith(color: color ?? AppColors.ink)),
            ),
            if (trailing != null) Text(trailing!, style: AppText.caption),
          ],
        ),
      ),
    );
  }
}

Future<void> showPlaylistPicker(BuildContext context, Track track) async {
  final library = context.read<LibraryController>();
  final playlists = library.playlists;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(28),
            boxShadow: AppShadows.floating,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 16, 12, 8),
                child: Row(
                  children: [
                    Expanded(child: Text('添加到歌单', style: AppText.h3)),
                    IconCircleButton(
                      icon: Icons.add_rounded,
                      size: 34,
                      iconSize: 18,
                      background: AppColors.accentSoft,
                      foreground: AppColors.accent,
                      tooltip: '新建歌单',
                      onTap: () async {
                        final name = await showTextInputDialog(
                          ctx,
                          title: '新建歌单',
                          hint: '给歌单起个名字',
                          confirmLabel: '创建',
                        );
                        if (name == null || name.trim().isEmpty) return;
                        final pl = await library.createPlaylist(name);
                        await library.addToPlaylist(pl.id, [track]);
                        if (ctx.mounted) {
                          Navigator.of(ctx).pop();
                          showLuneSnack(context, '已添加到「${pl.name}」');
                        }
                      },
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
                  children: [
                    _PlaylistPickTile(
                      title: '我喜欢的音乐',
                      subtitle: '${library.favoriteTracks.length} 首歌曲',
                      icon: Icons.favorite_rounded,
                      iconBg: AppColors.accentSoft,
                      iconColor: AppColors.accent,
                      onTap: () async {
                        await library.toggleFavorite(track);
                        if (ctx.mounted) {
                          Navigator.of(ctx).pop();
                          showLuneSnack(context, '已收藏到「我喜欢的音乐」');
                        }
                      },
                    ),
                    ...playlists.map((pl) => _PlaylistPickTile(
                          title: pl.name,
                          subtitle: '${pl.trackIds.length} 首歌曲',
                          icon: Icons.queue_music_rounded,
                          iconBg: AppColors.purpleSoft,
                          iconColor: AppColors.purple,
                          onTap: () async {
                            await library.addToPlaylist(pl.id, [track]);
                            if (ctx.mounted) {
                              Navigator.of(ctx).pop();
                              showLuneSnack(context, '已添加到「${pl.name}」');
                            }
                          },
                        )),
                    if (playlists.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
                        child: Text('还没有歌单，点击右上角 + 创建一个吧。', style: AppText.caption),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _PlaylistPickTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final VoidCallback onTap;
  const _PlaylistPickTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 1),
                  Text(subtitle, style: AppText.caption),
                ],
              ),
            ),
            Icon(Icons.add_circle_outline_rounded, size: 20, color: AppColors.faint),
          ],
        ),
      ),
    );
  }
}

/// Dismissible helper for "remove from library" with confirmation.
Future<bool> confirmRemoveLocalFiles(BuildContext context, Playlist playlist) async {
  return showConfirmDialog(
    context,
    title: '删除歌单「${playlist.name}」？',
    message: '歌单会被删除，但其中的歌曲仍会保留在你的曲库中。',
    confirmLabel: '删除歌单',
    destructive: true,
  );
}

/// Utility used when picking files: returns true for audio extensions.
bool isAudioFile(String path) {
  final lower = path.toLowerCase();
  const exts = ['.mp3', '.flac', '.m4a', '.wav', '.ogg', '.opus', '.aac', '.ape', '.aiff', '.aif'];
  return exts.any(lower.endsWith);
}

/// Guard against missing files before attempting playback.
bool localFileExists(Track track) {
  if (!track.isLocal) return true;
  final p = track.filePath;
  if (p == null) return false;
  try {
    return File(p).existsSync();
  } catch (_) {
    return false;
  }
}
