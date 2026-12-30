import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 自定义主题工作室：上方为实时预览区，下方为设置区（名称、深浅底色、背景与配色）。
/// 支持保存后应用到全局、导出备份（复制 JSON 到剪贴板）与从剪贴板导入恢复。
class ThemeStudioScreen extends StatefulWidget {
  const ThemeStudioScreen({super.key});

  @override
  State<ThemeStudioScreen> createState() => _ThemeStudioScreenState();
}

class _ThemeStudioScreenState extends State<ThemeStudioScreen> {
  late CustomTheme _draft;
  late final TextEditingController _nameCtrl;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final settings = context.read<SettingsController>();
    final active = settings.activeCustomTheme;
    _draft = active != null
        ? active.copyWith()
        : (settings.customThemes.isNotEmpty
            ? settings.customThemes.last.copyWith()
            : CustomTheme.starter(dark: settings.themeMode == AppThemeMode.dark || AppColors.isDark));
    _nameCtrl = TextEditingController(text: _draft.name);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _update(CustomTheme next) {
    setState(() => _draft = next);
  }

  Future<void> _saveAndApply() async {
    final settings = context.read<SettingsController>();
    final name = _nameCtrl.text.trim();
    _draft.name = name.isEmpty ? '我的主题' : name;
    await settings.saveAndApplyCustomTheme(_draft.copyWith());
    if (!mounted) return;
    showLuneSnack(context, '已保存并应用自定义主题「${_draft.name}」', success: true, icon: Icons.palette_rounded);
  }

  Future<void> _resetDraft() async {
    final starter = CustomTheme.starter(dark: _draft.dark, name: _draft.name);
    _nameCtrl.text = starter.name;
    setState(() => _draft = starter);
    if (!mounted) return;
    showLuneSnack(context, '已还原为默认${_draft.dark ? '深色' : '浅色'}配色，点击「保存并应用」生效');
  }

  Future<void> _export() async {
    final settings = context.read<SettingsController>();
    final payload = {
      'type': 'lune_custom_themes',
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'activeId': settings.customThemeId ?? '',
      'themes': settings.customThemes.map((t) => t.toJson()).toList(),
    };
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(payload)));
    if (!mounted) return;
    showLuneSnack(
      context,
      settings.customThemes.isEmpty ? '暂无已保存的自定义主题，先点击「保存并应用」再导出' : '已导出 ${settings.customThemes.length} 个主题的备份到剪贴板',
      success: settings.customThemes.isNotEmpty,
      icon: Icons.copy_rounded,
    );
  }

  Future<void> _import() async {
    final settings = context.read<SettingsController>();
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = (data?.text ?? '').trim();
    if (raw.isEmpty) {
      if (mounted) showLuneSnack(context, '剪贴板里没有可导入的主题备份', error: true);
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      final themes = <CustomTheme>[];
      String? activeId;
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        final list = map['themes'];
        if (list is List) {
          for (final item in list) {
            if (item is Map) {
              final t = CustomTheme.fromJson(Map<String, dynamic>.from(item));
              if (t != null) themes.add(t);
            }
          }
          final a = map['activeId']?.toString();
          if (a != null && a.isNotEmpty) activeId = a;
        } else {
          final t = CustomTheme.fromJson(map);
          if (t != null) themes.add(t);
        }
      } else if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            final t = CustomTheme.fromJson(Map<String, dynamic>.from(item));
            if (t != null) themes.add(t);
          }
        }
      }
      if (themes.isEmpty) {
        if (mounted) showLuneSnack(context, '备份内容里没有识别到自定义主题', error: true);
        return;
      }
      final count = await settings.importCustomThemes(themes, activeId: activeId);
      if (!mounted) return;
      setState(() {
        _draft = themes.first.copyWith();
        _nameCtrl.text = _draft.name;
      });
      showLuneSnack(context, '已导入 $count 个自定义主题', success: true, icon: Icons.download_done_rounded);
    } catch (_) {
      if (mounted) showLuneSnack(context, '备份内容格式不正确，无法导入', error: true);
    }
  }

  Future<void> _pickColor({
    required String title,
    required int current,
    required ValueChanged<int> onPicked,
  }) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.3),
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (_) => _ColorPickerSheet(title: title, current: current),
    );
    if (picked != null) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final padding = pagePadding(context);
    final saved = settings.customThemes;
    final applied = settings.customThemeId == _draft.id;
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
                    Text('自定义主题', style: AppText.h3),
                    const Spacer(),
                    IconCircleButton(icon: Icons.file_download_outlined, size: 38, tooltip: '导出备份到剪贴板', onTap: _export),
                    const SizedBox(width: 8),
                    IconCircleButton(icon: Icons.file_upload_outlined, size: 38, tooltip: '从剪贴板导入备份', onTap: _import),
                  ],
                ),
                const SizedBox(height: 16),
                // ------------------------------------------------ Preview area
                _groupTitle('预览'),
                _ThemePreview(theme: _draft, applied: applied),
                const SizedBox(height: 22),
                // ---------------------------------------------- Settings area
                _groupTitle('设置'),
                _group([
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('主题名称', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.line)),
                          child: TextField(
                            controller: _nameCtrl,
                            maxLength: 20,
                            style: AppText.body.copyWith(fontSize: 14),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: '给主题起个名字',
                              hintStyle: TextStyle(color: AppColors.faint, fontSize: 14),
                              border: InputBorder.none,
                            ),
                            onChanged: (v) => _draft.name = v.trim().isEmpty ? '我的主题' : v.trim(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _iconBox(Icons.contrast_rounded, AppColors.blue),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('底色模式', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text('决定卡片阴影、状态栏与默认辅助色的深浅', style: AppText.caption.copyWith(height: 1.4)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SegmentedControl<bool>(
                          expand: true,
                          selected: _draft.dark,
                          onChanged: (v) => _update(_draft.copyWith(dark: v)),
                          items: const [
                            (value: false, label: '浅色底', icon: Icons.light_mode_rounded),
                            (value: true, label: '深色底', icon: Icons.dark_mode_rounded),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _divider(),
                  _colorRow('背景色', '页面与列表的底色', _draft.bg, (c) => _update(_draft.copyWith(bg: c))),
                  _divider(),
                  _colorRow('卡片色', '软卡片、弹窗与导航栏底色', _draft.surface, (c) => _update(_draft.copyWith(surface: c))),
                  _divider(),
                  _colorRow('文字色', '标题与正文的主色', _draft.ink, (c) => _update(_draft.copyWith(ink: c))),
                  _divider(),
                  _colorRow('主题色', '按钮、选中态与进度条强调色', _draft.accent, (c) => _update(_draft.copyWith(accent: c))),
                  _divider(),
                  _colorRow('辅助色', '渐变终点与次级强调色', _draft.accentWarm, (c) => _update(_draft.copyWith(accentWarm: c))),
                ]),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: SecondaryButton(label: '还原默认', icon: Icons.restart_alt_rounded, height: 44, onTap: _resetDraft),
                    ),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: PrimaryButton(label: applied ? '已应用 · 重新保存' : '保存并应用', icon: Icons.check_rounded, height: 44, onTap: _saveAndApply)),
                  ],
                ),
                if (saved.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  _groupTitle('我的主题（${saved.length}）'),
                  _group([
                    for (var i = 0; i < saved.length; i++) ...[
                      if (i > 0) _divider(),
                      _SavedThemeRow(
                        theme: saved[i],
                        active: settings.customThemeId == saved[i].id,
                        onEdit: () {
                          setState(() {
                            _draft = saved[i].copyWith();
                            _nameCtrl.text = _draft.name;
                          });
                        },
                        onApply: () async {
                          await settings.applyCustomTheme(saved[i].id);
                          if (!mounted) return;
                          showLuneSnack(context, '已应用「${saved[i].name}」', success: true);
                        },
                        onDelete: () async {
                          await settings.deleteCustomTheme(saved[i].id);
                          if (!mounted) return;
                          showLuneSnack(context, '已删除「${saved[i].name}」');
                        },
                      ),
                    ],
                  ]),
                ],
                if (settings.customThemeId != null) ...[
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: () async {
                        await settings.applyCustomTheme(null);
                        if (mounted) showLuneSnack(context, '已退出自定义主题，恢复内置主题');
                      },
                      child: Text('恢复内置主题（${settings.themeMode.label} · ${accentById(settings.accentId).label}）', style: AppText.caption.copyWith(color: AppColors.accentDeep, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16, color: AppColors.sub),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '导出的备份会复制到剪贴板（JSON 文本），保存到备忘录或文件里即可备份；在另一台设备打开本页点击右上角「导入」即可恢复。切换回内置主题模式或主题色时会自动退出自定义主题。',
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

  Widget _colorRow(String title, String subtitle, int value, ValueChanged<int> onPicked) {
    return InkWell(
      onTap: () => _pickColor(title: title, current: value, onPicked: onPicked),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Color(value),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: AppColors.line),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppText.caption.copyWith(height: 1.4)),
                ],
              ),
            ),
            Text(_hex(value), style: AppText.mono.copyWith(fontSize: 11.5, color: AppColors.sub)),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
          ],
        ),
      ),
    );
  }

  Widget _groupTitle(String text) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Text(text, style: AppText.label.copyWith(fontSize: 12)),
      );

  Widget _group(List<Widget> children) => SoftCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        radius: 20,
        // 撑满容器宽度：所有分组卡片（主题模式 / 主题色 / 自定义主题…）保持
        // 与上方预览卡一致的宽度、边距与圆角。
        child: SizedBox(
          width: double.infinity,
          child: Column(children: children),
        ),
      );

  Widget _divider() => Padding(
        padding: const EdgeInsets.only(left: 56),
        child: Divider(height: 1, color: AppColors.lineSoft),
      );

  Widget _iconBox(IconData icon, Color color) => Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, size: 18, color: color),
      );
}

String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Live preview of the draft theme: background, cards, text, accent & warm.
class _ThemePreview extends StatelessWidget {
  final CustomTheme theme;
  final bool applied;
  const _ThemePreview({required this.theme, required this.applied});

  @override
  Widget build(BuildContext context) {
    final bg = theme.bgColor;
    final surface = theme.surfaceColor;
    final ink = theme.inkColor;
    final accent = theme.accentColor;
    final warm = theme.accentWarmColor;
    final sub = Color.lerp(ink, bg, 0.42)!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Color.lerp(surface, ink, 0.12)!),
        boxShadow: AppShadows.floating,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [accent, warm]),
                ),
                child: const Icon(Icons.music_note_rounded, size: 16, color: Colors.white),
              ),
              const SizedBox(width: 8),
              Text('Lune', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ink)),
              const Spacer(),
              if (applied)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: accent.withOpacity(0.16), borderRadius: BorderRadius.circular(10)),
                  child: Text('已应用', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: accent)),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: ink.withOpacity(0.07), borderRadius: BorderRadius.circular(10)),
                  child: Text('预览效果', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: sub)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Color.lerp(surface, ink, 0.10)!),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [accent, warm]),
                      ),
                      child: const Icon(Icons.album_rounded, size: 22, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('示例歌曲标题', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: ink)),
                          const SizedBox(height: 3),
                          Text('歌手名 · 专辑名', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: sub)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: LinearGradient(colors: [accent, warm]),
                      ),
                      child: const Text('播放', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Stack(
                    children: [
                      Container(height: 5, color: ink.withOpacity(0.10)),
                      FractionallySizedBox(
                        widthFactor: 0.58,
                        child: Container(
                          height: 5,
                          decoration: BoxDecoration(gradient: LinearGradient(colors: [accent, warm])),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: accent.withOpacity(0.14), borderRadius: BorderRadius.circular(12)),
                      child: Text('已选中标签', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: accent)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: ink.withOpacity(0.06), borderRadius: BorderRadius.circular(12)),
                      child: Text('普通标签', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: sub)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: warm.withOpacity(0.16), borderRadius: BorderRadius.circular(12)),
                      child: Text('辅助色标签', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: warm)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), gradient: LinearGradient(colors: [accent, warm])),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('迷你播放器预览', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ink)),
                      const SizedBox(height: 2),
                      Text('正在播放 · 歌词一句', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: sub)),
                    ],
                  ),
                ),
                Icon(Icons.skip_previous_rounded, size: 20, color: ink),
                const SizedBox(width: 10),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [accent, warm])),
                  child: const Icon(Icons.pause_rounded, size: 18, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Icon(Icons.skip_next_rounded, size: 20, color: ink),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedThemeRow extends StatelessWidget {
  final CustomTheme theme;
  final bool active;
  final VoidCallback onEdit;
  final VoidCallback onApply;
  final VoidCallback onDelete;
  const _SavedThemeRow({required this.theme, required this.active, required this.onEdit, required this.onApply, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [theme.accentColor, theme.accentWarmColor]),
                border: Border.all(color: theme.bgColor, width: 3),
                boxShadow: [BoxShadow(color: theme.accentColor.withOpacity(0.35), blurRadius: 8, offset: const Offset(0, 3))],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(theme.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w600))),
                      if (active) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(7)),
                          child: Text('使用中', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text('${theme.dark ? '深色底' : '浅色底'} · ${_hex(theme.bg)} / ${_hex(theme.accent)}', style: AppText.caption.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
            if (!active)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onApply,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Text('应用', style: AppText.caption.copyWith(color: AppColors.accentDeep, fontWeight: FontWeight.w700)),
                ),
              ),
            const SizedBox(width: 2),
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              iconSize: 18,
              color: AppColors.faint,
              tooltip: '删除主题',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorPickerSheet extends StatefulWidget {
  final String title;
  final int current;
  const _ColorPickerSheet({required this.title, required this.current});

  @override
  State<_ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends State<_ColorPickerSheet> {
  static const List<int> _presets = [
    0xFF0B0C14, 0xFF171923, 0xFF1E1B2E, 0xFF2A2038, 0xFF111827, 0xFF0F2027, 0xFF1B2A1E, 0xFF2B2320,
    0xFFFFFFFF, 0xFFF6F6FA, 0xFFFDF2F4, 0xFFF3F0FB, 0xFFEAF2FD, 0xFFF1F7EF, 0xFFFFF7EC, 0xFFEFEFF6,
    0xFF9B83F5, 0xFF9278E8, 0xFFA992FF, 0xFF91B4E9, 0xFF8DD6F0, 0xFF7FD1AE, 0xFFF2B263, 0xFFE86560,
    0xFFFF375F, 0xFFFF9500, 0xFF25B864, 0xFF2FA968, 0xFFDFA23D, 0xFFC9884E, 0xFFC4B4FF, 0xFF2C2350,
  ];

  late int _selected;
  late final TextEditingController _hexCtrl;

  @override
  void initState() {
    super.initState();
    _selected = widget.current;
    _hexCtrl = TextEditingController(text: _hex(_selected).substring(1));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  void _applyHex(String raw) {
    var s = raw.trim().replaceAll('#', '');
    if (s.length == 6) s = 'FF$s';
    final v = int.tryParse(s, radix: 16);
    if (v == null) return;
    setState(() => _selected = v);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: Color(_selected), borderRadius: BorderRadius.circular(9), border: Border.all(color: AppColors.line)),
                  ),
                  const SizedBox(width: 10),
                  Text('选择${widget.title}', style: AppText.h3),
                  const Spacer(),
                  Text(_hex(_selected), style: AppText.mono.copyWith(fontSize: 12, color: AppColors.sub)),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _presets.map((c) {
                  final active = c == _selected;
                  return GestureDetector(
                    onTap: () {
                      setState(() => _selected = c);
                      _hexCtrl.text = _hex(c).substring(1);
                    },
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(color: active ? AppColors.accent : AppColors.line, width: active ? 3 : 1),
                      ),
                      child: active ? Icon(Icons.check_rounded, size: 18, color: (c & 0xFF000000) == 0xFF000000 && _luminance(c) < 0.5 ? Colors.white : AppColors.ink) : null,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.line)),
                      child: TextField(
                        controller: _hexCtrl,
                        maxLength: 6,
                        textCapitalization: TextCapitalization.characters,
                        style: AppText.body.copyWith(fontSize: 14),
                        decoration: InputDecoration(
                          counterText: '',
                          prefixText: '#',
                          hintText: 'RRGGBB',
                          hintStyle: TextStyle(color: AppColors.faint, fontSize: 14),
                          border: InputBorder.none,
                        ),
                        onChanged: _applyHex,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PrimaryButton(
                      label: '确定',
                      icon: Icons.check_rounded,
                      expanded: true,
                      height: 44,
                      onTap: () => Navigator.of(context).pop(_selected),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SecondaryButton(label: '取消', expanded: true, height: 42, onTap: () => Navigator.of(context).pop()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static double _luminance(int argb) {
    final r = ((argb >> 16) & 0xFF) / 255;
    final g = ((argb >> 8) & 0xFF) / 255;
    final b = (argb & 0xFF) / 255;
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  }
}
