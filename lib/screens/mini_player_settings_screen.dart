import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../models/track.dart';
import '../services/player_controller.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';

/// 迷你播放器二级设置页：顶部实时预览当前样式与控件大小，
/// 下方选择样式（经典底栏 / 玻璃悬浮 / 霓虹沉浸 / 极简胶囊）并调节控件缩放。
class MiniPlayerSettingsScreen extends StatelessWidget {
  const MiniPlayerSettingsScreen({super.key});

  static const Track _demoTrack = Track(
    id: '__mini_player_preview__',
    title: '如果可以',
    artist: '韦礼安',
    album: '如果可以',
    durationMs: 264000,
    origin: TrackOrigin.online,
  );

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final player = context.watch<PlayerController>();
    final previewingDemo = player.current == null;
    final track = player.current ?? _demoTrack;
    final scale = settings.miniPlayerControlScale;
    final percent = (scale * 100).round();
    final isDark = AppColors.isDark;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: pagePadding(context),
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
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('迷你播放器', style: AppText.h3),
                          const SizedBox(height: 2),
                          Text(
                            '${settings.miniPlayerStyle.label} · 控件 $percent%',
                            style: AppText.caption.copyWith(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                // ------------------------------------------------ Live preview
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.only(top: 14, bottom: 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? [const Color(0xFF1B1930), const Color(0xFF121219)]
                          : [const Color(0xFFF6F3FF), const Color(0xFFECE7FB)],
                    ),
                    border: Border.all(color: isDark ? AppColors.accent.withOpacity(0.22) : AppColors.line),
                    boxShadow: AppShadows.floating,
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          children: [
                            Icon(Icons.visibility_rounded, size: 16, color: AppColors.accent),
                            const SizedBox(width: 7),
                            Text('实时预览', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                previewingDemo ? '示例歌曲 · 下方调节会立即生效' : '当前播放 · 下方调节会立即生效',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.copyWith(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      IgnorePointer(
                        child: MiniPlayer(
                          onOpen: () {},
                          previewTrack: previewingDemo ? track : null,
                          previewProgress: 0.36,
                          previewPlaying: true,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                // ------------------------------------------------------- Styles
                _groupTitle('播放器样式'),
                _group([
                  for (var i = 0; i < MiniPlayerStyle.values.length; i++) ...[
                    if (i > 0) _divider(),
                    _StyleTile(style: MiniPlayerStyle.values[i]),
                  ],
                ]),
                const SizedBox(height: 24),
                // -------------------------------------------------- Control size
                _groupTitle('控件大小'),
                _group([
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.aspect_ratio_rounded, size: 17, color: AppColors.sub),
                            const SizedBox(width: 7),
                            Text('按钮大小', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                            const Spacer(),
                            Text('$percent%', style: AppText.body.copyWith(fontWeight: FontWeight.w800, color: AppColors.accentDeep)),
                          ],
                        ),
                        Slider(
                          value: scale,
                          min: 0.8,
                          max: 1.4,
                          divisions: 12,
                          activeColor: AppColors.accent,
                          label: '$percent%',
                          onChanged: (v) => settings.setMiniPlayerControlScale(v),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '同时调整队列、上一首、播放/暂停、下一首按钮的图标与点击区域大小，'
                                '进度条与封面保持原样；主页、本地音乐页与播放队列内嵌的迷你播放器会同步变化。',
                                style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45),
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: scale == 1.0 ? null : () => settings.setMiniPlayerControlScale(1.0),
                              child: Text('恢复默认', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scale == 1.0 ? AppColors.faint : AppColors.accent)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ]),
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

class _StyleTile extends StatelessWidget {
  final MiniPlayerStyle style;
  const _StyleTile({required this.style});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final active = settings.miniPlayerStyle == style;
    final icon = switch (style) {
      MiniPlayerStyle.classic => Icons.view_agenda_outlined,
      MiniPlayerStyle.glass => Icons.blur_on_rounded,
      MiniPlayerStyle.neon => Icons.auto_awesome_rounded,
      MiniPlayerStyle.minimal => Icons.compress_rounded,
    };
    return InkWell(
      onTap: () async {
        if (active) return;
        await settings.setMiniPlayerStyle(style);
        if (context.mounted) {
          showLuneSnack(context, '迷你播放器已切换为「${style.label}」', success: true);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: (active ? AppColors.accent : AppColors.sub).withOpacity(0.11),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: active ? AppColors.accent : AppColors.sub),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(style.label, style: AppText.body.copyWith(fontWeight: FontWeight.w700, color: active ? AppColors.accentDeep : AppColors.ink)),
                  const SizedBox(height: 2),
                  Text(style.description, style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(active ? Icons.check_circle_rounded : Icons.circle_outlined, size: 21, color: active ? AppColors.accent : AppColors.faint),
          ],
        ),
      ),
    );
  }
}
