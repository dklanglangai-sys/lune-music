import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../services/download_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'cover_art.dart';

/// Shared card for a queued / active / paused / finished download task, used
/// by the download manager and the standalone download-history page.
class DownloadTaskCard extends StatelessWidget {
  final DownloadTask task;
  final DownloadController controller;
  const DownloadTaskCard({super.key, required this.task, required this.controller});

  @override
  Widget build(BuildContext context) {
    final status = task.status;
    final color = switch (status) {
      DownloadStatus.completed => AppColors.green,
      DownloadStatus.failed => const Color(0xFFE5484D),
      DownloadStatus.paused => AppColors.amber,
      DownloadStatus.canceled => AppColors.sub,
      _ => AppColors.accent,
    };
    final String subtitle;
    switch (status) {
      case DownloadStatus.completed:
        subtitle = task.addedToLibrary
            ? '已完成 · 已归入本地音乐${task.hasLyric ? ' · 已保存歌词' : ''}'
            : (task.hasLyric ? '已完成 · 已保存歌词' : '已完成');
      case DownloadStatus.failed:
        subtitle = task.error ?? '下载失败';
      case DownloadStatus.canceled:
        subtitle = '已取消，可点击重试重新下载';
      case DownloadStatus.paused:
        subtitle = task.totalBytes > 0
            ? '已暂停 · 已下载 ${controller.progressLabel(task)}'
            : '已暂停 · 点击「继续」恢复下载';
      case DownloadStatus.queued:
        subtitle = '等待中 · 前面的任务完成后自动开始';
      case DownloadStatus.resolving:
        subtitle = '正在解析可用音源…';
      case DownloadStatus.downloading:
        final pct = task.totalBytes > 0 ? '${(task.progress * 100).round()}%' : '';
        final speed = controller.speedLabel(task);
        subtitle = '下载中${pct.isEmpty ? '' : ' · $pct'}${speed.isEmpty ? '' : ' · $speed'}';
    }

    final showBar = task.isUnfinished;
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
              TagBadge(label: status.label, color: color, filled: task.isActive),
            ],
          ),
          const SizedBox(height: 10),
          if (showBar) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: status == DownloadStatus.resolving || status == DownloadStatus.queued
                    ? null
                    : (task.totalBytes > 0 ? task.progress : null),
                minHeight: 6,
                backgroundColor: AppColors.fill,
                valueColor: AlwaysStoppedAnimation(status == DownloadStatus.paused ? AppColors.amber : AppColors.accent),
              ),
            ),
            const SizedBox(height: 7),
          ],
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(
              color: status == DownloadStatus.failed ? const Color(0xFFB3261E) : AppColors.sub,
              fontWeight: status == DownloadStatus.failed ? FontWeight.w600 : FontWeight.w500,
              height: 1.4,
            ),
          ),
          if (status == DownloadStatus.downloading) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                Expanded(
                  child: Text(
                    controller.progressLabel(task),
                    style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.accentDeep, fontSize: 11.5),
                  ),
                ),
                if (controller.speedLabel(task).isNotEmpty)
                  Text(
                    controller.speedLabel(task),
                    style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.accentDeep, fontSize: 11.5),
                  ),
              ],
            ),
          ],
          if (!task.isUnfinished && status != DownloadStatus.paused && task.filePath != null) ...[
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
              if (status == DownloadStatus.queued || status == DownloadStatus.resolving) ...[
                const Spacer(),
                _MiniAction(label: '取消', icon: Icons.close_rounded, onTap: () => controller.cancelTask(task.id)),
              ] else if (status == DownloadStatus.downloading) ...[
                _MiniAction(label: '暂停', icon: Icons.pause_rounded, onTap: () => controller.pauseTask(task.id)),
                const SizedBox(width: 6),
                _MiniAction(label: '取消', icon: Icons.close_rounded, onTap: () => controller.cancelTask(task.id)),
                const Spacer(),
              ] else if (status == DownloadStatus.paused) ...[
                _MiniAction(
                  label: '继续',
                  icon: Icons.play_arrow_rounded,
                  primary: true,
                  onTap: () {
                    unawaited(controller.resumeTask(task.id));
                    showLuneSnack(context, '继续下载「${task.track.title}」');
                  },
                ),
                const SizedBox(width: 6),
                _MiniAction(label: '取消', icon: Icons.close_rounded, onTap: () => controller.cancelTask(task.id)),
                const Spacer(),
              ] else ...[
                if (status != DownloadStatus.completed)
                  _MiniAction(
                    label: '重试',
                    icon: Icons.refresh_rounded,
                    primary: true,
                    onTap: () {
                      unawaited(controller.retryTask(task.id));
                      showLuneSnack(context, '已重新开始下载「${task.track.title}」');
                    },
                  ),
                if (status == DownloadStatus.completed && task.filePath != null && File(task.filePath!).existsSync())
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
  final bool primary;
  const _MiniAction({required this.label, required this.icon, required this.onTap, this.primary = false});
  @override
  Widget build(BuildContext context) {
    final fg = primary ? AppColors.accentDeep : AppColors.inkSoft;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: primary ? AppColors.accentSoft : AppColors.fill,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(label, style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: fg, fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
