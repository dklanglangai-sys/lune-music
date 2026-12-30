import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'theme_studio_screen.dart';

/// 外观二级设置页：主题模式（跟随系统 / 浅色 / 深色）与主题色。
/// 设置首页只保留入口，避免首页信息过多。
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final accent = accentById(settings.accentId);
    final custom = settings.activeCustomTheme;
    final padding = pagePadding(context);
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
                    IconCircleButton(
                      icon: Icons.arrow_back_rounded,
                      size: 40,
                      tooltip: '返回',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 12),
                    Text('外观', style: AppText.h3),
                  ],
                ),
                const SizedBox(height: 18),
                _AppearancePreview(settings: settings, accent: accent, custom: custom),
                const SizedBox(height: 24),
                _groupTitle('自定义主题'),
                _group([
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: LinearGradient(
                          colors: custom != null
                              ? [custom.accentColor, custom.accentWarmColor]
                              : [AppColors.accent, AppColors.accentWarm],
                        ),
                      ),
                      child: const Icon(Icons.brush_rounded, size: 20, color: Colors.white),
                    ),
                    title: Text('自定义主题工作室', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        custom != null
                            ? '正在使用「${custom.name}」· 点击继续编辑或导出备份'
                            : '自己设置背景与配色，上方预览下方调节，支持导出与备份',
                        style: AppText.caption.copyWith(height: 1.4),
                      ),
                    ),
                    trailing: Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ThemeStudioScreen())),
                  ),
                ]),
                const SizedBox(height: 24),
                _groupTitle('主题模式'),
                _group([
                  _ModeTile(
                    settings: settings,
                    mode: AppThemeMode.system,
                    icon: Icons.brightness_auto_rounded,
                    subtitle: '跟随手机系统的深色 / 浅色自动切换',
                    color: AppColors.blue,
                  ),
                  _divider(),
                  _ModeTile(
                    settings: settings,
                    mode: AppThemeMode.light,
                    icon: Icons.light_mode_rounded,
                    subtitle: '珍珠白底色，明亮清爽',
                    color: AppColors.amber,
                  ),
                  _divider(),
                  _ModeTile(
                    settings: settings,
                    mode: AppThemeMode.dark,
                    icon: Icons.dark_mode_rounded,
                    subtitle: '深空黑底色，夜间更护眼（默认）',
                    color: AppColors.purple,
                  ),
                ]),
                const SizedBox(height: 24),
                _groupTitle('主题色'),
                _group([
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前「${accent.label}」· 用于按钮、进度条、选中态与歌词高亮',
                          style: AppText.caption.copyWith(height: 1.4),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 18,
                          runSpacing: 14,
                          children: kAppAccents.map((a) {
                            final active = settings.accentId == a.id;
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () async {
                                if (active) return;
                                await settings.setAccentId(a.id);
                                if (context.mounted) {
                                  showLuneSnack(context, '主题色已切换为「${a.label}」', success: true);
                                }
                              },
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    width: 50,
                                    height: 50,
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: active ? a.deep : Colors.transparent,
                                        width: 2,
                                      ),
                                    ),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [a.base, a.warm],
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: a.base.withOpacity(0.35),
                                            blurRadius: 10,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: active
                                          ? const Icon(Icons.check_rounded, size: 22, color: Colors.white)
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        a.label,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                          color: active ? AppColors.ink : AppColors.sub,
                                        ),
                                      ),
                                      if (active) ...[
                                        const SizedBox(width: 3),
                                        Icon(Icons.check_rounded, size: 13, color: AppColors.accentDeep),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ]),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16, color: AppColors.sub),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '主题模式与主题色会自动保存在本机，下次打开依然生效。设置首页右上角的月亮 / 太阳按钮可以随时在深色与浅色之间快速切换。',
                          style: TextStyle(fontSize: 12.5, height: 1.55, color: AppColors.sub, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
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
}

/// 顶部预览卡：一眼看清当前主题模式与主题色。
class _AppearancePreview extends StatelessWidget {
  final SettingsController settings;
  final AppAccent accent;
  final CustomTheme? custom;
  const _AppearancePreview({required this.settings, required this.accent, this.custom});

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final titleColor = isDark ? Colors.white : AppColors.ink;
    final subColor = isDark ? Colors.white.withOpacity(0.68) : AppColors.sub;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [Color.lerp(AppColors.accentDeep, const Color(0xFF17161F), 0.72)!, const Color(0xFF101118)]
              : const [Color(0xFFFFFFFF), Color(0xFFF3F0FB)],
        ),
        border: Border.all(color: isDark ? AppColors.accent.withOpacity(0.22) : AppColors.line),
        boxShadow: AppShadows.floating,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -46,
            top: -70,
            child: Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [accent.base.withOpacity(isDark ? 0.24 : 0.16), accent.base.withOpacity(0.0)],
                ),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [accent.base, accent.warm],
                  ),
                  boxShadow: [BoxShadow(color: accent.base.withOpacity(0.38), blurRadius: 16, offset: const Offset(0, 6))],
                ),
                child: const Icon(Icons.palette_rounded, size: 28, color: Colors.white),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      custom != null ? '自定义主题 · ${custom!.name}' : '${settings.themeMode.label} · ${accent.label}',
                      style: AppText.h2.copyWith(color: titleColor, fontSize: 20, letterSpacing: 0.2),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      custom != null
                          ? '背景 #${(custom!.bg & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()} · 主题色 #${(custom!.accent & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}'
                          : (isDark ? '当前为深色外观，夜间播放更安静' : '当前为浅色外观，明亮清爽'),
                      style: TextStyle(fontSize: 12.5, color: subColor, fontWeight: FontWeight.w500, height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  final SettingsController settings;
  final AppThemeMode mode;
  final IconData icon;
  final String subtitle;
  final Color color;
  const _ModeTile({
    required this.settings,
    required this.mode,
    required this.icon,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final active = settings.themeMode == mode;
    return InkWell(
      onTap: () async {
        if (active) return;
        await settings.setThemeMode(mode);
        if (context.mounted) showLuneSnack(context, '已切换为「${mode.label}」外观', success: true);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: (active ? AppColors.accent : color).withOpacity(0.11),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: active ? AppColors.accent : color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(mode.label, style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppText.caption.copyWith(height: 1.4)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              active ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 22,
              color: active ? AppColors.accent : AppColors.faint,
            ),
          ],
        ),
      ),
    );
  }
}
