import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/blacklist.dart';
import '../services/library_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';

/// Lists every blacklisted track. Blacklisted tracks are skipped by scans,
/// imports, queue additions and playlist additions until removed from here.
class BlacklistScreen extends StatelessWidget {
  const BlacklistScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final entries = library.blacklist;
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
                  title: '黑名单',
                  subtitle: '拉黑的歌曲不会出现在曲库、扫描结果与播放队列中',
                  padding: const EdgeInsets.only(bottom: 16),
                ),
                if (entries.isEmpty)
                  SoftCard(
                    radius: 24,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: EmptyState(
                      icon: Icons.block_rounded,
                      title: '黑名单是空的',
                      message: '在播放队列或歌曲菜单里选择「移入黑名单」，这首歌以后就不会再被加入曲库、歌单和播放队列。',
                    ),
                  )
                else ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.line.withOpacity(0.75)),
                      boxShadow: AppShadows.card,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
                          child: const Icon(Icons.block_rounded, size: 19, color: AppColors.danger),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('已拉黑 ${entries.length} 首歌', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text('移出黑名单后，重新扫描目录或再次导入即可恢复本地歌曲。', style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SecondaryButton(
                          label: '清空',
                          icon: Icons.delete_sweep_outlined,
                          height: 36,
                          foreground: AppColors.danger,
                          onTap: () async {
                            final ok = await showConfirmDialog(
                              context,
                              title: '清空黑名单？',
                              message: '将移除全部 ${entries.length} 条黑名单记录。已删除的歌曲不会自动恢复，需要重新扫描或导入。',
                              confirmLabel: '清空黑名单',
                              destructive: true,
                            );
                            if (!ok) return;
                            await library.clearBlacklist();
                            if (context.mounted) showLuneSnack(context, '黑名单已清空', success: true);
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SoftCard(
                    radius: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Column(
                      children: [
                        for (var i = 0; i < entries.length; i++) ...[
                          _BlacklistTile(entry: entries[i]),
                          if (i < entries.length - 1) Padding(padding: const EdgeInsets.only(left: 62), child: Divider(height: 1, color: AppColors.lineSoft)),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: AppColors.bgDeep, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.info_outline_rounded, size: 16, color: AppColors.sub)),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          '规则说明：移入黑名单会把歌曲从曲库、收藏、歌单和当前队列中移除，但不会删除磁盘上的本地文件；之后扫描扫描目录、导入文件、下载入库、添加到歌单或队列时都会自动跳过这首歌。',
                          style: AppText.caption.copyWith(height: 1.5, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BlacklistTile extends StatelessWidget {
  final BlacklistEntry entry;
  const _BlacklistTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final library = context.read<LibraryController>();
    final isLocal = entry.filePath != null || entry.platform == '本地音乐';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.fill,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(isLocal ? Icons.library_music_rounded : Icons.cloud_rounded, size: 20, color: AppColors.sub),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  '${entry.artist} · ${entry.platform ?? (isLocal ? '本地音乐' : '在线歌曲')}${entry.addedAtMs > 0 ? ' · ${formatDate(DateTime.fromMillisecondsSinceEpoch(entry.addedAtMs))}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              await library.removeFromBlacklist(entry.id);
              if (context.mounted) showLuneSnack(context, '已将「${entry.title}」移出黑名单', success: true);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(10)),
              child: Text('移出黑名单', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
            ),
          ),
        ],
      ),
    );
  }
}
