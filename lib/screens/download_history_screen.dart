import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/download_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/download_task_card.dart';

/// Standalone page for browsing download results (completed / failed /
/// canceled), separate from the download directory manager.
class DownloadHistoryScreen extends StatelessWidget {
  const DownloadHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<DownloadController>();
    final tasks = controller.tasks.where((t) => !t.isActive).toList();
    final completed = tasks.where((t) => t.status == DownloadStatus.completed).toList();
    final others = tasks.where((t) => t.status != DownloadStatus.completed).toList();
    final withLyric = completed.where((t) => t.hasLyric).length;
    final padding = pagePadding(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 860,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconCircleButton(icon: Icons.arrow_back_rounded, size: 40, tooltip: '返回', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 12),
                    Expanded(child: Text('下载记录', style: AppText.h3)),
                    if (tasks.isNotEmpty)
                      SecondaryButton(
                        label: '清空记录',
                        icon: Icons.cleaning_services_outlined,
                        height: 36,
                        onTap: () async {
                          await controller.clearFinished();
                          if (context.mounted) showLuneSnack(context, '已清空下载记录');
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                if (tasks.isNotEmpty) ...[
                  Row(
                    children: [
                      _StatChip(icon: Icons.check_circle_outline_rounded, label: '完成 ${completed.length}', color: AppColors.green),
                      const SizedBox(width: 8),
                      _StatChip(icon: Icons.lyrics_rounded, label: '含歌词 $withLyric', color: AppColors.accent),
                      if (others.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        _StatChip(icon: Icons.error_outline_rounded, label: '失败/取消 ${others.length}', color: AppColors.amber),
                      ],
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
                if (tasks.isEmpty)
                  SoftCard(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: EmptyState(
                      icon: Icons.download_done_outlined,
                      title: '还没有下载记录',
                      message: '在歌曲右侧「⋯」菜单或播放页点击下载按钮，下载完成后即可在这里查看文件与歌词保存情况。',
                      action: SecondaryButton(
                        label: '去设置保存目录',
                        icon: Icons.folder_open_rounded,
                        height: 40,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  )
                else ...[
                  if (completed.isNotEmpty) ...[
                    SectionHeader(title: '已完成', subtitle: '${completed.length} 首 · 含歌词文件会保存在同名 .lrc', padding: const EdgeInsets.only(bottom: 10)),
                    ...completed.map((t) => Padding(padding: const EdgeInsets.only(bottom: 10), child: DownloadTaskCard(task: t, controller: controller))),
                  ],
                  if (others.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SectionHeader(title: '失败与取消', subtitle: '${others.length} 条记录，可重试', padding: const EdgeInsets.only(bottom: 10)),
                    ...others.map((t) => Padding(padding: const EdgeInsets.only(bottom: 10), child: DownloadTaskCard(task: t, controller: controller))),
                  ],
                ],
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _StatChip({required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: color.withOpacity(0.10), borderRadius: BorderRadius.circular(11)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(label, style: AppText.caption.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }
}
