import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../services/media_session_service.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Settings card for pinning and customising the Lune home-screen widget
/// (layout style, size in launcher cells, and control icon scale).
class WidgetSettingsCard extends StatelessWidget {
  const WidgetSettingsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final (cellsW, cellsH) = settings.widgetCells;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: AppColors.purple.withOpacity(0.11), borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.widgets_rounded, size: 18, color: AppColors.purple),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('桌面主控件', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      '${settings.widgetStyle.label} · $cellsW×$cellsH · 控件 ${(settings.widgetControlScale * 100).round()}%',
                      style: AppText.caption.copyWith(height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _WidgetPreview(settings: settings),
          const SizedBox(height: 12),
          Text('布局样式', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: WidgetStyle.values.map((s) {
              final active = settings.widgetStyle == s;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => settings.setWidgetStyle(s),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: active ? AppColors.accentSoft : AppColors.bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: active ? AppColors.accent : AppColors.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(active ? Icons.check_circle_rounded : Icons.circle_outlined, size: 15, color: active ? AppColors.accent : AppColors.faint),
                      const SizedBox(width: 6),
                      Text(s.label, style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: active ? AppColors.accentDeep : AppColors.inkSoft)),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Text('控件尺寸', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: WidgetSizePreset.values.map((p) {
              final active = settings.widgetSize == p;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => settings.setWidgetSize(p),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: active ? AppColors.accentSoft : AppColors.bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: active ? AppColors.accent : AppColors.line),
                  ),
                  child: Text(p.label, style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: active ? AppColors.accentDeep : AppColors.inkSoft)),
                ),
              );
            }).toList(),
          ),
          if (settings.widgetSize == WidgetSizePreset.custom) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text('宽：$cellsW 格', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                SizedBox(
                  width: 110,
                  child: Slider(
                    value: cellsW.toDouble(),
                    min: 2,
                    max: 5,
                    divisions: 3,
                    activeColor: AppColors.accent,
                    label: '$cellsW',
                    onChanged: (v) => settings.setWidgetCustomCells(v.round(), cellsH),
                  ),
                ),
                const SizedBox(width: 10),
                Text('高：$cellsH 格', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                SizedBox(
                  width: 110,
                  child: Slider(
                    value: cellsH.toDouble(),
                    min: 2,
                    max: 4,
                    divisions: 2,
                    activeColor: AppColors.accent,
                    label: '$cellsH',
                    onChanged: (v) => settings.setWidgetCustomCells(cellsW, v.round()),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.aspect_ratio_rounded, size: 16, color: AppColors.sub),
              const SizedBox(width: 6),
              Text('控件大小', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
              const Spacer(),
              Text('${(settings.widgetControlScale * 100).round()}%', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
            ],
          ),
          Slider(
            value: settings.widgetControlScale,
            min: 0.8,
            max: 1.35,
            divisions: 11,
            activeColor: AppColors.accent,
            onChanged: (v) => settings.setWidgetControlScale(v),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: PrimaryButton(
              label: '固定到桌面',
              icon: Icons.push_pin_rounded,
              expanded: true,
              onTap: () => _pinWidget(context, settings),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            settings.widgetStyle.description,
            style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
          ),
        ],
      ),
    );
  }

  Future<void> _pinWidget(BuildContext context, SettingsController settings) async {
    final result = await MediaSessionService.instance.requestPinWidget(
      style: settings.widgetStyle,
      cells: settings.widgetCells,
    );
    if (!context.mounted) return;
    if (result == 'requested') {
      showLuneSnack(context, '已按所选样式与尺寸请求固定到桌面', success: true, icon: Icons.push_pin_rounded);
    } else if (result == 'launcher_unsupported') {
      showLuneSnack(context, '当前桌面不支持一键固定，可在桌面长按 → 小组件 → 选择 Lune 样式添加', error: true);
    } else {
      showLuneSnack(context, '当前设备暂不支持固定桌面控件', error: true);
    }
  }
}

class _WidgetPreview extends StatelessWidget {
  final SettingsController settings;
  const _WidgetPreview({required this.settings});

  @override
  Widget build(BuildContext context) {
    final (wCells, hCells) = settings.widgetCells;
    final width = (wCells * 50.0 + 12).clamp(124.0, 262.0);
    final height = (hCells * 46.0 + 36).clamp(124.0, 220.0);
    final scale = settings.widgetControlScale;
    final iconSize = 16.0 * scale;
    final style = settings.widgetStyle;

    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.skip_previous_rounded, size: iconSize, color: Colors.white70),
        const SizedBox(width: 6),
        Container(
          width: 28 * scale,
          height: 28 * scale,
          decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
          child: Icon(Icons.pause_rounded, size: 14 * scale, color: Colors.white),
        ),
        const SizedBox(width: 6),
        Icon(Icons.skip_next_rounded, size: iconSize, color: Colors.white70),
      ],
    );

    return Center(
      child: Container(
        width: width,
        height: height,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF151024),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.accent.withOpacity(0.35)),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.18), blurRadius: 12, offset: const Offset(0, 6))],
        ),
        child: style == WidgetStyle.cover
            ? Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.accent, AppColors.purple]),
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                      color: const Color(0xC8151024),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('正在播放 · LUNE', style: TextStyle(fontSize: 8, letterSpacing: 1, color: Colors.white60)),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Expanded(child: Text('LuneMusic', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white))),
                              controls,
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (style == WidgetStyle.classic)
                    Container(width: 26, height: 3, margin: const EdgeInsets.only(bottom: 5), decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2))),
                  if (style == WidgetStyle.classic)
                    Text('LUNE', style: TextStyle(fontSize: 8.5, letterSpacing: 1.4, color: Colors.white54)),
                  const Spacer(),
                  Row(
                    children: [
                      if (style != WidgetStyle.minimal)
                        Container(
                          width: 34,
                          height: 34,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.accent, AppColors.purple]),
                          ),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('LuneMusic', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFFF4F1FF))),
                            const SizedBox(height: 2),
                            Text('点击打开，开始播放', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: Color(0xFFA9A0C8))),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (style == WidgetStyle.minimal) ...[const SizedBox(height: 6), Row(mainAxisAlignment: MainAxisAlignment.end, children: [controls])]
                  else ...[const SizedBox(height: 6), Align(alignment: Alignment.centerRight, child: controls)],
                ],
              ),
      ),
    );
  }
}
