import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../services/desktop_lyric_service.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 桌面歌词设置页：开关、歌词大小、最大行数、歌词颜色、主题色与水平 / 垂直对齐，
/// 并在页面顶部提供实时预览（模拟悬浮在其他应用上方的歌词条）。
class DesktopLyricScreen extends StatefulWidget {
  const DesktopLyricScreen({super.key});

  @override
  State<DesktopLyricScreen> createState() => _DesktopLyricScreenState();
}

class _DesktopLyricScreenState extends State<DesktopLyricScreen> {
  bool _permission = false;
  bool _checked = false;

  static const List<int> _textColors = [
    0xFFFFFFFF,
    0xFFF5F4FA,
    0xFFFFE08A,
    0xFFA9C9F5,
    0xFFC4B4FF,
    0xFFFFB3C7,
    0xFFB8F2D0,
    0xFFFFC48A,
  ];

  static const List<String> _previewLines = ['晚风掠过城市的天际线', '把没说完的话交给夜色'];

  @override
  void initState() {
    super.initState();
    _refreshPermission();
  }

  Future<void> _refreshPermission() async {
    final bridge = DesktopLyricBridge.instance;
    var granted = false;
    if (bridge != null) {
      granted = await bridge.hasPermission();
    }
    if (!mounted) return;
    setState(() {
      _permission = granted;
      _checked = true;
    });
  }

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _toggleEnabled(SettingsController settings, bool value) async {
    if (value && !_isAndroid) {
      showLuneSnack(context, '桌面歌词目前仅支持 Android 设备', error: true);
      return;
    }
    await settings.setDesktopLyricEnabled(value);
    if (!mounted) return;
    if (value) {
      final bridge = DesktopLyricBridge.instance;
      final granted = bridge == null ? false : await bridge.hasPermission();
      if (!mounted) return;
      setState(() => _permission = granted);
      if (!granted) {
        await bridge?.requestPermission();
        if (!mounted) return;
        showLuneSnack(context, '请允许 LuneMusic「显示在其他应用上层」，返回后桌面歌词会自动显示');
      } else {
        showLuneSnack(context, '已开启桌面歌词', success: true);
      }
    } else {
      showLuneSnack(context, '已关闭桌面歌词');
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final padding = pagePadding(context);
    final enabled = settings.desktopLyricEnabled;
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
                    Text('桌面歌词', style: AppText.h3),
                    const Spacer(),
                    if (enabled)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
                        child: Text('已开启', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                _groupTitle('预览'),
                _DesktopLyricPreview(settings: settings, lines: _previewLines),
                const SizedBox(height: 22),
                _groupTitle('桌面歌词'),
                _group([
                  _SwitchRow(
                    icon: Icons.subtitles_rounded,
                    color: AppColors.purple,
                    title: '开启桌面歌词',
                    subtitle: enabled
                        ? '播放时以悬浮窗形式在其他应用或桌面之上显示歌词'
                        : '已关闭 · 开启后可在桌面与其他应用上方显示实时歌词',
                    value: enabled,
                    onChanged: (v) => _toggleEnabled(settings, v),
                  ),
                  if (_isAndroid) ...[
                    _divider(),
                    _ActionRow(
                      icon: _permission ? Icons.verified_rounded : Icons.warning_amber_rounded,
                      color: _permission ? AppColors.green : AppColors.amber,
                      title: '悬浮窗权限',
                      subtitle: !_checked
                          ? '正在检查权限…'
                          : (_permission ? '已授权 · 可正常显示桌面歌词' : '未授权 · 需要允许「显示在其他应用上层」才能显示'),
                      trailing: _permission
                          ? null
                          : TextButton(
                              onPressed: () async {
                                await DesktopLyricBridge.instance?.requestPermission();
                              },
                              child: Text('去授权', style: AppText.caption.copyWith(color: AppColors.accentDeep, fontWeight: FontWeight.w700)),
                            ),
                      onTap: () async {
                        await DesktopLyricBridge.instance?.requestPermission();
                      },
                    ),
                  ],
                ]),
                const SizedBox(height: 22),
                _groupTitle('显示设置'),
                _group([
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _iconBox(Icons.format_size_rounded, AppColors.blue),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('歌词大小', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text('${settings.desktopLyricFontSize.round()} sp（${kMinDesktopLyricFontSize.round()}–${kMaxDesktopLyricFontSize.round()}）', style: AppText.caption.copyWith(height: 1.4)),
                                ],
                              ),
                            ),
                            Text('${settings.desktopLyricFontSize.round()}', style: AppText.h3.copyWith(color: AppColors.accentDeep)),
                          ],
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            activeTrackColor: AppColors.accent,
                            inactiveTrackColor: AppColors.fillStrong,
                            thumbColor: AppColors.accent,
                            overlayColor: AppColors.accent.withOpacity(0.14),
                          ),
                          child: Slider(
                            min: kMinDesktopLyricFontSize,
                            max: kMaxDesktopLyricFontSize,
                            divisions: (kMaxDesktopLyricFontSize - kMinDesktopLyricFontSize).round(),
                            value: settings.desktopLyricFontSize.clamp(kMinDesktopLyricFontSize, kMaxDesktopLyricFontSize),
                            onChanged: (v) => settings.setDesktopLyricFontSize(v.roundToDouble()),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _iconBox(Icons.format_list_bulleted_rounded, AppColors.purple),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('最大行数', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text('当前显示 ${settings.desktopLyricMaxLines} 行（当前句 + 后续歌词）', style: AppText.caption.copyWith(height: 1.4)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var n = kMinDesktopLyricMaxLines; n <= kMaxDesktopLyricMaxLines; n++)
                              FilterPill(
                                label: '$n 行',
                                selected: settings.desktopLyricMaxLines == n,
                                onTap: () => settings.setDesktopLyricMaxLines(n),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _iconBox(Icons.palette_outlined, AppColors.accent),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('歌词颜色', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text('非当前句的普通歌词颜色', style: AppText.caption.copyWith(height: 1.4)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          children: _textColors.map((c) {
                            final active = settings.desktopLyricColor == c;
                            return GestureDetector(
                              onTap: () => settings.setDesktopLyricColor(c),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Color(c),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: active ? AppColors.accent : AppColors.line, width: active ? 3 : 1),
                                ),
                                child: active ? Icon(Icons.check_rounded, size: 18, color: c == 0xFFFFFFFF || c == 0xFFF5F4FA ? AppColors.ink : Colors.white) : null,
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                  _divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _iconBox(Icons.colorize_rounded, AppColors.accent),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('歌词主题色', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text('当前正在演唱的那一句的高亮颜色', style: AppText.caption.copyWith(height: 1.4)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          children: kAppAccents.map((a) {
                            final argb = a.base.value;
                            final active = settings.desktopLyricAccentColor == argb;
                            return GestureDetector(
                              onTap: () => settings.setDesktopLyricAccentColor(argb),
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: active ? a.deep : Colors.transparent, width: 2),
                                ),
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(colors: [a.base, a.warm]),
                                  ),
                                  child: active ? const Icon(Icons.check_rounded, size: 17, color: Colors.white) : null,
                                ),
                              ),
                            );
                          }).toList(),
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
                            _iconBox(Icons.align_horizontal_center_rounded, AppColors.blue),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('水平对齐方式', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text('歌词文字在屏幕上的左右位置', style: AppText.caption.copyWith(height: 1.4)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SegmentedControl<LyricAlignH>(
                          expand: true,
                          selected: settings.desktopLyricAlignH,
                          onChanged: (v) => settings.setDesktopLyricAlignH(v),
                          items: const [
                            (value: LyricAlignH.left, label: '左对齐', icon: Icons.format_align_left_rounded),
                            (value: LyricAlignH.center, label: '居中', icon: Icons.format_align_center_rounded),
                            (value: LyricAlignH.right, label: '右对齐', icon: Icons.format_align_right_rounded),
                          ],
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
                            _iconBox(Icons.align_vertical_center_rounded, AppColors.green),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('垂直对齐方式', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text('歌词条在屏幕上的上下位置', style: AppText.caption.copyWith(height: 1.4)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SegmentedControl<LyricAlignV>(
                          expand: true,
                          selected: settings.desktopLyricAlignV,
                          onChanged: (v) => settings.setDesktopLyricAlignV(v),
                          items: const [
                            (value: LyricAlignV.top, label: '顶部', icon: Icons.vertical_align_top_rounded),
                            (value: LyricAlignV.center, label: '居中', icon: Icons.vertical_align_center_rounded),
                            (value: LyricAlignV.bottom, label: '底部', icon: Icons.vertical_align_bottom_rounded),
                          ],
                        ),
                      ],
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16, color: AppColors.sub),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '桌面歌词需要「显示在其他应用上层」权限，首次开启时会跳转系统设置页授权，授权后返回应用即可生效。歌词会在播放时实时跟随当前句，无歌词时显示歌曲名。',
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

  Widget _groupTitle(String text) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Text(text, style: AppText.label.copyWith(fontSize: 12)),
      );

  Widget _group(List<Widget> children) => SoftCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        radius: 20,
        child: Column(children: children),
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

/// Mimics the desktop overlay: a dark translucent bar with the active line in
/// the accent colour and following lines in the regular lyric colour.
class _DesktopLyricPreview extends StatelessWidget {
  final SettingsController settings;
  final List<String> lines;
  const _DesktopLyricPreview({required this.settings, required this.lines});

  @override
  Widget build(BuildContext context) {
    final textColor = Color(settings.desktopLyricColor);
    final accent = Color(settings.desktopLyricAccentColor);
    final alignH = settings.desktopLyricAlignH;
    final alignV = settings.desktopLyricAlignV;
    final textAlign = switch (alignH) {
      LyricAlignH.left => TextAlign.left,
      LyricAlignH.center => TextAlign.center,
      LyricAlignH.right => TextAlign.right,
    };
    final align = switch (alignV) {
      LyricAlignV.top => Alignment.topCenter,
      LyricAlignV.center => Alignment.center,
      LyricAlignV.bottom => Alignment.bottomCenter,
    };
    final shown = lines.take(settings.desktopLyricMaxLines).toList();
    return Container(
      height: 190,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A3F66), Color(0xFF15182B)],
        ),
        border: Border.all(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: -60,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.06)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Align(
              alignment: align,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(color: Colors.black.withOpacity(0.44), borderRadius: BorderRadius.circular(22)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < shown.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          shown[i],
                          textAlign: textAlign,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: settings.desktopLyricFontSize,
                            fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600,
                            color: i == 0 ? accent : textColor.withOpacity(0.72),
                            shadows: const [Shadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 2))],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 14,
            top: 12,
            child: Text('其他应用正在播放 · 桌面歌词预览', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white.withOpacity(0.5))),
          ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchRow({required this.icon, required this.color, required this.title, required this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 18, color: color),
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
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;
  const _ActionRow({required this.icon, required this.color, required this.title, required this.subtitle, this.trailing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 18, color: color),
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
            const SizedBox(width: 6),
            trailing ?? Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
          ],
        ),
      ),
    );
  }
}
