import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../services/player_controller.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../utils/lyric_parser.dart';

/// End timestamp of lyric line [index].
///
/// The last line ends at the song's duration (or a generous tail when the
/// duration is unknown) instead of a fixed 5 seconds, so progress-driven
/// effects never finish while the singer is still performing.
Duration lyricLineEnd(
  List<LyricLine> lines,
  int index, {
  Duration? songDuration,
}) {
  final start = lines[index].time;
  if (index + 1 < lines.length) {
    final next = lines[index + 1].time;
    if (next > start) return next;
  }
  final total = songDuration;
  if (total != null && total > start + const Duration(milliseconds: 400)) return total;
  return start + const Duration(seconds: 12);
}

/// Normalised 0..1 singing progress for lyric line [index], strictly tied to
/// the playback position and the line's real time span.
double lyricLineProgress(
  List<LyricLine> lines,
  int index,
  Duration position, {
  Duration? songDuration,
}) {
  if (index < 0 || index >= lines.length) return 0;
  final start = lines[index].time;
  final end = lyricLineEnd(lines, index, songDuration: songDuration);
  final span = (end - start).inMilliseconds;
  if (span <= 0) return 0;
  return ((position - start).inMilliseconds / span).clamp(0.0, 1.0);
}

/// Scroll offset that centers lyric line [index] inside the list.
///
/// The list is padded by `max(18, (viewport - lineExtent) / 2)` on both ends
/// and every line has height [lineExtent]; the top of line [index] therefore
/// sits at `verticalPad + index * lineExtent` in scroll coordinates. Centering
/// that line inside the viewport requires the padding to be part of the target
/// offset — omitting it pushes the active line to the bottom of the viewport.
double lyricCenterScrollOffset({
  required int index,
  required double viewport,
  required double maxScrollExtent,
  double lineExtent = 78,
}) {
  final verticalPad = math.max(18.0, (viewport - lineExtent) / 2);
  final raw = verticalPad + index * lineExtent + lineExtent / 2 - viewport / 2;
  return raw.clamp(0.0, maxScrollExtent).toDouble();
}

/// Full lyric view used by the now-playing page (and the swipe-left lyric
/// sheet on compact layouts). Supports switchable, position-synced animation
/// styles and user-controlled scrolling / lyric selection.
class AnimatedLyricsView extends StatefulWidget {
  final PlayerController player;
  final bool showEmptyState;

  /// Forces light, high-contrast colors for dark cinematic surfaces (the
  /// immersive player's lyric overlay) regardless of the app theme.
  final bool onDark;

  /// Disables per-line motion (used by the immersive page when its animation
  /// style is set to off) so the list stays completely static.
  final bool reduceMotion;
  const AnimatedLyricsView({
    super.key,
    required this.player,
    this.showEmptyState = true,
    this.onDark = false,
    this.reduceMotion = false,
  });

  @override
  State<AnimatedLyricsView> createState() => _AnimatedLyricsViewState();
}

class _AnimatedLyricsViewState extends State<AnimatedLyricsView> {
  static const double _lineExtent = 78;
  static const Duration _resumeDelay = Duration(seconds: 3);

  final ScrollController _scroll = ScrollController();
  List<LyricLine> _lines = const [];
  String? _raw;
  String? _trans;
  int _lastActive = -2;

  // Manual interaction tracking (requirement: never yank the list back to the
  // top while the user is selecting a lyric; after a manual scroll, resume
  // following only if no lyric was selected within 3 seconds).
  Timer? _resumeTimer;
  bool _selectionActive = false;
  int? _selectedIndex;
  int _scrollRequestId = 0;
  bool _hasPositioned = false;

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(covariant AnimatedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      _resetInteraction();
      _parse();
    }
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _resetInteraction() {
    _resumeTimer?.cancel();
    _resumeTimer = null;
    _selectionActive = false;
    _selectedIndex = null;
    _hasPositioned = false;
    _scrollRequestId++;
  }

  void _parse() {
    _raw = widget.player.lyric;
    _trans = widget.player.translation;
    _lines = parseLyric(_raw, translation: _trans);
    _lastActive = -2;
    _resetInteraction();
  }

  /// Called when the user drags / scrolls the lyric list manually.
  void _onUserScroll() {
    _selectionActive = false;
    _selectedIndex = null;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(_resumeDelay, () {
      if (!mounted) return;
      _resumeTimer = null;
      _scrollToActive(activeLyricIndex(_lines, widget.player.position));
    });
  }

  /// Called when the user taps a lyric line to locate / seek playback.
  void _onSelectLyric(int index) {
    _resumeTimer?.cancel();
    _resumeTimer = null;
    _selectionActive = true;
    _selectedIndex = index;
    // Deliberately do NOT scroll here: keep the tapped line exactly where the
    // user put it, instead of snapping it to the top of the viewport.
    widget.player.playFrom(_lines[index].time);
  }

  void _scrollToActive(int index) {
    if (index < 0) return;
    final requestId = ++_scrollRequestId;
    final immediate = !_hasPositioned;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || requestId != _scrollRequestId || !_scroll.hasClients) return;
      final viewport = _scroll.position.viewportDimension;
      // Center the active line in the viewport (including the list's top
      // padding), so the current lyric always stays in the middle.
      final target = lyricCenterScrollOffset(
        index: index,
        viewport: viewport,
        maxScrollExtent: _scroll.position.maxScrollExtent,
        lineExtent: _lineExtent,
      );
      if (immediate) {
        // First position (e.g. when the lyric page is opened mid-song): jump
        // straight to the active line so it is centered immediately.
        _hasPositioned = true;
        _scroll.jumpTo(target);
        return;
      }
      if ((_scroll.offset - target).abs() < 6) return;
      if (widget.reduceMotion) {
        _scroll.jumpTo(target);
        return;
      }
      _scroll.animateTo(target, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    });
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final style = context.select<SettingsController, LyricAnimationStyle>((s) => s.lyricStyle);
    final animate = context.select<SettingsController, bool>((s) => s.lyricAnimationEnabled) && !widget.reduceMotion;
    if (player.lyric != _raw || player.translation != _trans) {
      _parse();
    }
    if (player.lyric == null) {
      if (player.lyricLoading) {
        return _LyricPlaceholder(icon: Icons.graphic_eq_rounded, title: '正在寻找歌词…', loading: true, onDark: widget.onDark);
      }
      return _LyricPlaceholder(icon: Icons.music_note_rounded, title: '暂无歌词', subtitle: '闭上眼睛，享受旋律吧', onDark: widget.onDark);
    }
    if (_lines.isEmpty) {
      return _LyricPlaceholder(icon: Icons.music_note_rounded, title: '暂无歌词', subtitle: '这首歌还没有可显示的歌词', onDark: widget.onDark);
    }
    final timed = _lines.any((l) => l.time > Duration.zero);
    if (!timed) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
        itemCount: _lines.length,
        itemBuilder: (context, i) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Text(
            _lines[i].text,
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(
              fontSize: 17,
              height: 1.5,
              color: widget.onDark ? const Color(0xFFF7F5FF) : null,
            ),
          ),
        ),
      );
    }
    final active = activeLyricIndex(_lines, player.position);
    if (active != _lastActive) {
      _lastActive = active;
      if (_selectionActive && active == _selectedIndex) {
        // The user is holding a manually selected line: no forced scrolling.
      } else if (_selectionActive && active != _selectedIndex) {
        // Playback has naturally moved past the selected line: resume centering.
        _selectionActive = false;
        _selectedIndex = null;
        _scrollToActive(active);
      } else if (_resumeTimer == null) {
        _scrollToActive(active);
      }
    }
    return LayoutBuilder(builder: (context, constraints) {
      final verticalPad = math.max(18.0, (constraints.maxHeight - _lineExtent) / 2);
      return NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n is ScrollStartNotification && n.dragDetails != null) {
            _onUserScroll();
          } else if (n is ScrollUpdateNotification && n.dragDetails != null) {
            _onUserScroll();
          }
          return false;
        },
        child: ListView.builder(
          controller: _scroll,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.only(top: verticalPad, bottom: verticalPad),
          itemExtent: _lineExtent,
          itemCount: _lines.length,
          itemBuilder: (context, index) {
            final line = _lines[index];
            final isActive = index == active;
            final progress = lyricLineProgress(_lines, index, player.position, songDuration: player.duration);
            return _LyricLineTile(
              key: ValueKey('$style-$index'),
              line: line,
              active: isActive,
              passed: index < active,
              style: style,
              progress: progress,
              positionMs: player.position.inMilliseconds,
              animate: animate,
              onDark: widget.onDark,
              onTap: style.supportsTapSeek ? () => _onSelectLyric(index) : null,
            );
          },
        ),
      );
    });
  }
}

class _LyricPlaceholder extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool loading;
  final bool onDark;
  const _LyricPlaceholder({required this.icon, required this.title, this.subtitle, this.loading = false, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading)
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.2, color: AppColors.accent))
          else
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: onDark ? Colors.white.withOpacity(0.14) : Colors.white.withOpacity(0.65), shape: BoxShape.circle),
              child: Icon(icon, size: 24, color: onDark ? Colors.white54 : AppColors.faint),
            ),
          const SizedBox(height: 12),
          Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600, color: onDark ? Colors.white70 : AppColors.sub)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!, style: AppText.caption.copyWith(color: onDark ? Colors.white38 : AppColors.faint)),
          ],
        ],
      ),
    );
  }
}

class _LyricLineTile extends StatelessWidget {
  final LyricLine line;
  final bool active;
  final bool passed;
  final LyricAnimationStyle style;
  final double progress;
  final int positionMs;
  final VoidCallback? onTap;
  final bool animate;
  final bool onDark;

  const _LyricLineTile({
    super.key,
    required this.line,
    required this.active,
    required this.passed,
    required this.style,
    required this.progress,
    required this.positionMs,
    required this.onTap,
    this.animate = true,
    this.onDark = false,
  });

  Color get _ink => onDark ? const Color(0xFFF7F5FF) : AppColors.ink;
  Color get _inkSoft => onDark ? const Color(0xFFDCD8F5) : AppColors.inkSoft;
  Color get _accentDeep => onDark ? const Color(0xFFCFC2FF) : AppColors.accentDeep;
  Color get _accentSoft => onDark ? const Color(0x33CFC2FF) : AppColors.accentSoft;
  Color get _sub => onDark ? const Color(0xB8FFFFFF) : AppColors.sub;

  @override
  Widget build(BuildContext context) {
    final Widget text;
    if (!animate) {
      text = _buildStatic();
    } else {
      switch (style) {
        case LyricAnimationStyle.focus:
          text = _buildFocus();
        case LyricAnimationStyle.rise:
          text = _buildRise();
        case LyricAnimationStyle.karaoke:
          text = _buildKaraoke();
        case LyricAnimationStyle.pulse:
          text = _buildPulse();
        case LyricAnimationStyle.typewriter:
          text = _buildTypewriter();
        case LyricAnimationStyle.wave:
          text = _buildWave();
        case LyricAnimationStyle.neon:
          text = _buildNeon();
        case LyricAnimationStyle.marker:
          text = _buildMarker();
        case LyricAnimationStyle.bounce:
          text = _buildBounce();
      }
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              text,
              if (line.translation.isNotEmpty) ...[
                const SizedBox(height: 2),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  style: TextStyle(
                    fontSize: active ? 13.5 : 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    height: 1.25,
                    color: active ? _accentDeep.withOpacity(0.9) : _sub.withOpacity(passed ? 0.20 : 0.38),
                  ),
                  child: Text(line.translation, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // Static: no motion, only a clear active-line highlight.
  Widget _buildStatic() {
    return AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 160),
      style: TextStyle(
        fontSize: active ? 19.5 : 16.5,
        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        height: 1.3,
        color: active ? _ink : _ink.withOpacity(passed ? 0.28 : 0.48),
      ),
      textAlign: TextAlign.center,
      child: Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }

  // 1) Focus: active line scales up, sheen flows strictly with line progress.
  Widget _buildFocus() {
    final baseStyle = TextStyle(
      fontSize: active ? 21.5 : 16.5,
      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
      height: 1.3,
      letterSpacing: active ? -0.4 : 0,
      color: active ? _ink : _ink.withOpacity(passed ? 0.26 : 0.46),
    );
    final child = AnimatedScale(
      scale: active ? 1.04 : 1.0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 200),
        style: baseStyle,
        textAlign: TextAlign.center,
        child: Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
    if (!active) return child;
    // Sheen position maps 0..1 to the singing progress of this exact line, so
    // it always finishes when the next line begins (never early, never late).
    final t = progress;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment(-1.2 + t * 2.4, -0.4),
        end: Alignment(-0.2 + t * 2.4, 0.4),
        colors: [_ink, _accentDeep, AppColors.accentWarm, _accentDeep, _ink],
        stops: const [0.0, 0.28, 0.5, 0.72, 1.0],
      ).createShader(bounds),
      child: child,
    );
  }

  // 2) Rise: active line floats upward while previous lines recede.
  Widget _buildRise() {
    return AnimatedSlide(
      offset: active ? Offset.zero : const Offset(0, 0.10),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: active ? 1 : (passed ? 0.26 : 0.48),
        duration: const Duration(milliseconds: 200),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: active ? 22 : 0,
              height: active ? 3 : 0,
              margin: EdgeInsets.only(bottom: active ? 5 : 0),
              decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(2)),
            ),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              style: TextStyle(
                fontSize: active ? 21 : 16.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                height: 1.25,
                letterSpacing: active ? 0.2 : 0,
                color: active ? _ink : _inkSoft,
                shadows: active ? const [Shadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 4))] : null,
              ),
              textAlign: TextAlign.center,
              child: Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }

  // 3) Karaoke: sweep exactly the text's own width with the line progress.
  Widget _buildKaraoke() {
    final base = TextStyle(
      fontSize: active ? 21 : 16.5,
      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
      height: 1.28,
      letterSpacing: active ? -0.2 : 0,
      color: active ? _ink.withOpacity(0.20) : _ink.withOpacity(passed ? 0.26 : 0.44),
    );
    if (!active) {
      return AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 180),
        style: base,
        textAlign: TextAlign.center,
        child: Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
      );
    }
    // Stack sizes itself to the text (no full-width spacer), so a linear sweep
    // over progress 0..1 lights up exactly one character at a time.
    return Stack(
      alignment: Alignment.center,
      children: [
        Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: base),
        ClipRect(
          clipper: _SweepClipper(progress),
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              colors: [AppColors.accent, _accentDeep, AppColors.accentWarm],
            ).createShader(bounds),
            child: Text(
              line.text,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: base.copyWith(color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  // 4) Pulse: active line breathes with the playback clock.
  Widget _buildPulse() {
    final beat = 0.5 + 0.5 * math.sin(positionMs / 1000 * math.pi * 1.6);
    final scale = active ? 1.0 + 0.028 * beat : 1.0;
    final glow = active ? 0.42 * beat : 0.0;
    return AnimatedScale(
      scale: scale,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 200),
        style: TextStyle(
          fontSize: active ? 21.5 : 16.5,
          fontWeight: active ? FontWeight.w800 : FontWeight.w500,
          height: 1.3,
          color: active ? Color.lerp(_ink, _accentDeep, 0.55 + 0.35 * beat)! : _ink.withOpacity(passed ? 0.26 : 0.46),
          shadows: active
              ? [Shadow(color: AppColors.accent.withOpacity(glow), blurRadius: 16 + 8 * beat, offset: const Offset(0, 2))]
              : null,
        ),
        textAlign: TextAlign.center,
        child: Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  // 5) Typewriter: characters appear one by one strictly following progress.
  Widget _buildTypewriter() {
    final base = TextStyle(
      fontSize: active ? 21.5 : 16.5,
      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
      height: 1.32,
      letterSpacing: active ? 0.4 : 0,
    );
    if (!active) {
      return Text(
        line.text,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: base.copyWith(color: _ink.withOpacity(passed ? 0.26 : 0.46)),
      );
    }
    final chars = line.text.split('');
    final shown = (chars.length * progress.clamp(0.0, 1.0)).round().clamp(0, chars.length);
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < chars.length; i++)
            TextSpan(
              text: chars[i],
              style: base.copyWith(
                color: i < shown ? Color.lerp(_ink, _accentDeep, 0.35) : _ink.withOpacity(0.16),
                shadows: i == shown - 1 && i < chars.length
                    ? [Shadow(color: AppColors.accent.withOpacity(0.45), blurRadius: 12)]
                    : null,
              ),
            ),
        ],
      ),
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  // 6) Wave: ambient character wave driven by the playback clock.
  Widget _buildWave() {
    final base = TextStyle(
      fontSize: active ? 21.5 : 16.5,
      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
      height: 1.32,
    );
    if (!active) {
      return Text(
        line.text,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: base.copyWith(color: _ink.withOpacity(passed ? 0.26 : 0.46)),
      );
    }
    final chars = line.text.split('');
    final t = positionMs / 1000.0;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 2,
      children: [
        for (var i = 0; i < chars.length; i++)
          Transform.translate(
            offset: Offset(0, -3.4 * math.sin(t * math.pi * 2.1 + i * 0.55)),
            child: Text(
              chars[i],
              style: base.copyWith(
                color: Color.lerp(_ink, _accentDeep, 0.30 + 0.30 * math.sin(t * math.pi * 2.1 + i * 0.55).abs()),
              ),
            ),
          ),
      ],
    );
  }

  // 7) Neon: ambient neon flicker driven by the playback clock.
  Widget _buildNeon() {
    final base = TextStyle(
      fontSize: active ? 21.5 : 16.5,
      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
      height: 1.32,
      letterSpacing: active ? 0.6 : 0,
    );
    if (!active) {
      return Text(
        line.text,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: base.copyWith(color: _ink.withOpacity(passed ? 0.26 : 0.46)),
      );
    }
    final chars = line.text.split('');
    final t = positionMs / 1000.0;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 2,
      children: [
        for (var i = 0; i < chars.length; i++)
          Builder(builder: (context) {
            final beat = 0.5 + 0.5 * math.sin(t * math.pi * 3.0 + i * 0.7);
            return Text(
              chars[i],
              style: base.copyWith(
                color: Color.lerp(AppColors.accent, AppColors.accentWarm, beat),
                shadows: [
                  Shadow(color: AppColors.accent.withOpacity(0.35 + 0.45 * beat), blurRadius: 8 + 9 * beat),
                  Shadow(color: AppColors.accentWarm.withOpacity(0.25 + 0.3 * (1 - beat)), blurRadius: 14 + 6 * (1 - beat)),
                ],
              ),
            );
          }),
      ],
    );
  }

  // 8) Marker: a highlighter sweeps across the text with the singing progress.
  Widget _buildMarker() {
    final dim = TextStyle(
      fontSize: active ? 21 : 16.5,
      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
      height: 1.32,
      color: active ? _ink.withOpacity(0.25) : _ink.withOpacity(passed ? 0.26 : 0.46),
    );
    if (!active) {
      return Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: dim);
    }
    final lit = dim.copyWith(color: _ink, fontWeight: FontWeight.w800);
    return Stack(
      alignment: Alignment.center,
      children: [
        ClipRect(
          clipper: _SweepClipper(progress),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(color: _accentSoft, borderRadius: BorderRadius.circular(5)),
            child: Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: lit),
          ),
        ),
        Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: dim),
        ClipRect(
          clipper: _SweepClipper(progress),
          child: Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: lit),
        ),
      ],
    );
  }

  // 9) Bounce: each character pops up as the singing progress reaches it.
  Widget _buildBounce() {
    final base = TextStyle(
      fontSize: active ? 21 : 16.5,
      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
      height: 1.36,
    );
    if (!active) {
      return Text(
        line.text,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: base.copyWith(color: _ink.withOpacity(passed ? 0.26 : 0.46)),
      );
    }
    final chars = line.text.split('');
    final head = progress.clamp(0.0, 1.0) * chars.length;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 2,
      children: [
        for (var i = 0; i < chars.length; i++) ...[
          Builder(builder: (context) {
            final delta = head - i;
            final lift = delta > 0 && delta < 1.6 ? math.sin(delta / 1.6 * math.pi) : 0.0;
            final sung = delta >= 0;
            return Transform.translate(
              offset: Offset(0, -6.5 * lift),
              child: Text(
                chars[i],
                style: base.copyWith(
                  color: sung ? Color.lerp(_ink, _accentDeep, 0.25 + 0.6 * lift) : _ink.withOpacity(0.22),
                  shadows: lift > 0.1 ? [Shadow(color: AppColors.accent.withOpacity(0.4 * lift), blurRadius: 10)] : null,
                ),
              ),
            );
          }),
        ],
      ],
    );
  }
}

class _SweepClipper extends CustomClipper<Rect> {
  final double progress;
  _SweepClipper(this.progress);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * progress.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(covariant _SweepClipper oldClipper) => (oldClipper.progress - progress).abs() > 0.002;
}

/// Compact horizontal selector for lyric animation styles.
class LyricStyleSelector extends StatelessWidget {
  final bool onDark;
  const LyricStyleSelector({super.key, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return ClipRect(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(right: 2),
        child: Row(
          children: LyricAnimationStyle.values.map((style) {
            final active = settings.lyricStyle == style;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _StylePill(
                style: style,
                active: active,
                onDark: onDark,
                onTap: () => settings.setLyricStyle(style),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _StylePill extends StatelessWidget {
  final LyricAnimationStyle style;
  final bool active;
  final bool onDark;
  final VoidCallback onTap;
  const _StylePill({required this.style, required this.active, required this.onDark, required this.onTap});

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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? (onDark ? Colors.white : AppColors.ink)
              : (onDark ? Colors.white.withOpacity(0.14) : Colors.white.withOpacity(0.72)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? Colors.transparent : (onDark ? Colors.white.withOpacity(0.22) : Colors.white.withOpacity(0.9)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_icon, size: 14, color: active ? (onDark ? AppColors.ink : Colors.white) : (onDark ? Colors.white70 : AppColors.sub)),
            const SizedBox(width: 5),
            Text(
              style.label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? (onDark ? AppColors.ink : Colors.white) : (onDark ? Colors.white : AppColors.inkSoft),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sample lyric used by the settings preview. Self-contained so the preview
/// works without any track loaded.
const List<LyricLine> kPreviewLyricLines = [
  LyricLine(time: Duration(milliseconds: 0), text: '晚风掠过城市的天际线'),
  LyricLine(time: Duration(milliseconds: 2600), text: '把没说完的话交给夜色'),
  LyricLine(time: Duration(milliseconds: 5200), text: '路灯一盏一盏亮起来'),
  LyricLine(time: Duration(milliseconds: 7800), text: '像心跳落在安静的街'),
  LyricLine(time: Duration(milliseconds: 10400), text: '我们在旋律里慢慢靠近'),
  LyricLine(time: Duration(milliseconds: 13000), text: '让这一刻停留得久一点'),
];

/// Looping, self-driven lyric animation preview used in the settings center.
class LyricAnimationPreview extends StatefulWidget {
  final LyricAnimationStyle style;
  final bool animate;
  final double height;
  final bool externalClock;
  final Duration clock;

  /// When [externalClock] is true the preview follows [clock] instead of its
  /// own ticker (useful in tests and static showcases).
  const LyricAnimationPreview({
    super.key,
    required this.style,
    required this.animate,
    this.height = 260,
    this.externalClock = false,
    this.clock = Duration.zero,
  });

  @override
  State<LyricAnimationPreview> createState() => _LyricAnimationPreviewState();
}

class _LyricAnimationPreviewState extends State<LyricAnimationPreview> with SingleTickerProviderStateMixin {
  static const Duration _loop = Duration(milliseconds: 15600);
  Timer? _ticker;
  Duration _elapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    if (!widget.externalClock) {
      _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (!mounted) return;
        setState(() {
          _elapsed += const Duration(milliseconds: 50);
          if (_elapsed >= _loop) _elapsed = Duration.zero;
        });
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = widget.externalClock ? Duration(milliseconds: widget.clock.inMilliseconds % _loop.inMilliseconds) : _elapsed;
    final active = activeLyricIndex(kPreviewLyricLines, clock);
    const window = 4;
    final start = (active - 1).clamp(0, kPreviewLyricLines.length - window);
    final visible = kPreviewLyricLines.sublist(start, start + window);
    final activeVisible = active - start;
    return SizedBox(
      height: widget.height,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < visible.length; i++)
            SizedBox(
              height: (widget.height / window).clamp(48.0, 74.0),
              child: _LyricLineTile(
                key: ValueKey('preview-${widget.style.name}-$start-$i'),
                line: visible[i],
                active: i == activeVisible,
                passed: i < activeVisible,
                style: widget.style,
                progress: lyricLineProgress(kPreviewLyricLines, start + i, clock, songDuration: _loop),
                positionMs: clock.inMilliseconds,
                animate: widget.animate,
                onTap: null,
              ),
            ),
        ],
      ),
    );
  }
}
