import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_info.dart';
import '../services/error_log_service.dart';
import '../services/settings_controller.dart';
import '../services/share_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 系统日志页：开关默认关闭，开启后记录系统使用、数据源加载、
/// 系统崩溃与同步日志，可筛选、导出、分享或清空。
class ErrorLogScreen extends StatefulWidget {
  const ErrorLogScreen({super.key});

  @override
  State<ErrorLogScreen> createState() => _ErrorLogScreenState();
}

class _ErrorLogScreenState extends State<ErrorLogScreen> {
  ErrorLogCategory? _filter;
  String _device = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    SystemInfo.load().then((info) {
      if (!mounted || info.isEmpty) return;
      final model = '${info['manufacturer'] ?? ''} ${info['model'] ?? ''}'.trim();
      final release = info['androidRelease'] ?? '';
      final sdk = info['sdkInt'] ?? '';
      final label = [
        if (model.isNotEmpty) model,
        if (release.isNotEmpty) 'Android $release',
        if (sdk.isNotEmpty) 'SDK $sdk',
      ].join(' · ');
      if (label.isNotEmpty) setState(() => _device = label);
    });
  }

  Color _colorFor(ErrorLogCategory? c) {
    switch (c) {
      case ErrorLogCategory.usage:
        return AppColors.blue;
      case ErrorLogCategory.source:
        return AppColors.purple;
      case ErrorLogCategory.crash:
        return AppColors.danger;
      case ErrorLogCategory.sync:
        return AppColors.green;
      case null:
        return AppColors.accent;
    }
  }

  Color _levelColor(String level) {
    switch (level) {
      case 'info':
        return AppColors.green;
      case 'warn':
        return AppColors.amber;
      default:
        return AppColors.danger;
    }
  }

  String _buildReport(List<ErrorLogEntry> visible) => ErrorLogService.buildExportText(
        entries: visible,
        version: AppInfo.version,
        device: _device,
      );

  Future<void> _shareLogs(List<ErrorLogEntry> visible) async {
    if (_busy) return;
    if (visible.isEmpty) {
      showLuneSnack(context, '还没有可分享的日志');
      return;
    }
    setState(() => _busy = true);
    try {
      final text = _buildReport(visible);
      final file = await LuneShareService.writeTempShareFile(ErrorLogService.exportFileName(), text);
      final ok = await LuneShareService.share(
        subject: 'LuneMusic 系统日志',
        text: 'LuneMusic 系统日志（${visible.length} 条）',
        filePath: file.path,
        mimeType: 'text/plain',
      );
      if (!mounted) return;
      if (ok) {
        showLuneSnack(context, '已调起系统分享，可选择任意应用发送日志文件', success: true, icon: Icons.share_rounded);
      } else {
        showLuneSnack(context, '无法调起系统分享，可改用「导出日志」保存到本地', error: true);
      }
    } catch (_) {
      if (mounted) showLuneSnack(context, '分享日志失败，请稍后重试或改用「导出日志」', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportLogs(List<ErrorLogEntry> visible) async {
    if (_busy) return;
    if (visible.isEmpty) {
      showLuneSnack(context, '还没有可导出的日志');
      return;
    }
    setState(() => _busy = true);
    try {
      final text = _buildReport(visible);
      final saved = await FilePicker.platform.saveFile(
        dialogTitle: '导出日志文件',
        fileName: ErrorLogService.exportFileName(),
        type: FileType.custom,
        allowedExtensions: const ['txt'],
        bytes: Uint8List.fromList(utf8.encode(text)),
      );
      if (!mounted) return;
      if (saved == null) return;
      showLuneSnack(context, '日志已导出：$saved', success: true, icon: Icons.file_download_done_rounded);
    } catch (_) {
      if (mounted) showLuneSnack(context, '导出日志失败，请稍后重试', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final logs = context.watch<ErrorLogService>();
    final settings = context.watch<SettingsController>();
    final padding = pagePadding(context);
    final enabled = settings.errorLogEnabled;
    final all = logs.entries;
    final visible = _filter == null ? all : all.where((e) => e.category == _filter!.name).toList();

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 780,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconCircleButton(icon: Icons.arrow_back_rounded, size: 40, tooltip: '返回', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 12),
                    Text('系统日志', style: AppText.h3),
                    const Spacer(),
                    IconCircleButton(
                      icon: Icons.share_rounded,
                      size: 38,
                      tooltip: '分享日志',
                      onTap: () => _shareLogs(visible),
                    ),
                    const SizedBox(width: 8),
                    IconCircleButton(
                      icon: Icons.file_download_outlined,
                      size: 38,
                      tooltip: '导出日志文件',
                      onTap: () => _exportLogs(visible),
                    ),
                    const SizedBox(width: 8),
                    IconCircleButton(
                      icon: Icons.delete_outline_rounded,
                      size: 38,
                      tooltip: '清空日志',
                      onTap: () async {
                        if (all.isEmpty) return;
                        await logs.clear();
                        if (context.mounted) showLuneSnack(context, '日志已清空');
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _group([
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(color: AppColors.amber.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
                          child: Icon(Icons.report_problem_outlined, size: 18, color: AppColors.amber),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('开启系统日志', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(
                                enabled
                                    ? '已开启 · 记录系统使用、数据源加载、系统崩溃与同步日志（最多保留 ${ErrorLogService.maxEntries} 条）'
                                    : '已关闭（默认）· 开启后才会记录，日志只保存在本机',
                                style: AppText.caption.copyWith(height: 1.4),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: enabled,
                          onChanged: (v) async {
                            await settings.setErrorLogEnabled(v);
                            if (context.mounted) {
                              showLuneSnack(context, v ? '已开启系统日志' : '已关闭系统日志，已有记录保留', success: v);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterPill(
                      label: '全部 ${all.length}',
                      selected: _filter == null,
                      onTap: () => setState(() => _filter = null),
                    ),
                    for (final c in ErrorLogCategory.values)
                      FilterPill(
                        label: '${c.label} ${all.where((e) => e.category == c.name).length}',
                        selected: _filter == c,
                        onTap: () => setState(() => _filter = _filter == c ? null : c),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                if (visible.isEmpty)
                  SoftCard(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
                    radius: 20,
                    child: Row(
                      children: [
                        Icon(Icons.receipt_long_rounded, size: 22, color: AppColors.faint),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            enabled
                                ? '还没有${_filter == null ? '' : '「${_filter!.label}」相关的'}日志记录，进行对应操作或出现错误后会显示在这里。'
                                : '系统日志默认关闭。开启后才会记录系统使用、数据源加载、系统崩溃与同步日志。',
                            style: AppText.caption.copyWith(fontSize: 12.5, height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  SoftCard(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                    radius: 20,
                    child: Column(
                      children: [
                        for (var i = 0; i < visible.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: AppColors.lineSoft),
                          _LogTile(entry: visible[i], categoryColor: _colorFor(visible[i].categoryEnum), levelColor: _levelColor(visible[i].level)),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16, color: AppColors.sub),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '日志仅用于排查问题：记录系统使用情况（启动、前后台切换、播放开始与加载失败重试等）、数据源加载与解析结果、应用未捕获的崩溃信息，以及一起听同步异常。日志不会上传到任何服务器，可通过右上角导出为文本文件或直接分享，也可随时清空。',
                          style: TextStyle(fontSize: 12.5, height: 1.55, color: AppColors.sub, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _group(List<Widget> children) => SoftCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        radius: 20,
        child: Column(children: children),
      );
}

class _LogTile extends StatefulWidget {
  final ErrorLogEntry entry;
  final Color categoryColor;
  final Color levelColor;
  const _LogTile({required this.entry, required this.categoryColor, required this.levelColor});

  @override
  State<_LogTile> createState() => _LogTileState();
}

class _LogTileState extends State<_LogTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final hasDetail = e.detail.isNotEmpty;
    return InkWell(
      onTap: hasDetail ? () => setState(() => _expanded = !_expanded) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: widget.categoryColor.withOpacity(0.13), borderRadius: BorderRadius.circular(7)),
                  child: Text(e.categoryLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: widget.categoryColor)),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: widget.levelColor),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(e.formattedTime, style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.faint)),
                ),
                if (hasDetail) Icon(_expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: AppColors.faint),
              ],
            ),
            const SizedBox(height: 5),
            Text(e.message, style: AppText.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.4)),
            if (hasDetail && _expanded) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.lineSoft)),
                child: Text(e.detail, style: AppText.mono.copyWith(fontSize: 11.5, color: AppColors.sub)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
