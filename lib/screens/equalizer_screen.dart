import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../services/player_controller.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({super.key});

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  static const List<double> _fallbackFreqs = [60, 230, 910, 3600, 14000];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<PlayerController>().prepareEqualizer();
    });
  }

  String _freqLabel(double f) {
    if (f >= 1000) {
      final k = f / 1000;
      return k == k.roundToDouble() ? '${k.round()}K' : '${k.toStringAsFixed(1)}K';
    }
    return f.round().toString();
  }

  int _canonicalIndexFor(double freq) {
    var best = 0;
    var bestDiff = double.infinity;
    for (var i = 0; i < kEqBandFrequencies.length; i++) {
      final d = (kEqBandFrequencies[i] - freq).abs();
      if (d < bestDiff) {
        bestDiff = d;
        best = i;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    context.select<PlayerController, String>(
      (p) => '${p.equalizerAvailable}|${p.equalizerMessage ?? ''}|${p.equalizerBands.length}|${p.equalizerBands.map((b) => b.gainDb.toStringAsFixed(2)).join(',')}',
    );
    final player = context.read<PlayerController>();
    final settings = context.watch<SettingsController>();
    final padding = pagePadding(context);
    final hwBands = player.equalizerBands;
    final freqs = hwBands.isNotEmpty ? hwBands.map((b) => b.centerFrequency).toList() : _fallbackFreqs;
    final minDb = hwBands.isNotEmpty ? hwBands.first.minDb : -12.0;
    final maxDb = hwBands.isNotEmpty ? hwBands.first.maxDb : 12.0;
    final curve = settings.eqCurve;
    final enabled = settings.eqEnabled;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 860,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconCircleButton(icon: Icons.arrow_back_rounded, size: 40, tooltip: '返回', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 12),
                    Expanded(child: Text('均衡器', style: AppText.h3)),
                    SecondaryButton(label: '重置', icon: Icons.restart_alt_rounded, height: 38, onTap: () => player.resetEqualizer()),
                  ],
                ),
                const SizedBox(height: 18),
                _headerCard(player, settings, enabled),
                const SizedBox(height: 16),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('音效预设', style: AppText.h3.copyWith(fontSize: 16)),
                          const Spacer(),
                          Text('${freqs.length} 段 · ${settings.eqPresetLabel}', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ...kEqualizerPresets.map((p) => FilterPill(
                                label: p.name,
                                selected: settings.eqPreset == p.id,
                                onTap: () => player.setEqualizerPreset(p.id),
                              )),
                          if (settings.eqPreset == 'custom')
                            const FilterPill(label: '自定义', selected: true, icon: Icons.tune_rounded),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            Text('频段调节', style: AppText.h3.copyWith(fontSize: 16)),
                            const Spacer(),
                            Text('${minDb.round()} dB  ~  +${maxDb.round()} dB', style: AppText.caption),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      buildingBands(context, freqs, curve, minDb, maxDb, enabled, player),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          enabled
                              ? '拖动滑块即时生效；调整任意频段后预设会变为「自定义」。'
                              : '均衡器已关闭，开启开关后立即套用当前预设与频段设置。',
                          style: AppText.caption.copyWith(height: 1.45, color: AppColors.sub),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.info_outline_rounded, size: 16, color: AppColors.faint)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '均衡器通过系统音频效果作用于播放输出，当前在 Android 设备上提供。其他平台的设置会被保存，在支持的设备上自动生效；具体频段数量由设备音频硬件决定。',
                        style: AppText.caption.copyWith(height: 1.5, color: AppColors.sub),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _headerCard(PlayerController player, SettingsController settings, bool enabled) {
    final available = player.equalizerAvailable;
    final message = player.equalizerMessage;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: enabled
            ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2B2738), Color(0xFF17171F)])
            : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A2A31), Color(0xFF1B1B20)]),
        boxShadow: AppShadows.floating,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: enabled ? AppColors.brandGradient : null,
                  color: enabled ? null : Colors.white.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(Icons.tune_rounded, color: enabled ? Colors.white : Colors.white70, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('系统均衡器', style: AppText.h3.copyWith(color: Colors.white, fontSize: 17)),
                    const SizedBox(height: 3),
                    Text(
                      enabled ? '已开启 · 预设「${settings.eqPresetLabel}」' : '已关闭 · 预设「${settings.eqPresetLabel}」',
                      style: TextStyle(fontSize: 12.5, color: Colors.white.withOpacity(0.68), fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.9,
                child: Switch.adaptive(
                  value: enabled,
                  activeColor: AppColors.accent,
                  onChanged: (v) => player.setEqualizerEnabled(v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.07), borderRadius: BorderRadius.circular(11)),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: available ? Color(0xFF4CE08A) : AppColors.amber, shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    available
                        ? '设备均衡器已连接 · ${player.equalizerBands.length} 个频段'
                        : (message ?? '正在连接设备均衡器…'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: Colors.white.withOpacity(0.72), fontWeight: FontWeight.w500, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildingBands(BuildContext context, List<double> freqs, List<double> curve, double minDb, double maxDb, bool enabled, PlayerController player) {
    Widget band(double freq, {required bool compact}) {
      final value = eqGainAtFrequency(curve, freq).clamp(minDb, maxDb).toDouble();
      final label = value.abs() < 0.05 ? '0' : '${value > 0 ? '+' : ''}${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1)}';
      return SizedBox(
        width: compact ? 46 : 56,
        child: Column(
          children: [
            Text('$label dB', style: AppText.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: enabled ? AppColors.accentDeep : AppColors.sub)),
            const SizedBox(height: 4),
            SizedBox(
              height: 176,
              child: RotatedBox(
                quarterTurns: 3,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    activeTrackColor: enabled ? AppColors.accent : AppColors.faint.withOpacity(0.55),
                    inactiveTrackColor: const Color(0xFFE7E7EC),
                    thumbColor: enabled ? AppColors.accent : AppColors.faint,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8, elevation: 2),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
                    overlayColor: AppColors.accent.withOpacity(0.14),
                    trackShape: const RoundedRectSliderTrackShape(),
                  ),
                  child: Slider(
                    value: value,
                    min: minDb,
                    max: maxDb,
                    divisions: ((maxDb - minDb) * 2).round().clamp(1, 60),
                    onChanged: (v) => player.setEqualizerBand(_canonicalIndexFor(freq), v),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text('${_freqLabel(freq)} Hz', style: AppText.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.sub)),
          ],
        ),
      );
    }

    return LayoutBuilder(builder: (context, constraints) {
      final compact = freqs.length > 5;
      if (compact) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: freqs.map((f) => band(f, compact: true)).toList()),
        );
      }
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: freqs.map((f) => band(f, compact: false)).toList(),
      );
    });
  }
}
