import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// "Song emotion fluctuation" visualisation: a row of thin vertical bars that
/// bounce around a horizontal baseline. The motion is driven by an animation
/// controller (faster and taller while music is playing, calm when paused).
class EmotionVisualizer extends StatefulWidget {
  final bool playing;
  final double height;
  final int barCount;
  const EmotionVisualizer({super.key, required this.playing, this.height = 30, this.barCount = 37});

  @override
  State<EmotionVisualizer> createState() => _EmotionVisualizerState();
}

class _EmotionVisualizerState extends State<EmotionVisualizer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: double.infinity,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              painter: _EmotionPainter(
                t: _controller.value * math.pi * 2,
                playing: widget.playing,
                barCount: widget.barCount,
                color: AppColors.accent,
                color2: AppColors.accentWarm,
                idleColor: AppColors.faint,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EmotionPainter extends CustomPainter {
  final double t;
  final bool playing;
  final int barCount;
  final Color color;
  final Color color2;
  final Color idleColor;
  const _EmotionPainter({
    required this.t,
    required this.playing,
    required this.barCount,
    required this.color,
    required this.color2,
    required this.idleColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final mid = size.height / 2;
    final slot = size.width / barCount;
    final barWidth = math.max(1.6, slot * 0.34);
    final paint = Paint()..strokeCap = StrokeCap.round ..strokeWidth = barWidth;
    for (var i = 0; i < barCount; i++) {
      final x = slot * (i + 0.5);
      final phase = i * 0.52;
      // Layered sines produce organic, non-repeating "emotion" motion.
      final a = math.sin(t * 1.0 + phase);
      final b = math.sin(t * 1.7 + phase * 1.9 + 1.2);
      final c = math.sin(t * 0.6 + i * 0.21);
      final energy = ((a * 0.5 + b * 0.32 + c * 0.18) + 1) / 2; // 0..1
      final amplitude = playing ? (0.16 + 0.84 * energy) : (0.10 + 0.12 * energy);
      final half = (size.height * 0.5 - 1.5) * amplitude.clamp(0.0, 1.0);
      final fade = 1 - (((i - (barCount - 1) / 2).abs() / ((barCount - 1) / 2)) * 0.55);
      paint.color = (playing ? Color.lerp(color, color2, energy) ?? color : idleColor).withOpacity((playing ? 0.85 : 0.36) * fade);
      canvas.drawLine(Offset(x, mid - half), Offset(x, mid + half), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _EmotionPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.playing != playing || oldDelegate.color != color;
}
