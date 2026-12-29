import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../services/download_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'cover_art.dart';

/// Shared card for an active or finished download task, used by both the
/// download manager and the standalone download-history page.
class DownloadTaskCard extends StatelessWidget {
  final DownloadTask task;
  final DownloadController controller;
  const DownloadTaskCard({super.key, required this.task, required this.controller});

  @override
  Widget build(BuildContext context) {
    final color = switch (task.status) {
      DownloadStatus.completed => AppColors.green,
      DownloadStatus.failed => const Color(0xFFE5484D),
      DownloadStatus.canceled => AppColors.sub,
      _ => AppColors.accent,
    };
    final subtitle = switch (task.status) {
      DownloadStatus.completed => task.addedToLibrary
          ? '已完成 · 已归入本地音乐${task.hasLyric ? ' · 已保存歌词' : ''}'
          : (task.hasLyric ? '已完成 · 已保存歌词' : '已完成'),
      DownloadStatus.failed => task.error ?? '下载失败',
      DownloadStatus.canceled => '已取消，可点击重试重新下载',
      _ => '${task.status.label}${task.totalBytes > 0 ? ' · ${(task.progress * 100).round()}%' : '…'}',
    };
    return SoftCard(
      padding: const EdgeInsets.all(14),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CoverArt(track: task.track, size: 48, radius: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(task.track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(task.track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TagBadge(label: task.status.label, color: color, filled: task.isActive),
            ],
          ),
          const SizedBox(height: 10),
          if (task.isActive) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: task.totalBytes > 0 ? task.progress : null,
                minHeight: 5,
                backgroundColor: AppColors.fill,
                valueColor: AlwaysStoppedAnimation(AppColors.accent),
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(
              color: task.status == DownloadStatus.failed ? const Color(0xFFB3261E) : AppColors.sub,
              fontWeight: task.status == DownloadStatus.failed ? FontWeight.w600 : FontWeight.w500,
              height: 1.4,
            ),
          ),
          if (!task.isActive && task.filePath != null) ...[
            const SizedBox(height: 4),
            Text(task.filePath!, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
            if (task.lyricPath != null && File(task.lyricPath!).existsSync()) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.lyrics_rounded, size: 12, color: AppColors.accent),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(task.lyricPath!, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 9),
          Row(
            children: [
              if (task.status == DownloadStatus.downloading) ...[
                Text(controller.progressLabel(task), style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.accentDeep)),
                const Spacer(),
                _MiniAction(label: '取消', icon: Icons.close_rounded, onTap: () => controller.cancelTask(task.id)),
              ] else if (task.status == DownloadStatus.resolving) ...[
                SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8, color: AppColors.accent)),
                const SizedBox(width: 7),
                Text('正在解析可用音源…', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
                const Spacer(),
                _MiniAction(label: '取消', icon: Icons.close_rounded, onTap: () => controller.cancelTask(task.id)),
              ] else ...[
                if (task.status != DownloadStatus.completed)
                  _MiniAction(
                    label: '重试',
                    icon: Icons.refresh_rounded,
                    onTap: () {
                      unawaited(controller.retryTask(task.id));
                      showLuneSnack(context, '已重新开始下载「${task.track.title}」');
                    },
                  ),
                if (task.status == DownloadStatus.completed && task.filePath != null && File(task.filePath!).existsSync())
                  _MiniAction(
                    label: '查看目录',
                    icon: Icons.folder_open_rounded,
                    onTap: () => showLuneSnack(context, '文件已保存到：${task.filePath}'),
                  ),
                const Spacer(),
                Text('${formatDate(DateTime.fromMillisecondsSinceEpoch(task.createdAtMs))} · 第 ${task.attempts} 次尝试', style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
                const SizedBox(width: 6),
                _MiniAction(label: '删除记录', icon: Icons.delete_outline_rounded, onTap: () => controller.removeTask(task.id)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _MiniAction({required this.label, required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(9)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: AppColors.inkSoft),
            const SizedBox(width: 4),
            Text(label, style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft, fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
