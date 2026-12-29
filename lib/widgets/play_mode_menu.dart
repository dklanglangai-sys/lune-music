import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/player_controller.dart';
import '../services/queue_duplicate_policy.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// One-tap playback-mode button (顺序播放 → 列表循环 → 单曲循环 → 随机播放 → 顺序播放).
///
/// Tapping cycles the mode directly without opening a popup; the icon always
/// reflects the active mode, staying in sync with the queue drawer's mode bar.
class PlayModeMenu extends StatelessWidget {
  final double size;
  final Color? background;
  final Color? foreground;
  const PlayModeMenu({super.key, this.size = 42, this.background, this.foreground});

  @override
  Widget build(BuildContext context) {
    final repeat = context.select<PlayerController, RepeatMode>((p) => p.repeat);
    final shuffle = context.select<PlayerController, bool>((p) => p.shuffle);
    final label = playModeLabel(repeat, shuffle);
    final icon = shuffle
        ? Icons.shuffle_rounded
        : (repeat == RepeatMode.one
            ? Icons.repeat_one_rounded
            : (repeat == RepeatMode.all ? Icons.repeat_rounded : Icons.format_list_bulleted_rounded));
    final active = shuffle || repeat != RepeatMode.off;
    final bg = background ?? (active ? AppColors.accentSoft : AppColors.glass(0.4));
    final fg = foreground ?? (active ? AppColors.accent : AppColors.inkSoft);

    return Tooltip(
      message: '播放方式：$label（点击切换）',
      child: ScaleTap(
        onTap: () async {
          final player = context.read<PlayerController>();
          final (nextRepeat, nextShuffle) = nextPlayMode(player.repeat, player.shuffle);
          await player.setPlayMode(repeat: nextRepeat, shuffle: nextShuffle);
          if (context.mounted) {
            showLuneSnack(context, '已切换为${playModeLabel(nextRepeat, nextShuffle)}', icon: icon);
          }
        },
        pressedScale: 0.9,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: fg),
        ),
      ),
    );
  }
}
