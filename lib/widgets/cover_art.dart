import 'dart:io';

import 'package:flutter/material.dart';

import '../models/track.dart';
import '../utils/formatters.dart';

const List<List<Color>> _fallbackPalettes = [
  [Color(0xFFFF8A75), Color(0xFFB05CFF)],
  [Color(0xFF4FACFE), Color(0xFF00F2FE)],
  [Color(0xFF43E97B), Color(0xFF38A3A5)],
  [Color(0xFFFA709A), Color(0xFFFEC140)],
  [Color(0xFF667EEA), Color(0xFF764BA2)],
  [Color(0xFFFF9A8B), Color(0xFFFF6A88)],
  [Color(0xFF30CFD0), Color(0xFF330867)],
  [Color(0xFFFFB75E), Color(0xFFED8F03)],
];

/// Album artwork with graceful fallbacks: local cover file, network image,
/// or a deterministic gradient tile derived from the track metadata.
class CoverArt extends StatelessWidget {
  final Track? track;
  final String? coverPath;
  final String? artworkUrl;
  final String? title;
  final String? artist;
  final String? seed;
  final double size;
  final double radius;
  final bool shadow;
  final bool showTitle;

  const CoverArt({
    super.key,
    this.track,
    this.coverPath,
    this.artworkUrl,
    this.title,
    this.artist,
    this.seed,
    this.size = 52,
    this.radius = 12,
    this.shadow = false,
    this.showTitle = true,
  });

  String get _title => title ?? track?.title ?? 'Lune';
  String? get _path => coverPath ?? track?.coverPath;
  String? get _art => artworkUrl ?? track?.artworkUrl;
  String get _seed => seed ?? track?.paletteKey ?? _title;

  @override
  Widget build(BuildContext context) {
    Widget child;
    final path = _path;
    final art = _art;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      child = Image.file(
        File(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _fallback(),
      );
    } else if (art != null && (art.startsWith('http://') || art.startsWith('https://'))) {
      child = _SmartArtwork(
        url: art,
        size: size,
        fallbackBuilder: _fallback,
      );
    } else {
      child = _fallback();
    }

    final radiusValue = BorderRadius.circular(radius);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radiusValue,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: _dominantColor.withOpacity(0.28),
                  blurRadius: size * 0.22,
                  offset: Offset(0, size * 0.09),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radiusValue,
        child: SizedBox(width: size, height: size, child: child),
      ),
    );
  }

  Color get _dominantColor {
    final palette = _paletteFor(_seed);
    return palette.last;
  }

  List<Color> _paletteFor(String key) {
    final idx = int.tryParse(md5Hex(key).substring(0, 6), radix: 16) ?? 0;
    return _fallbackPalettes[idx % _fallbackPalettes.length];
  }

  Widget _fallback({Widget? child}) {
    final palette = _paletteFor(_seed);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette,
        ),
      ),
      child: child ??
          Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                right: -size * 0.18,
                top: -size * 0.18,
                child: Container(
                  width: size * 0.62,
                  height: size * 0.62,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.18),
                  ),
                ),
              ),
              Positioned(
                left: -size * 0.12,
                bottom: -size * 0.2,
                child: Container(
                  width: size * 0.58,
                  height: size * 0.58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withOpacity(0.10),
                  ),
                ),
              ),
              Center(
                child: Icon(
                  Icons.graphic_eq_rounded,
                  size: size * 0.4,
                  color: Colors.white.withOpacity(0.92),
                ),
              ),
            ],
          ),
    );
  }
}

/// Network artwork that upgrades legacy http URLs to https first and falls
/// back to the original URL (then a generated gradient tile) on failure.
class _SmartArtwork extends StatefulWidget {
  final String url;
  final double size;
  final Widget Function() fallbackBuilder;
  const _SmartArtwork({required this.url, required this.size, required this.fallbackBuilder});

  @override
  State<_SmartArtwork> createState() => _SmartArtworkState();
}

class _SmartArtworkState extends State<_SmartArtwork> {
  late List<String> _candidates;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _buildCandidates();
  }

  @override
  void didUpdateWidget(covariant _SmartArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _buildCandidates();
      _index = 0;
    }
  }

  void _buildCandidates() {
    final url = widget.url;
    if (url.startsWith('http://')) {
      _candidates = [url.replaceFirst('http://', 'https://'), url];
    } else {
      _candidates = [url];
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_index >= _candidates.length) return widget.fallbackBuilder();
    final current = _candidates[_index];
    return Image.network(
      current,
      key: ValueKey(current),
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _index < _candidates.length) setState(() => _index++);
        });
        return widget.fallbackBuilder();
      },
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return widget.fallbackBuilder();
      },
    );
  }
}
