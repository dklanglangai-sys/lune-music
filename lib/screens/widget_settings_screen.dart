import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/widget_settings.dart';

/// Second-level page for customising the pinned home-screen main widget:
/// preview, layout style, size presets / custom cells and control scale.
class WidgetSettingsScreen extends StatelessWidget {
  const WidgetSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final (cellsW, cellsH) = settings.widgetCells;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  IconCircleButton(
                    icon: Icons.arrow_back_rounded,
                    size: 40,
                    tooltip: '返回',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('桌面主控件', style: AppText.h2.copyWith(fontSize: 20)),
                        const SizedBox(height: 2),
                        Text(
                          '${settings.widgetStyle.label} · $cellsW×$cellsH · 控件 ${(settings.widgetControlScale * 100).round()}%',
                          style: AppText.caption.copyWith(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: pagePadding(context).copyWith(top: 8, bottom: 28),
                children: [
                  PageBody(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SoftCard(
                          padding: EdgeInsets.zero,
                          radius: 24,
                          child: const WidgetSettingsCard(),
                        ),
                        const SizedBox(height: 14),
                        SoftCard(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          radius: 20,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.tips_and_updates_outlined, size: 17, color: AppColors.accent),
                                  const SizedBox(width: 8),
                                  Text('使用提示', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                                ],
                              ),
                              const SizedBox(height: 10),
                              _tip('预览卡片会随所选布局样式、尺寸与控件缩放实时变化。'),
                              _tip('点击「固定到桌面」可直接请求系统把当前样式固定到桌面；若桌面不支持，请长按桌面空白处 → 小组件 → 选择对应的 Lune 样式添加。'),
                              _tip('在桌面上可长按小组件调整大小，播放、上一首、下一首与收藏会同步到应用内与通知栏。'),
                            ],
                          ),
                        ),
                      ],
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

  Widget _tip(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(width: 5, height: 5, decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppText.caption.copyWith(fontSize: 12, height: 1.5))),
        ],
      ),
    );
  }
}
