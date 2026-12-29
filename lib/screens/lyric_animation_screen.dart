import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/animated_lyrics.dart';
import '../widgets/common.dart';

/// Settings entry for lyric presentation: an on/off switch, a live looping
/// preview of the selected animation and the list of animation styles.
class LyricAnimationScreen extends StatelessWidget {
  const LyricAnimationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final style = settings.lyricStyle;
    final enabled = settings.lyricAnimationEnabled;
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
                  title: '歌词动画',
                  subtitle: '选择歌词在播放页的呈现方式，并在这里实时预览',
                  padding: const EdgeInsets.only(bottom: 16),
                ),
                // ---------------------------------------------- Live preview
                _previewCard(context, settings, style, enabled),
                const SizedBox(height: 16),
                // ---------------------------------------------------- Switch
                SoftCard(
                  radius: 20,
                  padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          gradient: enabled ? AppColors.brandGradient : null,
                          color: enabled ? null : AppColors.fill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.auto_awesome_rounded, size: 19, color: enabled ? Colors.white : AppColors.sub),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('启用歌词动画', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(
                              enabled ? '歌词会随播放进度同步呈现所选动画' : '已关闭：歌词保持静态高亮，不播放任何动画',
                              style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: enabled,
                        onChanged: (v) async {
                          await settings.setLyricAnimationEnabled(v);
                          if (context.mounted) {
                            showLuneSnack(context, v ? '已启用歌词动画' : '已关闭歌词动画，改为静态歌词', success: v);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                // --------------------------------------------------- Style grid
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Row(
                    children: [
                      Text('动画样式', style: AppText.h3.copyWith(fontSize: 16)),
                      const SizedBox(width: 8),
                      Expanded(child: Text('点选立即生效并同步到播放页', style: AppText.caption.copyWith(fontSize: 11.5))),
                    ],
                  ),
                ),
                LayoutBuilder(builder: (context, constraints) {
                  final twoCol = constraints.maxWidth >= 560;
                  final cards = LyricAnimationStyle.values.map((s) {
                    final active = s == style;
                    return _StyleCard(
                      style: s,
                      active: active,
                      enabled: enabled,
                      onTap: () async {
                        await settings.setLyricStyle(s);
                        if (!settings.lyricAnimationEnabled) {
                          await settings.setLyricAnimationEnabled(true);
                        }
                        if (context.mounted) showLuneSnack(context, '歌词动画已切换为「${s.label}」', success: true);
                      },
                    );
                  }).toList();
                  if (twoCol) {
                    return Column(
                      children: [
                        for (var i = 0; i < cards.length; i += 2) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: cards[i]),
                              const SizedBox(width: 12),
                              Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox.shrink()),
                            ],
                          ),
                          if (i + 2 < cards.length) const SizedBox(height: 12),
                        ],
                      ],
                    );
                  }
                  return Column(
                    children: [
                      for (var i = 0; i < cards.length; i++) ...[
                        cards[i],
                        if (i < cards.length - 1) const SizedBox(height: 12),
                      ],
                    ],
                  );
                }),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: AppColors.bgDeep, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.touch_app_rounded, size: 17, color: AppColors.sub)),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          '播放页默认显示封面，向左滑动即可切换到歌词页，歌词动画与播放进度严格同步；共 9 种动画样式（含打字机、荧光笔、字粒弹跳等）。支持点击定位的样式可直接点歌词跳转，纯展示样式（字符波浪、霓虹闪烁）保持律动不响应点击；手动滚动后 3 秒内未选中歌词才会自动回到当前句。',
                          style: AppText.caption.copyWith(height: 1.5, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewCard(BuildContext context, SettingsController settings, LyricAnimationStyle style, bool enabled) {
    final dark = AppColors.isDark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? const [Color(0xFF23232E), Color(0xFF14141A), Color(0xFF1D1924)]
                : const [Color(0xFFFFFFFF), Color(0xFFF6F4FB), Color(0xFFFFF3EE)],
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: dark ? Colors.white.withOpacity(0.08) : Colors.white, width: 1.2),
          boxShadow: AppShadows.card,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 16, 4),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(11)),
                    child: const Icon(Icons.graphic_eq_rounded, size: 18, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('实时预览', style: AppText.h3.copyWith(fontSize: 15.5)),
                        const SizedBox(height: 1),
                        Text('歌词效果预览 · 循环播放中', style: AppText.caption.copyWith(fontSize: 11.5)),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: enabled ? AppColors.accentSoft : AppColors.fill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(enabled ? Icons.auto_awesome_rounded : Icons.pause_circle_outline_rounded, size: 13, color: enabled ? AppColors.accentDeep : AppColors.sub),
                        const SizedBox(width: 4),
                        Text(
                          enabled ? style.label : '静态歌词',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: enabled ? AppColors.accentDeep : AppColors.sub),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: LyricAnimationPreview(
                style: style,
                animate: enabled,
                height: 268,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Row(
                children: [
                  Icon(enabled ? Icons.auto_awesome_rounded : Icons.info_outline_rounded, size: 14, color: AppColors.sub),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      enabled ? style.description : '动画已关闭：只保留当前句加粗高亮，适合喜欢安静阅读歌词的你。',
                      style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45, color: AppColors.inkSoft, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StyleCard extends StatelessWidget {
  final LyricAnimationStyle style;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  const _StyleCard({required this.style, required this.active, required this.enabled, required this.onTap});

  IconData get _icon {
    switch (style) {
      case LyricAnimationStyle.focus:
        return Icons.auto_awesome_rounded;
      case LyricAnimationStyle.rise:
        return Icons.swap_vert_rounded;
      case LyricAnimationStyle.karaoke:
        return Icons.mic_rounded;
      case LyricAnimationStyle.pulse:
        return Icons.graphic_eq_rounded;
      case LyricAnimationStyle.typewriter:
        return Icons.keyboard_rounded;
      case LyricAnimationStyle.wave:
        return Icons.waves_rounded;
      case LyricAnimationStyle.neon:
        return Icons.lightbulb_outline_rounded;
      case LyricAnimationStyle.marker:
        return Icons.highlight_rounded;
      case LyricAnimationStyle.bounce:
        return Icons.graphic_eq_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final highlighted = active && enabled;
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.98,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: highlighted ? AppColors.accent : AppColors.line.withOpacity(0.75), width: highlighted ? 1.6 : 1),
          boxShadow: highlighted ? AppShadows.soft : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: highlighted ? AppColors.brandGradient : null,
                color: highlighted ? null : AppColors.fill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(_icon, size: 20, color: highlighted ? Colors.white : AppColors.sub),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(style.label, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5)),
                      const SizedBox(width: 6),
                      if (highlighted)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(6)),
                          child: Text('使用中', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.accentDeep)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(style.description, style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45)),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Icon(style.supportsTapSeek ? Icons.touch_app_rounded : Icons.visibility_outlined, size: 12, color: style.supportsTapSeek ? AppColors.accent : AppColors.faint),
                      const SizedBox(width: 4),
                      Text(
                        style.supportsTapSeek ? '支持点击歌词定位' : '纯展示动画 · 不响应点击',
                        style: AppText.caption.copyWith(fontSize: 10.5, fontWeight: FontWeight.w600, color: style.supportsTapSeek ? AppColors.accentDeep : AppColors.faint),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Icon(
                highlighted ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: highlighted ? AppColors.accent : AppColors.faint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
