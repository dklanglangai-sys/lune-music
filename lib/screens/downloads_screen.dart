import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/download_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/download_actions.dart';
import 'download_history_screen.dart';
import '../widgets/download_task_card.dart';

/// Download manager: save directory + currently running tasks. Finished
/// results live on their own [DownloadHistoryScreen].
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<DownloadController>();
    final tasks = controller.tasks;
    final unfinished = tasks.where((t) => t.isUnfinished).toList();
    final failed = tasks
        .where((t) => !t.isUnfinished && (t.status == DownloadStatus.failed || t.status == DownloadStatus.canceled))
        .toList();
    final completed = tasks.where((t) => t.status == DownloadStatus.completed).toList();
    final finishedCount = failed.length + completed.length;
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
                    Expanded(child: Text('下载管理', style: AppText.h3)),
                    SecondaryButton(
                      label: finishedCount > 0 ? '下载记录 ($finishedCount)' : '下载记录',
                      icon: Icons.history_rounded,
                      height: 36,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadHistoryScreen())),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _directoryCard(context, controller),
                const SizedBox(height: 20),
                if (unfinished.isNotEmpty) ...[
                  SectionHeader(
                    title: '进行中',
                    subtitle: '${unfinished.length} 个任务 · 最多同时下载 ${DownloadController.maxConcurrent} 个，其余自动排队',
                    padding: const EdgeInsets.only(bottom: 10),
                  ),
                  ...unfinished.map((t) => Padding(padding: const EdgeInsets.only(bottom: 10), child: DownloadTaskCard(task: t, controller: controller))),
                  const SizedBox(height: 8),
                ] else
                  SoftCard(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: EmptyState(
                      icon: Icons.download_for_offline_outlined,
                      title: '当前没有进行中的下载',
                      message: '在歌曲右侧「⋯」菜单或播放页点击下载按钮，即可把喜欢的在线歌曲和歌词一起保存，进度、速度和状态都会实时显示在这里。',
                    ),
                  ),
                if (failed.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  SectionHeader(title: '失败 / 已取消', subtitle: '${failed.length} 个任务，可重试或删除记录', padding: const EdgeInsets.only(bottom: 10)),
                  ...failed.map((t) => Padding(padding: const EdgeInsets.only(bottom: 10), child: DownloadTaskCard(task: t, controller: controller))),
                ],
                if (completed.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  SectionHeader(title: '已完成', subtitle: '${completed.length} 个任务已保存到本地', padding: const EdgeInsets.only(bottom: 10)),
                  ...completed.take(8).map((t) => Padding(padding: const EdgeInsets.only(bottom: 10), child: DownloadTaskCard(task: t, controller: controller))),
                  if (completed.length > 8)
                    Center(
                      child: TextButton(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadHistoryScreen())),
                        child: Text('查看全部 ${completed.length} 条下载记录', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
                      ),
                    ),
                ],
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.info_outline_rounded, size: 16, color: AppColors.faint)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '下载时会实时显示进度、速度与已下载 / 总大小，支持暂停、继续、重试与取消；完成后会同时保存同名 .lrc 歌词并归入本地音乐。每次任务只尝试一次，失败后不会在后台自动重试。',
                        style: AppText.caption.copyWith(height: 1.5, color: AppColors.sub),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _directoryCard(BuildContext context, DownloadController controller) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF252532), Color(0xFF17171E)]),
        boxShadow: AppShadows.floating,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(gradient: AppBrand.downloadGradient, borderRadius: BorderRadius.circular(13)),
                child: const Icon(Icons.folder_rounded, color: Colors.white, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('保存目录', style: AppText.h3.copyWith(color: Colors.white, fontSize: 16)),
                        const SizedBox(width: 8),
                        TagBadge(
                          label: controller.isUsingCustomDir ? '自定义' : '默认',
                          color: controller.isUsingCustomDir ? AppColors.accent : const Color(0xFF4CE08A),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text('浏览或手动输入路径，下载时也可以临时更改', style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.6), fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white.withOpacity(0.1))),
            child: SelectableText(
              controller.effectiveDir,
              style: AppText.mono.copyWith(color: Colors.white.withOpacity(0.86), fontSize: 11.5, height: 1.5),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _DarkButton(label: '更改目录', icon: Icons.drive_file_move_outline, onTap: () => chooseDownloadDirectoryFlow(context)),
              if (controller.isUsingCustomDir)
                _DarkButton(label: '恢复默认', icon: Icons.restore_rounded, onTap: () async {
                  await controller.resetDirectory();
                  if (context.mounted) showLuneSnack(context, '已恢复默认保存目录', success: true);
                }),
            ],
          ),
        ],
      ),
    );
  }
}

class _DarkButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _DarkButton({required this.label, required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.13), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white.withOpacity(0.14))),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: Colors.white),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white)),
          ],
        ),
      ),
    );
  }
}

/// Brand gradients shared by download / profile cards.
class AppBrand {
  static const downloadGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF4FACFE), Color(0xFF7B61FF)],
  );
}
