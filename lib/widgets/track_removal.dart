import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import 'common.dart';

/// Moves [track] to the blacklist after confirmation: removed from the
/// library, playlists, favourites and queue; future scans/imports/queue
/// additions skip it. The audio file on disk is kept.
Future<bool> blacklistTrackFlow(BuildContext context, Track track, {String? reason}) async {
  final library = context.read<LibraryController>();
  final player = context.read<PlayerController>();
  final ok = await showConfirmDialog(
    context,
    title: '移入黑名单？',
    message: '${reason ?? '「${track.title}」将从曲库、歌单和播放队列中移除。'}之后扫描目录、导入文件和加入队列都会跳过它，以后不再加入这首歌。磁盘上的音频文件会保留，可在「设置 → 黑名单」中恢复。',
    confirmLabel: '移入黑名单',
    destructive: true,
  );
  if (!ok) return false;
  await library.addToBlacklist(track);
  if (player.queue.any((t) => t.id == track.id)) {
    await player.removeTrackIdFromQueue(track.id);
  }
  if (context.mounted) showLuneSnack(context, '已将「${track.title}」移入黑名单', icon: Icons.block_rounded);
  return true;
}

/// Permanently removes [track]: library, playlists, favourites and queue.
/// Local files are deleted from disk as well.
Future<bool> removeTrackPermanentlyFlow(BuildContext context, Track track, {String? reason}) async {
  final library = context.read<LibraryController>();
  final player = context.read<PlayerController>();
  final local = track.isLocal;
  final ok = await showConfirmDialog(
    context,
    title: '彻底移除这首歌？',
    message: local
        ? '${reason ?? '「${track.title}」'}将从曲库、歌单和播放队列中移除，并删除本地文件：\n${track.filePath ?? track.assetPath ?? ''}\n\n此操作不可撤销；如果不想删除文件，可以选择「移入黑名单」。'
        : '${reason ?? '「${track.title}」'}将从收藏、歌单和播放队列中移除相关记录，不会删除任何本地文件。',
    confirmLabel: local ? '移除并删除文件' : '彻底移除',
    destructive: true,
  );
  if (!ok) return false;
  await library.removeTracks([track.id], deleteFiles: true, deleteExternalFiles: true);
  if (player.queue.any((t) => t.id == track.id)) {
    await player.removeTrackIdFromQueue(track.id);
  }
  if (context.mounted) showLuneSnack(context, local ? '已移除歌曲并删除本地文件' : '已彻底移除歌曲', icon: Icons.delete_outline_rounded);
  return true;
}
