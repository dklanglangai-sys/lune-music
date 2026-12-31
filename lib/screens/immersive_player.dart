import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show ImageFilter, FontFeature;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/artwork_loader.dart';
import '../services/cover_palette.dart';
import '../services/download_controller.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../utils/formatters.dart';
import '../utils/lyric_parser.dart';
import '../widgets/animated_lyrics.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/download_actions.dart';
import '../widgets/queue_drawer.dart';
import '../widgets/track_actions.dart';

/// Immersive ("cinematic") playback page shown when `immersivePlayback` is on.
///
/// Design: Premium Cinematic Music Player — deep blue / purple / black
/// gradient derived from the current album cover, a blurred cover backdrop
/// with a dark scrim, one large square cover (with a vinyl disc peeking out),
/// minimal track info, a full-width progress bar and five controls only:
/// 喜欢 · 下载 · 播放/暂停 · 播放队列 · 更多. Lyrics stay hidden by default and
/// are toggled from the top bar ("词"), sliding into the right column on
/// landscape or the middle area on portrait. Exactly one lyric view is ever
/// mounted.
class ImmersivePlayerView extends StatefulWidget {
  final Track track;
  final PlayerController player;
  final VoidCallback onBack;
  final VoidCallback onExitImmersive;

  const ImmersivePlayerView({
    super.key,
    required this.track,
    required this.player,
    required this.onBack,
    required this.onExitImmersive,
  });

  @override
  State<ImmersivePlayerView> createState() => _ImmersivePlayerViewState();
}

class _ImmersivePlayerViewState extends State<ImmersivePlayerView> {
  bool _lyricsOpen = false;
  CoverPalette _palette = CoverPalette.fallback;
  Uint8List? _artBytes;
  String _artKey = '';
  int _loadToken = 0;

  PlayerController get _player => widget.player;

  String? get _artUrl {
    final own = widget.track.artworkUrl?.trim() ?? '';
    if (own.isNotEmpty) return own;
    final resolved = _player.resolved?.artworkUrl?.trim() ?? '';
    return resolved.isEmpty ? null : resolved;
  }

  String get _paletteKey {
    final t = widget.track;
    return '${t.id}|${t.paletteKey}|${t.coverPath ?? ''}|${_artUrl ?? ''}';
  }

  @override
  void initState() {
    super.initState();
    _palette = CoverPaletteExtractor.cached(_paletteKey) ?? CoverPalette.fallback;
    _player.addListener(_onPlayerChanged);
    unawaited(_loadArtwork());
  }

  @override
  void didUpdateWidget(covariant ImmersivePlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_onPlayerChanged);
      widget.player.addListener(_onPlayerChanged);
    }
    if (oldWidget.track.id != widget.track.id || oldWidget.track.coverPath != widget.track.coverPath) {
      _artKey = '';
      _artBytes = null;
      _palette = CoverPaletteExtractor.cached(_paletteKey) ?? CoverPalette.fallback;
      _lyricsOpen = false;
      unawaited(_loadArtwork());
    }
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    // Resolved artwork may arrive after the track starts loading; pick it up
    // so the backdrop follows the real cover.
    if (!mounted) return;
    final key = _paletteKey;
    if (key != _artKey) unawaited(_loadArtwork());
  }

  Future<void> _loadArtwork() async {
    final key = _paletteKey;
    if (key == _artKey) return;
    _artKey = key;
    final token = ++_loadToken;
    final cached = CoverPaletteExtractor.cached(key);
    if (cached != null && cached != _palette) {
      if (mounted) setState(() => _palette = cached);
    }
    Uint8List? bytes;
    try {
      bytes = await CoverPaletteExtractor.bytesFor(path: widget.track.coverPath, url: _artUrl);
    } catch (_) {
      bytes = null;
    }
    if (bytes != null && !ArtworkLoader.isLikelyImage(bytes)) bytes = null;
    if (!mounted || token != _loadToken) return;
    if (bytes != null) {
      setState(() => _artBytes = bytes);
    }
    final palette = cached ??
        await CoverPaletteExtractor.paletteFor(
          path: widget.track.coverPath,
          url: _artUrl,
          cacheKey: key,
          bytes: bytes,
        );
    if (!mounted || token != _loadToken) return;
    if (palette != _palette) setState(() => _palette = palette);
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    return Scaffold(
      backgroundColor: _palette.night,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _CinematicBackdrop(palette: _palette, bytes: _artBytes),
          SafeArea(
            child: LayoutBuilder(builder: (context, constraints) {
              final landscape = constraints.maxWidth >= constraints.maxHeight;
              return landscape
                  ? _buildLandscape(context, constraints, track)
                  : _buildPortrait(context, constraints, track);
            }),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Shared

  Widget _topBar(BuildContext context, {double scale = 1.0}) {
    final d = (44.0 * scale).clamp(40.0, 48.0).toDouble();
    return SizedBox(
      height: d,
      child: Row(
        children: [
          _CineCircleButton(
            icon: Icons.arrow_back_rounded,
            diameter: d,
            tooltip: '返回',
            onTap: widget.onBack,
          ),
          const Spacer(),
          _LyricToggleButton(
            diameter: d,
            active: _lyricsOpen,
            palette: _palette,
            onTap: () => setState(() => _lyricsOpen = !_lyricsOpen),
          ),
          const SizedBox(width: 10),
          _CineCircleButton(
            icon: Icons.fullscreen_exit_rounded,
            diameter: d,
            tooltip: '退出沉浸式播放',
            onTap: widget.onExitImmersive,
          ),
        ],
      ),
    );
  }

  Widget _swapTransition(Widget child, Animation<double> animation) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0.04, 0), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }

  Widget _lyricPanel(BuildContext context) {
    return SizedBox.expand(
      child: _CinematicLyricPanel(player: _player, palette: _palette),
    );
  }

  // --------------------------------------------------------------- Landscape

  Widget _buildLandscape(BuildContext context, BoxConstraints c, Track track) {
    final w = c.maxWidth;
    final h = c.maxHeight;
    final s = (h / 400.0).clamp(0.78, 1.35).toDouble();
    final padH = (w * 0.032).clamp(20.0, 56.0).toDouble();
    final padV = (h * 0.03).clamp(8.0, 24.0).toDouble();

    return Padding(
      padding: EdgeInsets.fromLTRB(padH, padV * 0.5, padH, padV),
      child: Column(
        children: [
          KeyedSubtree(key: const ValueKey('immersive-topbar'), child: _topBar(context, scale: s.clamp(0.92, 1.12))),
          const SizedBox(height: 2),
          Expanded(
            child: LayoutBuilder(builder: (context, body) {
              final coverSize = math
                  .min(body.maxHeight - 16, math.min(w * 0.30, 430.0))
                  .clamp(104.0, 420.0)
                  .toDouble();
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    widthFactor: 1,
                    child: _CoverShowcase(
                      key: const ValueKey('immersive-cover'),
                      track: track,
                      artUrl: _artUrl,
                      size: coverSize,
                      palette: _palette,
                    ),
                  ),
                  SizedBox(width: (coverSize * 0.17) + (26.0 * s)),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        fit: StackFit.expand,
                        children: [...previous, if (current != null) current],
                      ),
                      transitionBuilder: _swapTransition,
                      child: _lyricsOpen
                          ? KeyedSubtree(key: const ValueKey('immersive-lyric-panel'), child: _lyricPanel(context))
                          : KeyedSubtree(
                              key: const ValueKey('immersive-info'),
                              child: _LandscapeInfo(
                                track: track,
                                player: _player,
                                palette: _palette,
                                scale: s,
                              ),
                            ),
                    ),
                  ),
                ],
              );
            }),
          ),
          SizedBox(height: 4 * s),
          KeyedSubtree(
            key: const ValueKey('immersive-scrubber'),
            child: _CinematicScrubber(player: _player, palette: _palette, scale: s),
          ),
          SizedBox(height: 4 * s),
          KeyedSubtree(
            key: const ValueKey('immersive-controls'),
            child: _CinematicControls(
              track: track,
              player: _player,
              palette: _palette,
              scale: s,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- Portrait

  Widget _buildPortrait(BuildContext context, BoxConstraints c, Track track) {
    final w = c.maxWidth;
    final h = c.maxHeight;
    final s = (w / 390.0).clamp(0.86, 1.18).toDouble();
    final coverSize = math.min(w * 0.60, math.min(h * 0.34, 320.0)).clamp(140.0, 320.0).toDouble();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
      child: Column(
        children: [
          KeyedSubtree(key: const ValueKey('immersive-topbar'), child: _topBar(context, scale: s)),
          const SizedBox(height: 2),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.center,
                fit: StackFit.expand,
                children: [...previous, if (current != null) current],
              ),
              transitionBuilder: _swapTransition,
              child: _lyricsOpen
                  ? KeyedSubtree(key: const ValueKey('immersive-lyric-panel'), child: _lyricPanel(context))
                  : KeyedSubtree(
                      key: const ValueKey('immersive-info'),
                      child: _PortraitInfo(
                        track: track,
                        player: _player,
                        palette: _palette,
                        coverSize: coverSize,
                        scale: s,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          KeyedSubtree(
            key: const ValueKey('immersive-scrubber'),
            child: _CinematicScrubber(player: _player, palette: _palette, scale: s),
          ),
          const SizedBox(height: 10),
          KeyedSubtree(
            key: const ValueKey('immersive-controls'),
            child: _CinematicControls(
              track: track,
              player: _player,
              palette: _palette,
              scale: s,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Backdrop

class _CinematicBackdrop extends StatelessWidget {
  final CoverPalette palette;
  final Uint8List? bytes;
  const _CinematicBackdrop({required this.palette, required this.bytes});

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(p.deep, p.night, 0.18)!,
                p.night,
                const Color(0xFF02030A),
              ],
              stops: const [0.0, 0.58, 1.0],
            ),
          ),
        ),
        if (bytes != null)
          Positioned.fill(
            child: ClipRect(
              child: Transform.scale(
                scale: 1.24,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 44, sigmaY: 44, tileMode: TileMode.decal),
                  child: Opacity(
                    opacity: 0.78,
                    child: Image.memory(
                      bytes!,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      cacheWidth: 360,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.low,
                    ),
                  ),
                ),
              ),
            ),
          )
        else ...[
          Positioned(
            top: -180,
            right: -120,
            child: _GlowBlob(color: p.primary.withOpacity(0.38), size: 520),
          ),
          Positioned(
            bottom: -220,
            left: -160,
            child: _GlowBlob(color: p.secondary.withOpacity(0.34), size: 560),
          ),
        ],
        // Cinematic colour wash that ties the cover blur to the extracted palette.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.55, -0.35),
              radius: 1.15,
              colors: [p.primary.withOpacity(0.24), Colors.transparent],
            ),
          ),
        ),
        // Dark scrim so white text always stays readable.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                p.night.withOpacity(0.54),
                p.night.withOpacity(0.18),
                p.night.withOpacity(0.70),
              ],
              stops: const [0.0, 0.46, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

class _GlowBlob extends StatelessWidget {
  final Color color;
  final double size;
  const _GlowBlob({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withOpacity(0.0)]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Cover

class _CoverShowcase extends StatelessWidget {
  final Track track;
  final String? artUrl;
  final double size;
  final CoverPalette palette;
  const _CoverShowcase({super.key, required this.track, this.artUrl, required this.size, required this.palette});

  @override
  Widget build(BuildContext context) {
    final disc = size * 0.84;
    final radius = size * 0.055;
    return SizedBox(
      width: size * 1.17,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Vinyl disc peeking out from behind the cover.
          Positioned(
            left: size * 0.33,
            top: (size - disc) / 2,
            child: CustomPaint(
              size: Size.square(disc),
              painter: _VinylPainter(palette: palette),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: Container(
              key: const ValueKey('immersive-cover-art'),
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.46),
                    blurRadius: size * 0.14,
                    offset: Offset(0, size * 0.07),
                  ),
                  BoxShadow(
                    color: palette.primary.withOpacity(0.34),
                    blurRadius: size * 0.24,
                    spreadRadius: -size * 0.03,
                  ),
                ],
              ),
              child: CoverArt(
                track: track,
                artworkUrl: artUrl,
                size: size,
                radius: radius,
                shadow: false,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VinylPainter extends CustomPainter {
  final CoverPalette palette;
  const _VinylPainter({required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF24213F), Color(0xFF0A0814)],
          stops: [0.35, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withOpacity(0.055);
    for (var i = 0; i < 7; i++) {
      canvas.drawCircle(c, r * (0.60 + i * 0.05), groove);
    }

    // Soft light sweep across the vinyl.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          colors: [
            Colors.white.withOpacity(0.0),
            Colors.white.withOpacity(0.16),
            Colors.white.withOpacity(0.0),
            palette.primary.withOpacity(0.14),
            Colors.white.withOpacity(0.0),
          ],
          stops: const [0.0, 0.12, 0.26, 0.60, 0.82],
          transform: const GradientRotation(-0.7),
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Centre label in the palette's primary → secondary gradient.
    final labelR = r * 0.34;
    canvas.drawCircle(
      c,
      labelR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.highlight, palette.primary, palette.secondary],
        ).createShader(Rect.fromCircle(center: c, radius: labelR)),
    );
    canvas.drawCircle(c, labelR, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.0..color = Colors.white.withOpacity(0.25));
    canvas.drawCircle(c, r * 0.045, Paint()..color = const Color(0xFF0A0814));

    canvas.drawCircle(
      c,
      r - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withOpacity(0.15),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylPainter oldDelegate) => oldDelegate.palette != palette;
}

// ---------------------------------------------------------------- Info (landscape / portrait)

class _LandscapeInfo extends StatelessWidget {
  final Track track;
  final PlayerController player;
  final CoverPalette palette;
  final double scale;
  const _LandscapeInfo({required this.track, required this.player, required this.palette, required this.scale});

  @override
  Widget build(BuildContext context) {
    final titleSize = (31.0 * scale).clamp(21.0, 42.0).toDouble();
    final artistSize = (15.5 * scale).clamp(12.5, 20.0).toDouble();
    return SizedBox.expand(
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Padding(
            padding: EdgeInsets.only(right: 20 * scale),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  key: const ValueKey('immersive-title'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: titleSize,
                    fontWeight: FontWeight.w800,
                    height: 1.16,
                    letterSpacing: -0.8,
                    color: Colors.white,
                    shadows: [Shadow(color: Colors.black.withOpacity(0.35), blurRadius: 18, offset: const Offset(0, 4))],
                  ),
                ),
                SizedBox(height: 8 * scale),
                Text(
                  track.displayArtist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: artistSize,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.2,
                    color: Colors.white.withOpacity(0.78),
                  ),
                ),
                SizedBox(height: 14 * scale),
                _AccentUnderline(palette: palette, width: 44 * scale),
                SizedBox(height: 14 * scale),
                _TrackMetaLine(track: track, scale: scale),
                _NowLyricLine(player: player, palette: palette, fontSize: 15.5 * scale, scale: scale),
                _CinematicStatus(track: track, player: player, palette: palette, alignCenter: false),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PortraitInfo extends StatelessWidget {
  final Track track;
  final PlayerController player;
  final CoverPalette palette;
  final double coverSize;
  final double scale;
  const _PortraitInfo({
    required this.track,
    required this.player,
    required this.palette,
    required this.coverSize,
    required this.scale,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      return SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 10),
                // Shift by the vinyl peek width so the square artwork itself
                // is optically centred on portrait screens.
                Padding(
                  padding: EdgeInsets.only(left: coverSize * 0.17),
                  child: _CoverShowcase(
                    key: const ValueKey('immersive-cover'),
                    track: track,
                    artUrl: (track.artworkUrl?.trim().isNotEmpty ?? false)
                        ? track.artworkUrl!.trim()
                        : player.resolved?.artworkUrl,
                    size: coverSize,
                    palette: palette,
                  ),
                ),
                SizedBox(height: 26 * scale),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    track.title,
                    key: const ValueKey('immersive-title'),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 24 * scale,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                      letterSpacing: -0.5,
                      color: Colors.white,
                      shadows: [Shadow(color: Colors.black.withOpacity(0.35), blurRadius: 16, offset: const Offset(0, 3))],
                    ),
                  ),
                ),
                SizedBox(height: 7 * scale),
                Text(
                  track.displayArtist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5 * scale,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withOpacity(0.78),
                  ),
                ),
                SizedBox(height: 12 * scale),
                _AccentUnderline(palette: palette, width: 40 * scale),
                SizedBox(height: 10 * scale),
                _TrackMetaLine(track: track, scale: scale, center: true),
                _NowLyricLine(player: player, palette: palette, fontSize: 14.5 * scale, scale: scale, center: true),
                _CinematicStatus(track: track, player: player, palette: palette, alignCenter: true),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _AccentUnderline extends StatelessWidget {
  final CoverPalette palette;
  final double width;
  const _AccentUnderline({required this.palette, required this.width});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 3,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(2),
        gradient: LinearGradient(colors: [palette.highlight, palette.secondary]),
      ),
    );
  }
}

/// Concise, meaningful song info (album + release year). Never shows
/// placeholder text or source labels.
class _TrackMetaLine extends StatelessWidget {
  final Track track;
  final double scale;
  final bool center;
  const _TrackMetaLine({required this.track, required this.scale, this.center = false});

  @override
  Widget build(BuildContext context) {
    final album = track.album.trim();
    final hasAlbum = album.isNotEmpty && album != '未知专辑';
    final year = track.year;
    final parts = <String>[
      if (hasAlbum) '《$album》',
      if (year != null && year > 0) '$year',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 12 * scale, bottom: 8 * scale),
      child: Text(
        parts.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: center ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontSize: 12.5 * scale,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
          color: Colors.white.withOpacity(0.54),
        ),
      ),
    );
  }
}

/// Single-line current lyric preview under the track info. Follows the active
/// lyric line and rebuilds only itself; hidden while the lyric panel is open.
class _NowLyricLine extends StatefulWidget {
  final PlayerController player;
  final CoverPalette palette;
  final double fontSize;
  final double scale;
  final bool center;
  const _NowLyricLine({
    required this.player,
    required this.palette,
    required this.fontSize,
    required this.scale,
    this.center = false,
  });

  @override
  State<_NowLyricLine> createState() => _NowLyricLineState();
}

class _NowLyricLineState extends State<_NowLyricLine> {
  String? _raw;
  String? _trans;
  List<LyricLine> _lines = const [];

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    if (player.lyric != _raw || player.translation != _trans) {
      _raw = player.lyric;
      _trans = player.translation;
      _lines = parseLyric(_raw, translation: _trans);
    }
    final height = widget.fontSize * 1.6;
    if (_lines.isEmpty) return SizedBox(height: height);
    final idx = activeLyricIndex(_lines, player.position).clamp(0, _lines.length - 1);
    final text = _lines[idx].text.trim();
    if (text.isEmpty) return SizedBox(height: height);
    return SizedBox(
      height: height,
      child: Align(
        alignment: widget.center ? Alignment.center : Alignment.centerLeft,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          child: Text(
            text,
            key: ValueKey(text),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: widget.center ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: widget.fontSize,
              fontWeight: FontWeight.w500,
              height: 1.4,
              letterSpacing: 0.2,
              color: Colors.white.withOpacity(0.86),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Status (loading / error)

class _CinematicStatus extends StatelessWidget {
  final Track track;
  final PlayerController player;
  final CoverPalette palette;
  final bool alignCenter;
  const _CinematicStatus({
    required this.track,
    required this.player,
    required this.palette,
    required this.alignCenter,
  });

  @override
  Widget build(BuildContext context) {
    final error = context.select<PlayerController, String?>((p) => p.error);
    final loading = context.select<PlayerController, bool>((p) => p.isLoading);
    if (error == null && !loading) return const SizedBox.shrink();
    final queueLen = context.select<PlayerController, int>((p) => p.queue.length);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Align(
        alignment: alignCenter ? Alignment.center : Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: alignCenter ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            if (loading && error == null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 1.8, color: palette.highlight),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    track.isLocal ? '正在加载本地音乐…' : '正在加载音源…',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: Colors.white.withOpacity(0.72)),
                  ),
                ],
              ),
            if (error != null)
              Container(
                key: const ValueKey('immersive-error'),
                constraints: const BoxConstraints(maxWidth: 420),
                padding: const EdgeInsets.fromLTRB(14, 11, 12, 9),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.36),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withOpacity(0.14)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(Icons.error_outline_rounded, size: 17, color: const Color(0xFFFF8A8A).withOpacity(0.95)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            error,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, height: 1.45, fontWeight: FontWeight.w600, color: Colors.white.withOpacity(0.9)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _CinePillButton(
                          label: '重试一次',
                          icon: Icons.refresh_rounded,
                          primary: true,
                          palette: palette,
                          onTap: player.retryCurrent,
                        ),
                        if (queueLen > 1) ...[
                          const SizedBox(width: 8),
                          _CinePillButton(
                            label: '下一首',
                            icon: Icons.skip_next_rounded,
                            palette: palette,
                            onTap: player.skipAfterError,
                          ),
                        ],
                        const Spacer(),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: player.dismissError,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: Text(
                              '知道了',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white.withOpacity(0.6)),
                            ),
                          ),
                        ),
                      ],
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

class _CinePillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool primary;
  final CoverPalette palette;
  final VoidCallback onTap;
  const _CinePillButton({
    required this.label,
    required this.icon,
    required this.palette,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.94,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          gradient: primary ? palette.accentGradient : null,
          color: primary ? null : Colors.white.withOpacity(0.12),
          border: primary ? null : Border.all(color: Colors.white.withOpacity(0.16)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: Colors.white),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Lyric panel

class _CinematicLyricPanel extends StatelessWidget {
  final PlayerController player;
  final CoverPalette palette;
  const _CinematicLyricPanel({required this.player, required this.palette});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: Container(
          decoration: BoxDecoration(
            color: palette.night.withOpacity(0.50),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 16, 2),
                child: Row(
                  children: [
                    Icon(Icons.lyrics_rounded, size: 16, color: palette.highlight),
                    const SizedBox(width: 7),
                    Text(
                      '歌词',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: Colors.white.withOpacity(0.72),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: AnimatedLyricsView(player: player, onDark: true)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Scrubber

class _CinematicScrubber extends StatefulWidget {
  final PlayerController player;
  final CoverPalette palette;
  final double scale;
  const _CinematicScrubber({required this.player, required this.palette, required this.scale});

  @override
  State<_CinematicScrubber> createState() => _CinematicScrubberState();
}

class _CinematicScrubberState extends State<_CinematicScrubber> {
  double? _dragValue;

  Future<void> _commit(double fraction) async {
    await widget.player.seekFraction(fraction);
    if (mounted) setState(() => _dragValue = null);
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final totalMs = player.duration.inMilliseconds;
    final value = (_dragValue ?? player.progress).clamp(0.0, 1.0);
    final shown = _dragValue != null && totalMs > 0
        ? Duration(milliseconds: (totalMs * _dragValue!).round())
        : player.position;
    final timeStyle = TextStyle(
      fontSize: 12.5 * widget.scale,
      fontWeight: FontWeight.w600,
      color: Colors.white.withOpacity(_dragValue != null ? 0.95 : 0.76),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final labelWidth = 44.0 * widget.scale;
    return Row(
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(formatDuration(shown), maxLines: 1, style: timeStyle),
        ),
        SizedBox(width: 10 * widget.scale),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final frac = value.toDouble();
            final thumbX = (box.maxWidth * frac - 6.5).clamp(0.0, math.max(0.0, box.maxWidth - 13)).toDouble();
            void update(Offset local) {
              if (totalMs <= 0) return;
              setState(() => _dragValue = (local.dx / math.max(1.0, box.maxWidth)).clamp(0.0, 1.0));
            }

            return GestureDetector(
              key: const ValueKey('immersive-slider'),
              behavior: HitTestBehavior.opaque,
              onTapUp: totalMs <= 0
                  ? null
                  : (d) {
                      final next = (d.localPosition.dx / math.max(1.0, box.maxWidth)).clamp(0.0, 1.0);
                      unawaited(_commit(next));
                    },
              onHorizontalDragStart: totalMs <= 0 ? null : (d) => update(d.localPosition),
              onHorizontalDragUpdate: totalMs <= 0 ? null : (d) => update(d.localPosition),
              onHorizontalDragEnd: totalMs <= 0
                  ? null
                  : (_) {
                      final v = _dragValue;
                      if (v != null) unawaited(_commit(v));
                    },
              onHorizontalDragCancel: () {
                if (_dragValue != null) setState(() => _dragValue = null);
              },
              child: SizedBox(
                height: 26,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: 3.5,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: frac <= 0 ? 0.0001 : frac,
                      child: Container(
                        height: 3.5,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          gradient: LinearGradient(colors: [widget.palette.highlight, widget.palette.primary, widget.palette.secondary]),
                        ),
                      ),
                    ),
                    Positioned(
                      left: thumbX,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          boxShadow: [
                            BoxShadow(
                              color: widget.palette.primary.withOpacity(0.85),
                              blurRadius: _dragValue != null ? 16 : 11,
                              spreadRadius: _dragValue != null ? 1.5 : 0.5,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
        SizedBox(width: 10 * widget.scale),
        SizedBox(
          width: labelWidth,
          child: Text(
            formatDuration(player.duration > Duration.zero ? player.duration : Duration.zero),
            maxLines: 1,
            textAlign: TextAlign.right,
            style: timeStyle,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Controls

class _CinematicControls extends StatelessWidget {
  final Track track;
  final PlayerController player;
  final CoverPalette palette;
  final double scale;
  const _CinematicControls({
    required this.track,
    required this.player,
    required this.palette,
    required this.scale,
  });

  @override
  Widget build(BuildContext context) {
    final small = (46.0 * scale).clamp(40.0, 54.0).toDouble();
    final play = (64.0 * scale).clamp(52.0, 76.0).toDouble();
    final gap = (16.0 * scale).clamp(10.0, 22.0).toDouble();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _FavoriteButton(track: track, palette: palette, diameter: small),
        SizedBox(width: gap),
        _DownloadButton(track: track, palette: palette, diameter: small),
        SizedBox(width: gap),
        _CinePlayPauseButton(player: player, palette: palette, diameter: play),
        SizedBox(width: gap),
        _CineCircleButton(
          icon: Icons.queue_music_rounded,
          diameter: small,
          tooltip: '播放队列',
          onTap: () => openQueueDrawer(context),
        ),
        SizedBox(width: gap),
        _CineCircleButton(
          icon: Icons.more_horiz_rounded,
          diameter: small,
          tooltip: '更多',
          onTap: () => showTrackActions(context, track, allowExport: false),
        ),
      ],
    );
  }
}

class _CineCircleButton extends StatelessWidget {
  final IconData icon;
  final double diameter;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? foreground;
  final Color? background;
  const _CineCircleButton({
    required this.icon,
    required this.diameter,
    this.onTap,
    this.tooltip,
    this.foreground,
    this.background,
  });

  @override
  Widget build(BuildContext context) {
    Widget button = ScaleTap(
      onTap: onTap,
      pressedScale: 0.9,
      child: Container(
        width: diameter,
        height: diameter,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: background ?? Colors.white.withOpacity(0.10),
          border: Border.all(color: Colors.white.withOpacity(0.16), width: 1),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.16), blurRadius: 12, offset: const Offset(0, 4)),
          ],
        ),
        child: Icon(icon, size: diameter * 0.46, color: foreground ?? Colors.white),
      ),
    );
    if (tooltip != null) button = Tooltip(message: tooltip!, child: button);
    return button;
  }
}

class _LyricToggleButton extends StatelessWidget {
  final double diameter;
  final bool active;
  final CoverPalette palette;
  final VoidCallback onTap;
  const _LyricToggleButton({
    required this.diameter,
    required this.active,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: active ? '关闭歌词' : '显示歌词',
      child: ScaleTap(
        key: const ValueKey('immersive-lyric-toggle'),
        onTap: onTap,
        pressedScale: 0.9,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: diameter,
          height: diameter,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? null : Colors.white.withOpacity(0.10),
            gradient: active ? palette.accentGradient : null,
            border: active ? null : Border.all(color: Colors.white.withOpacity(0.16), width: 1),
            boxShadow: [
              BoxShadow(
                color: active ? palette.primary.withOpacity(0.45) : Colors.black.withOpacity(0.16),
                blurRadius: active ? 18 : 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Text(
            '词',
            style: TextStyle(
              fontSize: diameter * 0.42,
              fontWeight: FontWeight.w800,
              height: 1,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  final Track track;
  final CoverPalette palette;
  final double diameter;
  const _FavoriteButton({required this.track, required this.palette, required this.diameter});

  @override
  Widget build(BuildContext context) {
    final isFav = context.select<LibraryController, bool>((l) => l.isFavorite(track.id));
    final library = context.read<LibraryController>();
    return _CineCircleButton(
      icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      diameter: diameter,
      tooltip: isFav ? '取消喜欢' : '喜欢',
      foreground: isFav ? const Color(0xFFFF6B95) : Colors.white,
      background: isFav ? const Color(0x33FF6B95) : null,
      onTap: () => library.toggleFavorite(track),
    );
  }
}

/// Download action for the immersive controls. Local songs are already on the
/// device: they show the downloaded state and never expose an "导出" entry.
class _DownloadButton extends StatelessWidget {
  final Track track;
  final CoverPalette palette;
  final double diameter;
  const _DownloadButton({required this.track, required this.palette, required this.diameter});

  @override
  Widget build(BuildContext context) {
    DownloadController? download;
    LibraryController? library;
    try {
      download = context.watch<DownloadController>();
    } catch (_) {
      download = null;
    }
    try {
      library = context.watch<LibraryController>();
    } catch (_) {
      library = null;
    }
    if (track.isLocal) {
      return _CineCircleButton(
        icon: Icons.check_circle_rounded,
        diameter: diameter,
        tooltip: '已下载',
        foreground: const Color(0xFF6BE3A3),
        background: const Color(0x336BE3A3),
        onTap: () => showLuneSnack(
          context,
          '正在播放本地音乐，无需下载',
          success: true,
          icon: Icons.offline_pin_rounded,
        ),
      );
    }
    final downloaded = download != null && download.isDownloaded(track, library);
    if (downloaded) {
      return _CineCircleButton(
        icon: Icons.check_circle_rounded,
        diameter: diameter,
        tooltip: '已下载',
        foreground: const Color(0xFF6BE3A3),
        background: const Color(0x336BE3A3),
        onTap: () => showLuneSnack(
          context,
          '「${track.title}」已下载到本地，播放时会优先使用本地文件',
          success: true,
          icon: Icons.download_done_rounded,
        ),
      );
    }
    final active = download != null && download.tasks.any((t) => t.isUnfinished && DownloadController.sameSong(t.track, track));
    if (active) {
      return _CineCircleButton(
        icon: Icons.downloading_rounded,
        diameter: diameter,
        tooltip: '下载中',
        foreground: palette.highlight,
        onTap: () => showDownloadDialog(context, track),
      );
    }
    return _CineCircleButton(
      icon: Icons.download_rounded,
      diameter: diameter,
      tooltip: '下载到本地',
      onTap: () => showDownloadDialog(context, track),
    );
  }
}

class _CinePlayPauseButton extends StatelessWidget {
  final PlayerController player;
  final CoverPalette palette;
  final double diameter;
  const _CinePlayPauseButton({required this.player, required this.palette, required this.diameter});

  @override
  Widget build(BuildContext context) {
    final isPlaying = context.select<PlayerController, bool>((p) => p.isPlaying);
    final isLoading = context.select<PlayerController, bool>((p) => p.isLoading);
    return Tooltip(
      message: isPlaying ? '暂停' : '播放',
      child: ScaleTap(
        key: const ValueKey('immersive-play'),
        onTap: player.togglePlayPause,
        pressedScale: 0.92,
        child: Container(
          width: diameter,
          height: diameter,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: palette.accentGradient,
            boxShadow: [
              BoxShadow(
                color: palette.primary.withOpacity(0.48),
                blurRadius: diameter * 0.42,
                spreadRadius: -2,
                offset: Offset(0, diameter * 0.12),
              ),
            ],
          ),
          child: isLoading
              ? SizedBox(
                  width: diameter * 0.36,
                  height: diameter * 0.36,
                  child: const CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white),
                )
              : Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: diameter * 0.54,
                ),
        ),
      ),
    );
  }
}
