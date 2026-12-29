import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../services/library_controller.dart';
import '../theme/app_theme.dart';
import '../utils/permissions.dart';
import 'common.dart';

const List<String> kAndroidCommonDirs = [
  '/storage/emulated/0/Music',
  '/storage/emulated/0/Download',
  '/storage/emulated/0/Audio',
  '/storage/emulated/0/Documents',
  '/storage/emulated/0/netease/cloudmusic/Music',
  '/storage/emulated/0/kgmusic/download',
  '/storage/emulated/0/qqmusic/song',
];

/// Bottom sheet used from the local library page.
Future<void> showScanFoldersSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.82),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 10),
            Flexible(
              child: ScanFoldersPanel(
                onAdd: () {
                  Navigator.of(ctx).pop();
                  chooseAndAddScanFolder(context);
                },
                onScanAll: () {
                  Navigator.of(ctx).pop();
                  rescanAllFolders(context);
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Full-page variant opened from the settings center.
class ScanFoldersScreen extends StatelessWidget {
  const ScanFoldersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PageHeader(
                  leading: IconCircleButton(
                    icon: Icons.arrow_back_rounded,
                    size: 40,
                    tooltip: '返回',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  title: '本地扫描目录',
                  subtitle: '自定义要扫描的音乐文件夹，文件保留在原位置',
                  padding: const EdgeInsets.only(bottom: 16),
                ),
                ScanFoldersPanel(
                  onAdd: () => chooseAndAddScanFolder(context),
                  onScanAll: () => rescanAllFolders(context),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared content: application music folder + custom folders + actions.
class ScanFoldersPanel extends StatelessWidget {
  final VoidCallback onAdd;
  final VoidCallback onScanAll;
  const ScanFoldersPanel({super.key, required this.onAdd, required this.onScanAll});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final folders = library.extraFolders;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 3),
          child: Row(
            children: [
              Expanded(child: Text('扫描目录', style: AppText.h2.copyWith(fontSize: 20))),
              Text('${folders.length} 个自定义目录', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            'Lune 会自动扫描这些目录中的音频文件，文件保留在原位置。移除目录只会把对应歌曲从曲库移除，不会删除磁盘文件；黑名单中的歌曲会被自动跳过。',
            style: AppText.caption.copyWith(height: 1.45),
          ),
        ),
        _folderTile(
          context,
          icon: Icons.library_music_rounded,
          color: AppColors.accent,
          path: library.storage.musicDir.path,
          count: library.countTracksInFolder(library.storage.musicDir.path),
          badge: '应用音乐库',
        ),
        ...folders.map((f) => _folderTile(
              context,
              icon: Icons.folder_rounded,
              color: const Color(0xFF0E9F8A),
              path: f,
              count: library.countTracksInFolder(f),
              onRemove: () async {
                final ok = await showConfirmDialog(
                  context,
                  title: '移除扫描目录？',
                  message: '将从曲库移除该目录下的歌曲记录，磁盘上的音频文件不会被删除。',
                  confirmLabel: '移除',
                  destructive: true,
                );
                if (!ok) return;
                await library.removeScanFolder(f);
                if (context.mounted) showLuneSnack(context, '已移除扫描目录');
              },
            )),
        if (folders.isEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12)),
            child: Text(
              '还没有自定义扫描目录。点击下方「添加目录」选择设备中的音乐文件夹；Android 也可以手动输入路径或快捷添加常用目录。',
              style: AppText.caption.copyWith(height: 1.5),
            ),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: PrimaryButton(label: '添加目录', icon: Icons.add_rounded, expanded: true, height: 44, onTap: onAdd)),
            const SizedBox(width: 10),
            Expanded(
              child: SecondaryButton(
                label: library.isScanning ? '扫描中…' : '扫描全部目录',
                icon: Icons.radar_rounded,
                expanded: true,
                height: 44,
                onTap: library.isScanning ? null : onScanAll,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _folderTile(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String path,
    required int count,
    String? badge,
    VoidCallback? onRemove,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(11, 9, 6, 9),
      decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Container(width: 34, height: 34, decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(10)), child: Icon(icon, size: 18, color: color)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (badge != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(6)),
                        child: Text(badge, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text('$count 首歌曲', style: AppText.caption.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(path, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11, color: AppColors.sub, height: 1.35)),
              ],
            ),
          ),
          if (onRemove != null)
            IconCircleButton(icon: Icons.delete_outline_rounded, size: 32, iconSize: 17, background: Colors.transparent, foreground: AppColors.faint, tooltip: '移除目录', onTap: onRemove),
        ],
      ),
    );
  }
}

/// Lets the user pick a folder (system picker, manual path or common dirs)
/// and scans it in place.
Future<void> chooseAndAddScanFolder(BuildContext context) async {
  if (!Platform.isAndroid) {
    String? dir;
    try {
      dir = await FilePicker.platform.getDirectoryPath(dialogTitle: '选择要扫描的音乐文件夹');
    } catch (_) {
      dir = null;
    }
    if (!context.mounted) return;
    dir ??= await showTextInputDialog(
      context,
      title: '输入要扫描的文件夹',
      message: 'Lune 会递归扫描该目录中的音频文件，文件保留在原位置。',
      hint: '例如 D:\\Music',
      confirmLabel: '添加并扫描',
    );
    if (dir != null && dir.trim().isNotEmpty) await scanFolderPath(context, dir.trim());
    return;
  }
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) {
      Widget option(IconData icon, Color color, String title, String subtitle, String value) {
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.of(ctx).pop(value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
            child: Row(
              children: [
                Container(width: 38, height: 38, decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 19, color: color)),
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
              Padding(padding: const EdgeInsets.fromLTRB(8, 14, 8, 4), child: Text('添加自定义扫描目录', style: AppText.h3)),
              option(Icons.folder_open_rounded, AppColors.accent, '系统目录选择器', '从文件管理器选择一个文件夹', 'picker'),
              option(Icons.edit_location_alt_outlined, AppColors.blue, '手动输入路径', '例如 /storage/emulated/0/Music', 'manual'),
              option(Icons.auto_awesome_motion_rounded, AppColors.green, '快捷添加常用目录', 'Music、Download、Audio 与常见音乐 App 目录', 'common'),
            ],
          ),
        ),
      );
    },
  );
  if (!context.mounted || action == null) return;
  if (action == 'common') {
    await addCommonScanFolders(context);
    return;
  }
  String? path;
  if (action == 'picker') {
    final granted = await ensureAudioPermission();
    if (!context.mounted) return;
    if (!granted) {
      showLuneSnack(context, '需要音频读取权限才能选择目录，可在系统设置中授权后重试', error: true);
      return;
    }
    try {
      path = await FilePicker.platform.getDirectoryPath(dialogTitle: '选择要扫描的音乐文件夹');
    } catch (_) {
      path = null;
    }
    if (path != null && !Directory(path).existsSync()) {
      if (context.mounted) showLuneSnack(context, '无法直接读取该目录，请尝试手动输入路径或快捷添加常用目录', error: true);
      path = null;
    }
  }
  if (path == null) {
    if (!context.mounted) return;
    path = await showTextInputDialog(
      context,
      title: '输入要扫描的目录',
      message: 'Lune 会递归扫描该目录中的音频文件，文件保留在原位置。',
      initialValue: '/storage/emulated/0/Music',
      hint: '/storage/emulated/0/Music',
      confirmLabel: '添加并扫描',
    );
  }
  if (path != null && path.trim().isNotEmpty) {
    await scanFolderPath(context, path.trim());
  }
}

Future<void> scanFolderPath(BuildContext context, String path) async {
  final library = context.read<LibraryController>();
  if (Platform.isAndroid) {
    final granted = await ensureAudioPermission();
    if (!context.mounted) return;
    if (!granted) {
      showLuneSnack(context, '需要音频读取权限才能扫描目录，请在系统设置中授权', error: true);
      return;
    }
  }
  final dir = Directory(path);
  if (!await dir.exists()) {
    if (context.mounted) showLuneSnack(context, '目录不存在或无法访问：$path', error: true);
    return;
  }
  final already = library.extraFolders.any((f) => p.normalize(f) == p.normalize(path));
  final added = await library.scanFolder(path);
  if (!context.mounted) return;
  showLuneSnack(
    context,
    already
        ? (added > 0 ? '已重新扫描该目录，新增 $added 首歌曲' : '目录已在扫描列表中，没有发现新歌曲')
        : (added > 0 ? '已添加扫描目录，发现 $added 首新歌' : '已添加扫描目录，这个目录里暂时没有音频文件'),
    success: true,
  );
}

Future<void> addCommonScanFolders(BuildContext context) async {
  final library = context.read<LibraryController>();
  final granted = await ensureAudioPermission();
  if (!context.mounted) return;
  if (!granted) {
    showLuneSnack(context, '需要音频读取权限才能扫描设备目录，请在系统设置中授权', error: true);
    return;
  }
  var added = 0;
  var folders = 0;
  for (final path in kAndroidCommonDirs) {
    if (!await Directory(path).exists()) continue;
    final already = library.extraFolders.any((f) => p.normalize(f) == p.normalize(path));
    final n = await library.scanFolder(path);
    added += n;
    if (!already) folders++;
  }
  if (!context.mounted) return;
  if (folders == 0 && added == 0) {
    showLuneSnack(context, '没有找到可用的常用目录，或它们已在扫描列表中');
  } else {
    showLuneSnack(context, '已添加 $folders 个常用目录，发现 $added 首新歌', success: true);
  }
}

Future<void> rescanAllFolders(BuildContext context) async {
  final library = context.read<LibraryController>();
  await library.rescanAll();
  if (context.mounted) showLuneSnack(context, '曲库已刷新', success: true);
}
