import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/source.dart';
import '../services/source_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/source_logo.dart';

Color formatColor(SourceFormat f) => f == SourceFormat.musicfree ? AppColors.purple : const Color(0xFF0E9F8A);

class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SourceController>();
    final padding = pagePadding(context);
    final all = controller.sources;
    final filtered = switch (_filter) {
      1 => all.where((s) => s.format == SourceFormat.musicfree).toList(),
      2 => all.where((s) => s.format == SourceFormat.lx).toList(),
      3 => all.where((s) => s.enabled).toList(),
      _ => all,
    };

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PageHeader(
              title: '数据源',
              subtitle: 'MusicFree 与 LXMUSIC 数据源',
              leading: IconCircleButton(
                icon: Icons.arrow_back_rounded,
                size: 40,
                tooltip: '返回',
                onTap: () => Navigator.of(context).maybePop(),
              ),
              actions: [
                PrimaryButton(
                  label: '导入数据源',
                  icon: Icons.add_rounded,
                  onTap: controller.isImporting ? null : () => _showImportSheet(context),
                ),
              ],
            ),
            _SummaryCard(controller: controller),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterPill(label: '全部', count: '${all.length}', selected: _filter == 0, onTap: () => setState(() => _filter = 0)),
                FilterPill(label: 'MusicFree', count: '${controller.musicFreeCount}', selected: _filter == 1, onTap: () => setState(() => _filter = 1)),
                FilterPill(label: 'LXMUSIC', count: '${controller.lxCount}', selected: _filter == 2, onTap: () => setState(() => _filter = 2)),
                FilterPill(label: '已启用', count: '${controller.enabledCount}', selected: _filter == 3, onTap: () => setState(() => _filter = 3)),
              ],
            ),
            if (controller.isImporting) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: BoxDecoration(
                  color: AppColors.purpleSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.purple.withOpacity(0.22)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.purple)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            controller.importingLabel.isEmpty ? '正在处理…' : controller.importingLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(color: AppColors.purple, fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (controller.importTotal > 0)
                          Text(
                            '${(controller.importProgress * 100).round()}%',
                            style: AppText.caption.copyWith(color: AppColors.purple, fontWeight: FontWeight.w800, fontSize: 12.5),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: controller.importTotal > 0 ? controller.importProgress : null,
                        minHeight: 5,
                        backgroundColor: AppColors.surface.withOpacity(0.7),
                        valueColor: AlwaysStoppedAnimation(AppColors.purple),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        if (controller.importCurrent.isNotEmpty)
                          Expanded(
                            child: Text(
                              '当前：${controller.importCurrent}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption.copyWith(fontSize: 11, color: AppColors.inkSoft),
                            ),
                          )
                        else
                          const Spacer(),
                        if (controller.importTotal > 0)
                          Text(
                            '成功 ${controller.importSuccessCount} · 失败 ${controller.importFailedCount} · ${controller.importDone}/${controller.importTotal}',
                            style: AppText.caption.copyWith(fontSize: 11, color: AppColors.sub, fontWeight: FontWeight.w600),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (controller.isLoading)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator(color: AppColors.accent)),
              )
            else if (filtered.isEmpty)
              SoftCard(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: EmptyState(
                  icon: Icons.hub_outlined,
                  title: all.isEmpty ? '还没有数据源' : '这个分类下暂无数据源',
                  message: all.isEmpty
                      ? '导入 MusicFree 插件（.js）或 LXMUSIC 自定义源，即可扩展在线搜索与播放能力。所有脚本仅保存在本机。'
                      : '切换筛选条件，或导入新的数据源。',
                  action: PrimaryButton(label: '导入数据源', icon: Icons.add_rounded, onTap: () => _showImportSheet(context)),
                ),
              )
            else
              LayoutBuilder(builder: (context, constraints) {
                final cols = constraints.maxWidth >= 1060 ? 2 : 1;
                const spacing = 16.0;
                final width = (constraints.maxWidth - spacing * (cols - 1)) / cols;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: filtered.map((entry) => SizedBox(width: width, child: _SourceCard(entry: entry))).toList(),
                );
              }),
          ],
        ),
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final SourceController controller;
  const _SummaryCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF272735), Color(0xFF16161E)],
        ),
        boxShadow: AppShadows.floating,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -60,
            top: -80,
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [AppColors.purple.withOpacity(0.5), AppColors.purple.withOpacity(0.0)]),
              ),
            ),
          ),
          Positioned(
            left: 100,
            bottom: -130,
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [const Color(0xFF0E9F8A).withOpacity(0.4), const Color(0xFF0E9F8A).withOpacity(0.0)]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
            child: LayoutBuilder(builder: (context, constraints) {
              final compact = constraints.maxWidth < 560;
              final title = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.shield_outlined, size: 15, color: Color(0xFFB9F3E8)),
                      const SizedBox(width: 6),
                      Text('LOCAL SANDBOX · QUICKJS', style: AppText.label.copyWith(color: const Color(0xFFB9F3E8), fontSize: 10.5)),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text('把音乐的选择权，交还给你', style: AppText.h2.copyWith(color: Colors.white, fontSize: compact ? 19 : 21)),
                  const SizedBox(height: 5),
                  Text(
                    '支持 MusicFree 的 module.exports 插件与 LXMUSIC 的 globalThis.lx 事件脚本，自动识别格式，导入后即可启用。',
                    style: TextStyle(fontSize: 12.5, height: 1.5, color: Colors.white.withOpacity(0.62), fontWeight: FontWeight.w500),
                  ),
                ],
              );
              final stats = Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _SummaryStat(value: '${controller.enabledCount}', label: '已启用', color: AppColors.accent),
                  _SummaryStat(value: '${controller.musicFreeCount}', label: 'MusicFree', color: const Color(0xFFA99BFF)),
                  _SummaryStat(value: '${controller.lxCount}', label: 'LXMUSIC', color: const Color(0xFF5BE0CB)),
                ],
              );
              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, const SizedBox(height: 16), stats],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 18),
                  stats,
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _SummaryStat extends StatelessWidget {
  final String value;
  final String label;
  final Color color;
  const _SummaryStat({required this.value, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 82,
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        children: [
          Text(value, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color, height: 1.1)),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white.withOpacity(0.62))),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  final SourceEntry entry;
  const _SourceCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SourceController>();
    final testing = controller.isTesting(entry.id);
    final isMf = entry.format == SourceFormat.musicfree;

    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 12),
      radius: 22,
      onTap: () => _openDetail(context, entry.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SourceLogo(entry: entry, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.h3.copyWith(fontSize: 16.5)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${entry.format.label} · v${entry.version}${entry.author.isNotEmpty ? ' · ${entry.author}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Transform.scale(
                scale: 0.86,
                child: Switch.adaptive(
                  value: entry.enabled,
                  onChanged: (v) async {
                    await controller.toggleSource(entry.id, v);
                    if (context.mounted) showLuneSnack(context, v ? '已启用「${entry.name}」' : '已停用「${entry.name}」');
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            entry.description.isNotEmpty ? entry.description : entry.format.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(fontSize: 13, height: 1.5, color: AppColors.sub),
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (entry.canSearch) TagBadge(label: '搜索', color: AppColors.purple, icon: Icons.search_rounded),
              if (entry.canResolve) TagBadge(label: isMf ? '解析' : 'musicUrl', color: AppColors.green, icon: Icons.link_rounded),
              if (entry.canLyric) TagBadge(label: '歌词', color: AppColors.blue, icon: Icons.lyrics_rounded),
              if (!isMf)
                ...entry.lxSources.take(4).map((s) => TagBadge(label: s.key, color: const Color(0xFF0E9F8A)))
              else
                ...entry.searchTypes.where((t) => t != 'music').take(3).map((t) => TagBadge(label: t, color: AppColors.blue)),
              if (entry.sizeBytes > 0) TagBadge(label: formatBytes(entry.sizeBytes), color: AppColors.sub, icon: Icons.description_outlined),
            ],
          ),
          if (entry.hasError) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(10)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.error_outline_rounded, size: 15, color: Color(0xFFD93A3F)),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      entry.lastError!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(color: const Color(0xFFB3261E), fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Divider(height: 1, color: AppColors.lineSoft),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: !entry.enabled ? AppColors.faint : (entry.hasError ? AppColors.amber : AppColors.green),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  !entry.enabled ? '已停用' : (entry.hasError ? '上次运行出现问题' : (entry.lastCheckedAtMs != null ? '运行正常 · ${formatDate(DateTime.fromMillisecondsSinceEpoch(entry.lastCheckedAtMs!))}检查' : '已启用 · 待运行')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              _SmallAction(
                label: testing ? '测试中' : '测试',
                icon: Icons.play_circle_outline_rounded,
                loading: testing,
                onTap: testing ? null : () => _testSource(context, entry),
              ),
              const SizedBox(width: 4),
              _SmallAction(
                label: '详情',
                icon: Icons.chevron_right_rounded,
                trailingIcon: true,
                onTap: () => _openDetail(context, entry.id),
              ),
              const SizedBox(width: 2),
              Tooltip(
                message: '删除数据源',
                child: IconCircleButton(
                  icon: Icons.delete_outline_rounded,
                  size: 32,
                  iconSize: 17,
                  background: Colors.transparent,
                  foreground: AppColors.faint,
                  onTap: () => _confirmDelete(context, entry),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SmallAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool trailingIcon;
  final bool loading;
  final VoidCallback? onTap;
  const _SmallAction({required this.label, required this.icon, this.trailingIcon = false, this.loading = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(10)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!trailingIcon) ...[
              if (loading)
                SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8, color: AppColors.sub))
              else
                Icon(icon, size: 15, color: AppColors.inkSoft),
              const SizedBox(width: 4),
            ],
            Text(label, style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
            if (trailingIcon) ...[const SizedBox(width: 1), Icon(icon, size: 16, color: AppColors.sub)],
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- Interactions

Future<void> _openDetail(BuildContext context, String id) {
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SourceDetailScreen(sourceId: id)));
}

Future<void> _testSource(BuildContext context, SourceEntry entry) async {
  final controller = context.read<SourceController>();
  final result = await controller.testSource(entry.id);
  if (context.mounted) {
    showLuneSnack(context, result.ok ? '${entry.name}：${result.message}' : '测试未通过：${result.message}', success: result.ok, error: !result.ok);
  }
}

Future<void> _confirmDelete(BuildContext context, SourceEntry entry) async {
  final controller = context.read<SourceController>();
  final ok = await showConfirmDialog(
    context,
    title: '删除数据源？',
    message: '「${entry.name}」的脚本、变量配置和运行日志会一并删除，且无法恢复。',
    confirmLabel: '删除',
    destructive: true,
  );
  if (!ok) return;
  await controller.deleteSource(entry.id);
  if (context.mounted) showLuneSnack(context, '已删除「${entry.name}」');
}

Future<void> _showImportSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) {
      Widget option(IconData icon, Color color, String title, String subtitle, VoidCallback onTap) {
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.of(ctx).pop();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(13)),
                  child: Icon(icon, color: color, size: 21),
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
                Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
              ],
            ),
          ),
        );
      }

      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2))),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
                child: Text('导入数据源', style: AppText.h2.copyWith(fontSize: 19)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Text('支持 MusicFree 插件与 LXMUSIC 自定义源（.js / .json）', style: AppText.caption.copyWith(height: 1.45)),
              ),
              option(Icons.folder_open_rounded, AppColors.accent, '选择文件导入', '支持 .js / .json，可一次选择多个文件', () => _pickFiles(ctx)),
              option(Icons.link_rounded, AppColors.blue, '通过链接导入', '填写 JS 直链或 JSON 订阅地址', () => _importFromLink(ctx)),
              option(Icons.code_rounded, AppColors.purple, '粘贴脚本', '直接粘贴脚本代码，校验通过后保存', () => _importFromScript(ctx)),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _pickFiles(BuildContext context) async {
  final controller = context.read<SourceController>();
  try {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const ['js', 'json', 'txt'],
      withData: false,
    );
    if (result == null) return;
    final paths = result.files.map((f) => f.path).whereType<String>().toList();
    if (paths.isEmpty) {
      if (context.mounted) showLuneSnack(context, '没有选择可读取的脚本文件', error: true);
      return;
    }
    final outcome = await controller.importFiles(paths);
    if (context.mounted) _showOutcome(context, outcome);
  } catch (e) {
    if (context.mounted) showLuneSnack(context, '导入失败：$e', error: true);
  }
}

Future<void> _importFromLink(BuildContext context) async {
  final controller = context.read<SourceController>();
  final url = await showTextInputDialog(
    context,
    title: '通过链接导入',
    message: '支持 JS 脚本直链，或包含插件地址的 JSON 订阅。',
    hint: 'https://example.com/plugin.js',
    confirmLabel: '导入',
  );
  if (url == null || url.trim().isEmpty) return;
  final outcome = await controller.importFromUrl(url.trim());
  if (context.mounted) _showOutcome(context, outcome);
}

Future<void> _importFromScript(BuildContext context) async {
  final controller = context.read<SourceController>();
  final text = await _showScriptPasteDialog(context);
  if (text == null || text.trim().isEmpty) return;
  final outcome = await controller.importScriptText(text, fileName: 'pasted_source.js');
  if (context.mounted) _showOutcome(context, outcome);
}

Future<String?> _showScriptPasteDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.35),
    builder: (_) => const _ScriptPasteDialog(),
  );
}

class _ScriptPasteDialog extends StatefulWidget {
  const _ScriptPasteDialog();

  @override
  State<_ScriptPasteDialog> createState() => _ScriptPasteDialogState();
}

class _ScriptPasteDialogState extends State<_ScriptPasteDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(24), boxShadow: AppShadows.floating),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('粘贴脚本', style: AppText.h3),
              const SizedBox(height: 4),
              Text('粘贴 MusicFree（module.exports）或 LXMUSIC（globalThis.lx）脚本，保存前会自动校验。', style: AppText.caption.copyWith(height: 1.45)),
              const SizedBox(height: 12),
              Container(
                height: 260,
                decoration: BoxDecoration(color: const Color(0xFF17171D), borderRadius: BorderRadius.circular(14)),
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  maxLines: null,
                  expands: true,
                  style: AppText.mono.copyWith(color: const Color(0xFFE8E8F0)),
                  decoration: InputDecoration(
                    hintText: '/**\n * @name 我的音源\n */\nmodule.exports = { ... }',
                    hintStyle: AppText.mono.copyWith(color: Colors.white24),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.all(14),
                  ),
                ),
              ),
              const SizedBox(height: 14),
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
                        onPressed: () => Navigator.of(context).pop(_controller.text),
                        style: TextButton.styleFrom(backgroundColor: AppColors.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                        child: Text('校验并导入', style: AppText.button.copyWith(color: Colors.white)),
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

void _showOutcome(BuildContext context, ImportOutcome outcome) {
  if (outcome.success && outcome.errors.isEmpty) {
    showLuneSnack(context, outcome.message, success: true);
    return;
  }
  final failed = outcome.failures.isNotEmpty
      ? outcome.failures
      : outcome.errors.map((e) => ImportFailure('导入项', e)).toList();
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.35),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(24), boxShadow: AppShadows.floating),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      outcome.success ? Icons.info_rounded : Icons.error_outline_rounded,
                      color: outcome.success ? AppColors.amber : const Color(0xFFD93A3F),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        outcome.success ? '部分导入完成' : '导入失败',
                        style: AppText.h3,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '成功 ${outcome.imported.length} 个 · 失败 ${failed.length} 个',
                  style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft),
                ),
                const SizedBox(height: 10),
                if (outcome.imported.isNotEmpty)
                  ...outcome.imported.map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle_rounded, size: 16, color: AppColors.green),
                            const SizedBox(width: 7),
                            Expanded(child: Text('${e.name} · ${e.format.label} v${e.version}', style: AppText.body.copyWith(fontSize: 13.5))),
                          ],
                        ),
                      )),
                if (failed.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  ...failed.map((f) => Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(10)),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(Icons.error_outline_rounded, size: 15, color: Color(0xFFD93A3F)),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(f.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: const Color(0xFFB3261E), height: 1.35)),
                                  const SizedBox(height: 2),
                                  Text(f.reason, style: AppText.caption.copyWith(color: const Color(0xFFB3261E), height: 1.4, fontSize: 11.5)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (outcome.failures.any((f) => f.retry != null)) ...[
                      Expanded(
                        child: SizedBox(
                          height: 42,
                          child: TextButton(
                            onPressed: () async {
                              final retry = outcome.retryableFailures;
                              Navigator.of(ctx).pop();
                              final controller = context.read<SourceController>();
                              final result = await controller.retryImportFailures(retry);
                              if (context.mounted) _showOutcome(context, result);
                            },
                            style: TextButton.styleFrom(backgroundColor: AppColors.accentSoft, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                            child: Text('重试失败项（${outcome.retryableFailures.length}）', style: AppText.button.copyWith(color: AppColors.accentDeep)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: SizedBox(
                        height: 42,
                        child: TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          style: TextButton.styleFrom(backgroundColor: AppColors.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                          child: Text('知道了', style: AppText.button.copyWith(color: Colors.white)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------- Detail screen

class SourceDetailScreen extends StatefulWidget {
  final String sourceId;
  const SourceDetailScreen({super.key, required this.sourceId});

  @override
  State<SourceDetailScreen> createState() => _SourceDetailScreenState();
}

class _SourceDetailScreenState extends State<SourceDetailScreen> {
  String? _script;
  bool _scriptLoading = true;
  late Map<String, String> _vars;
  bool _varsInitialized = false;
  final Map<String, TextEditingController> _varControllers = {};

  @override
  void initState() {
    super.initState();
    _vars = {};
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadScript());
  }

  @override
  void dispose() {
    for (final c in _varControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadScript() async {
    final controller = context.read<SourceController>();
    final entry = controller.byId(widget.sourceId);
    if (entry == null) return;
    final text = await controller.readScript(entry);
    if (!mounted) return;
    setState(() {
      _script = text;
      _scriptLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SourceController>();
    final entry = controller.byId(widget.sourceId);
    final padding = pagePadding(context);
    if (entry == null) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.hub_outlined, size: 42, color: AppColors.faint),
                const SizedBox(height: 12),
                Text('数据源已不存在', style: AppText.h3),
                const SizedBox(height: 14),
                SecondaryButton(label: '返回', onTap: () => Navigator.of(context).maybePop()),
              ],
            ),
          ),
        ),
      );
    }
    if (!_varsInitialized) {
      _vars = Map<String, String>.from(entry.variables);
      _varsInitialized = true;
    }
    final logs = controller.logsFor(entry.id);
    final testing = controller.isTesting(entry.id);
    final color = formatColor(entry.format);
    final isMf = entry.format == SourceFormat.musicfree;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 980,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconCircleButton(icon: Icons.arrow_back_rounded, size: 40, tooltip: '返回', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 12),
                    Expanded(child: Text('数据源详情', style: AppText.h3)),
                    SecondaryButton(
                      label: testing ? '测试中…' : '运行测试',
                      icon: Icons.play_circle_outline_rounded,
                      height: 40,
                      onTap: testing ? null : () => _testSource(context, entry),
                    ),
                    const SizedBox(width: 8),
                    IconCircleButton(
                      icon: Icons.delete_outline_rounded,
                      size: 40,
                      foreground: const Color(0xFFE5484D),
                      tooltip: '删除数据源',
                      onTap: () async {
                        await _confirmDelete(context, entry);
                        if (context.mounted && controller.byId(entry.id) == null) {
                          Navigator.of(context).maybePop();
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SoftCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SourceLogo(entry: entry, size: 64),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Text(entry.name, style: AppText.h2),
                                    TagBadge(label: entry.format.label, color: color, filled: true),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '版本 ${entry.version}${entry.author.isNotEmpty ? ' · ${entry.author}' : ''} · 导入于 ${formatDate(DateTime.fromMillisecondsSinceEpoch(entry.importedAtMs))}',
                                  style: AppText.caption,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            children: [
                              Transform.scale(
                                scale: 0.9,
                                child: Switch.adaptive(
                                  value: entry.enabled,
                                  onChanged: (v) async {
                                    await controller.toggleSource(entry.id, v);
                                    if (context.mounted) showLuneSnack(context, v ? '已启用「${entry.name}」' : '已停用「${entry.name}」');
                                  },
                                ),
                              ),
                              Text(entry.enabled ? '已启用' : '已停用', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: entry.enabled ? AppColors.green : AppColors.sub)),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        entry.description.isNotEmpty ? entry.description : entry.format.description,
                        style: AppText.bodyMuted.copyWith(height: 1.55),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          TagBadge(label: entry.fileName, color: AppColors.sub, icon: Icons.description_outlined),
                          if (entry.sizeBytes > 0) TagBadge(label: formatBytes(entry.sizeBytes), color: AppColors.sub, icon: Icons.data_usage_rounded),
                          TagBadge(label: 'QuickJS 沙箱', color: AppColors.green, icon: Icons.shield_outlined),
                          if (entry.homepage.isNotEmpty) TagBadge(label: entry.homepage, color: AppColors.blue, icon: Icons.link_rounded),
                        ],
                      ),
                      if (entry.hasError) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.error_outline_rounded, size: 18, color: Color(0xFFD93A3F)),
                              const SizedBox(width: 8),
                              Expanded(child: Text(entry.lastError!, style: AppText.caption.copyWith(color: const Color(0xFFB3261E), fontWeight: FontWeight.w600, height: 1.45))),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _sectionCard(
                  title: '能力与协议',
                  icon: Icons.tune_rounded,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isMf) ...[
                        _kv('协议', 'MusicFree 插件（CommonJS module.exports）'),
                        const SizedBox(height: 10),
                        Text('已导出方法', style: AppText.label),
                        const SizedBox(height: 7),
                        Wrap(spacing: 6, runSpacing: 6, children: entry.methods.map((m) => TagBadge(label: m, color: AppColors.purple)).toList()),
                        const SizedBox(height: 12),
                        Text('支持的搜索类型', style: AppText.label),
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: (entry.searchTypes.isEmpty ? const ['music', 'playlist', 'album', 'artist'] : entry.searchTypes)
                              .map((t) => TagBadge(label: t, color: AppColors.blue))
                              .toList(),
                        ),
                      ] else ...[
                        _kv('协议', 'LXMUSIC 自定义源（globalThis.lx 事件机制）'),
                        const SizedBox(height: 12),
                        Text('声明的音源（${entry.lxSources.length}）', style: AppText.label),
                        const SizedBox(height: 8),
                        ...entry.lxSources.map((s) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12)),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      TagBadge(label: s.key, color: const Color(0xFF0E9F8A), filled: true),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(s.name, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5))),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      ...s.actions.map((a) => TagBadge(label: a, color: AppColors.inkSoft)),
                                      if (s.qualitys.isNotEmpty) TagBadge(label: s.qualitys.join(' / '), color: AppColors.blue),
                                    ],
                                  ),
                                ],
                              ),
                            )),
                      ],
                    ],
                  ),
                ),
                if (entry.userVariables.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _sectionCard(
                    title: '插件变量',
                    icon: Icons.tune_rounded,
                    trailing: PrimaryButton(
                      label: '保存变量',
                      height: 34,
                      onTap: () async {
                        await controller.updateVariables(entry.id, _vars);
                        if (context.mounted) {
                          showLuneSnack(context, '变量已保存，下次调用插件时生效', success: true);
                        }
                      },
                    ),
                    child: Column(
                      children: entry.userVariables.map((v) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(v.name.isNotEmpty ? v.name : v.key, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5)),
                              const SizedBox(height: 6),
                              Container(
                                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.line)),
                                child: TextField(
                                  onChanged: (val) {
                                    _vars[v.key] = val;
                                  },
                                  controller: _varControllers.putIfAbsent(v.key, () => TextEditingController(text: _vars[v.key] ?? '')),
                                  style: AppText.body.copyWith(fontSize: 14),
                                  decoration: InputDecoration(
                                    hintText: v.hint.isNotEmpty ? v.hint : '输入 ${v.key}',
                                    hintStyle: AppText.caption.copyWith(color: AppColors.faint),
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _sectionCard(
                  title: '运行日志',
                  icon: Icons.terminal_rounded,
                  trailing: TextButton(
                    onPressed: logs.isEmpty ? null : () => controller.clearLogs(entry.id),
                    style: TextButton.styleFrom(foregroundColor: AppColors.sub, padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    child: const Text('清空日志', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                  child: Container(
                    width: double.infinity,
                    height: 190,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: const Color(0xFF17171D), borderRadius: BorderRadius.circular(14)),
                    child: logs.isEmpty
                        ? Center(
                            child: Text(
                              '暂无日志。点击「运行测试」或播放歌曲后，脚本输出会显示在这里。',
                              textAlign: TextAlign.center,
                              style: AppText.caption.copyWith(color: Colors.white38, height: 1.5),
                            ),
                          )
                        : ListView.builder(
                            itemCount: logs.length,
                            itemBuilder: (context, index) {
                              final log = logs[index];
                              final c = switch (log.level) {
                                'error' => const Color(0xFFFF7A78),
                                'warn' => const Color(0xFFFFC56B),
                                'info' => const Color(0xFF8ED6FF),
                                _ => const Color(0xFFD7D7E0),
                              };
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: SelectableText.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(text: '${log.timeLabel}  ', style: AppText.mono.copyWith(color: Colors.white30, fontSize: 11.5)),
                                      TextSpan(text: log.message, style: AppText.mono.copyWith(color: c, fontSize: 11.5)),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 16),
                _sectionCard(
                  title: '脚本源码',
                  icon: Icons.code_rounded,
                  trailing: TagBadge(label: '只读 · ${entry.fileName}', color: AppColors.sub),
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 300),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFF17171D), borderRadius: BorderRadius.circular(14)),
                    child: _scriptLoading
                        ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54)))
                        : _script == null
                            ? Text('无法读取脚本文件', style: AppText.caption.copyWith(color: const Color(0xFFFF7A78)))
                            : SingleChildScrollView(
                                child: SelectableText(
                                  _script!.length > 16000 ? '${_script!.substring(0, 16000)}\n\n// … 已截断预览，完整脚本已保存在本地' : _script!,
                                  style: AppText.mono.copyWith(color: const Color(0xFFE3E3EC), fontSize: 11.5, height: 1.6),
                                ),
                              ),
                  ),
                ),
                const SizedBox(height: 18),
                Center(
                  child: TextButton.icon(
                    onPressed: () async {
                      await _confirmDelete(context, entry);
                      if (context.mounted && controller.byId(entry.id) == null) {
                        Navigator.of(context).maybePop();
                      }
                    },
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFE5484D)),
                    label: const Text('删除这个数据源', style: TextStyle(color: Color(0xFFE5484D), fontWeight: FontWeight.w700, fontSize: 13.5)),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 48, child: Text(k, style: AppText.label.copyWith(fontSize: 12))),
        const SizedBox(width: 10),
        Expanded(child: Text(v, style: AppText.body.copyWith(fontSize: 13.5))),
      ],
    );
  }

  Widget _sectionCard({required String title, required IconData icon, required Widget child, Widget? trailing}) {
    return SoftCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.sub),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: AppText.h3.copyWith(fontSize: 16))),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
