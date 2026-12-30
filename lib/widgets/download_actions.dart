import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/download_controller.dart';
import '../theme/app_theme.dart';
import '../utils/permissions.dart';
import 'common.dart';
import 'cover_art.dart';

const List<({String value, String label, String hint})> kDownloadQualities = [
  (value: 'low', label: '流畅', hint: '128K'),
  (value: 'standard', label: '标准', hint: '192K'),
  (value: 'high', label: '高品质', hint: '320K'),
  (value: 'super', label: '无损', hint: 'FLAC'),
];

/// Lets the user pick a download folder (system picker / manual path / reset).
/// Returns the effective directory after the sheet closes.
Future<void> chooseDownloadDirectoryFlow(BuildContext context) async {
  final controller = context.read<DownloadController>();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) {
      Widget option(IconData icon, Color color, String title, String subtitle, VoidCallback onTap) {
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
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, size: 19, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(subtitle, style: AppText.caption.copyWith(height: 1.4)),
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
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(26), boxShadow: AppShadows.floating),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)))),
              Padding(padding: const EdgeInsets.fromLTRB(8, 14, 8, 2), child: Text('选择保存目录', style: AppText.h3)),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Text('当前：${controller.effectiveDir}', style: AppText.caption.copyWith(height: 1.4), maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
              option(Icons.folder_open_rounded, AppColors.accent, '系统目录选择器', '打开文件管理器选择一个文件夹', () async {
                final picked = await controller.pickDirectory();
                if (context.mounted) {
                  if (picked != null) {
                    showLuneSnack(context, '保存目录已设置为 $picked', success: true);
                  } else {
                    showLuneSnack(context, '未选择目录，或该目录不可写', error: true);
                  }
                }
              }),
              option(Icons.edit_location_alt_outlined, AppColors.blue, '手动输入路径', '直接填写设备上的文件夹路径', () async {
                final path = await showDirectoryInputDialog(context, initial: controller.effectiveDir);
                if (path == null || path.trim().isEmpty) return;
                await _applyManualDirectory(context, controller, path);
              }),
              if (controller.isUsingCustomDir)
                option(Icons.restore_rounded, AppColors.sub, '恢复默认目录', controller.defaultDir, () async {
                  await controller.resetDirectory();
                  if (context.mounted) showLuneSnack(context, '已恢复默认保存目录', success: true);
                }),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _promptManageStorage(BuildContext context) async {
  if (!Platform.isAndroid || !context.mounted) return;
  final openSettings = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text('需要「所有文件访问权限」', style: AppText.h3),
      content: Text('Android 11 及以上写入公共 Music / Download 目录，需要在系统设置中允许 LuneMusic 访问所有文件。', style: AppText.bodyMuted),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('去设置')),
      ],
    ),
  );
  if (openSettings == true) await openManageExternalStorageSettings();
}

Future<void> _applyManualDirectory(BuildContext context, DownloadController controller, String path) async {
  if (Platform.isAndroid) {
    await ensureStoragePermission();
  }
  final res = await controller.validateAndSetDirectory(path);
  if (!context.mounted) return;
  showLuneSnack(context, res.message, success: res.ok, error: !res.ok);
  if (!res.ok) await _promptManageStorage(context);
}

Future<String?> showDirectoryInputDialog(BuildContext context, {required String initial}) {
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.35),
    builder: (_) => _DirectoryInputDialog(initial: initial),
  );
}

class _DirectoryInputDialog extends StatefulWidget {
  final String initial;
  const _DirectoryInputDialog({required this.initial});
  @override
  State<_DirectoryInputDialog> createState() => _DirectoryInputDialogState();
}

class _DirectoryInputDialogState extends State<_DirectoryInputDialog> {
  late final TextEditingController _controller;
  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<DownloadController>();
    final suggestions = <({String label, String path})>[
      (label: '默认目录', path: controller.defaultDir),
      if (Platform.isAndroid) ...[
        (label: 'Music/Lune', path: '/storage/emulated/0/Music/Lune'),
        (label: 'Download/Lune', path: '/storage/emulated/0/Download/Lune'),
      ],
    ];
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(24), boxShadow: AppShadows.floating),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('指定保存目录', style: AppText.h3),
              const SizedBox(height: 5),
              Text('下载的歌曲会保存到这里，目录不存在时会自动创建。', style: AppText.caption.copyWith(height: 1.45)),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  style: AppText.body.copyWith(fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: '/storage/emulated/0/Music/Lune',
                    hintStyle: TextStyle(color: AppColors.faint, fontSize: 13.5),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: suggestions
                    .map((s) => FilterPill(
                          label: s.label,
                          icon: Icons.folder_outlined,
                          onTap: () => setState(() => _controller.text = s.path),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(backgroundColor: AppColors.fill, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                        child: Text('取消', style: AppText.button.copyWith(color: AppColors.ink)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
                        style: TextButton.styleFrom(backgroundColor: AppColors.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                        child: Text('使用此目录', style: AppText.button.copyWith(color: Colors.white)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the download options sheet for a track. Online tracks are downloaded;
/// local tracks are exported to the chosen folder.
Future<void> showDownloadDialog(BuildContext context, Track track) async {
  final download = context.read<DownloadController>();
  // 同一首歌只保留一个下载任务：进行中 / 已暂停 / 已下载时直接提示，不再弹窗。
  final duplicate = download.findDuplicateTask(track);
  if (duplicate != null) {
    showLuneSnack(context, download.duplicateMessage(duplicate), error: duplicate.status != DownloadStatus.completed);
    return;
  }
  var quality = 'high';
  var directory = download.effectiveDir;

  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 540),
    builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setSheetState) {
        Future<void> browse() async {
          final picked = await download.pickDirectory();
          if (!ctx.mounted) return;
          if (picked != null) {
            setSheetState(() => directory = picked);
            showLuneSnack(context, '保存目录已更新', success: true);
          } else {
            showLuneSnack(context, '未选择目录，或该目录不可写', error: true);
          }
        }

        Future<void> typePath() async {
          final path = await showDirectoryInputDialog(ctx, initial: directory);
          if (path == null || path.trim().isEmpty) return;
          if (Platform.isAndroid) await ensureStoragePermission();
          final res = await download.validateAndSetDirectory(path);
          if (!ctx.mounted) return;
          if (res.ok) {
            setSheetState(() => directory = path.trim());
            showLuneSnack(context, res.message, success: true);
          } else {
            showLuneSnack(context, res.message, error: true);
            if (ctx.mounted) await _promptManageStorage(ctx);
          }
        }

        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: 14),
                  Text(track.isLocal ? '导出到文件夹' : '下载音乐', style: AppText.h2.copyWith(fontSize: 20)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      CoverArt(track: track, size: 52, radius: 12),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text('${track.displayArtist} · ${track.sourceLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (!track.isLocal) ...[
                    const SizedBox(height: 16),
                    Text('下载音质', style: AppText.label),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: kDownloadQualities.map((q) {
                        final selected = quality == q.value;
                        return FilterPill(
                          label: '${q.label} · ${q.hint}',
                          selected: selected,
                          onTap: () => setSheetState(() => quality = q.value),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 6),
                    Text('实际音质取决于当前可用数据源；失败时不会自动重复下载。', style: AppText.caption.copyWith(color: AppColors.faint, height: 1.4)),
                  ],
                  const SizedBox(height: 16),
                  Text('保存目录', style: AppText.label),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
                    child: Row(
                      children: [
                        Icon(Icons.folder_rounded, size: 19, color: AppColors.accent),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(directory, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(color: AppColors.inkSoft, fontWeight: FontWeight.w600, height: 1.4)),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: browse,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(9), border: Border.all(color: AppColors.line)),
                            child: Text('浏览', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
                          ),
                        ),
                        const SizedBox(width: 4),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: typePath,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(9), border: Border.all(color: AppColors.line)),
                            child: Text('输入', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (directory != download.defaultDir) ...[
                    const SizedBox(height: 8),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () async {
                        await download.resetDirectory();
                        if (!ctx.mounted) return;
                        setSheetState(() => directory = download.defaultDir);
                        showLuneSnack(context, '已使用默认保存目录', success: true);
                      },
                      child: Text('使用默认目录（${download.defaultDir}）', style: AppText.caption.copyWith(color: AppColors.blue, fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: SecondaryButton(
                          label: '取消',
                          expanded: true,
                          height: 44,
                          onTap: () => Navigator.of(ctx).pop(false),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: PrimaryButton(
                          label: track.isLocal ? '导出到此处' : '开始下载',
                          icon: track.isLocal ? Icons.file_copy_rounded : Icons.download_rounded,
                          expanded: true,
                          height: 44,
                          onTap: () => Navigator.of(ctx).pop(true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      });
    },
  );
  if (confirmed != true) return;
  // Keep the chosen directory as the default for subsequent downloads.
  if (directory.trim().isNotEmpty && directory != download.effectiveDir) {
    final ok = await download.validateAndSetDirectory(directory, persist: true);
    if (!ok.ok) {
      if (context.mounted) showLuneSnack(context, ok.message, error: true);
      return;
    }
  }
  if (!context.mounted) return;
  unawaited(_startAndReport(context, download, track, quality, directory));
}

Future<void> _startAndReport(BuildContext context, DownloadController download, Track track, String quality, String directory) async {
  final duplicate = download.findDuplicateTask(track);
  if (duplicate != null) {
    showLuneSnack(context, download.duplicateMessage(duplicate), error: duplicate.status != DownloadStatus.completed);
    return;
  }
  showLuneSnack(context, '已开始${track.isLocal ? '导出' : '下载'}「${track.title}」，可在「设置 → 下载管理 / 下载记录」查看进度与结果');
  final task = await download.startDownload(track, quality: quality, directory: directory);
  if (!context.mounted) return;
  if (task.status == DownloadStatus.completed) {
    showLuneSnack(context, '「${track.title}」已保存到 ${task.directory}', success: true);
  } else if (task.status == DownloadStatus.failed) {
    showLuneSnack(context, '下载失败：${task.error ?? '未知错误'}', error: true);
  }
}
