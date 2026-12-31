import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'artwork_loader.dart';

/// Deep blue / purple / black cinematic palette derived from the current
/// album cover. Used by the immersive player backdrop, glow and accents.
@immutable
class CoverPalette {
  /// Vivid tone pulled from the cover (primary accent).
  final Color primary;

  /// Secondary tone for the gradient / progress bar.
  final Color secondary;

  /// Dark tinted base (mid background).
  final Color deep;

  /// Near-black cinematic base.
  final Color night;

  const CoverPalette({
    required this.primary,
    required this.secondary,
    required this.deep,
    required this.night,
  });

  /// Cinematic blue-purple fallback used for monochrome covers or while the
  /// cover is still loading.
  static const CoverPalette fallback = CoverPalette(
    primary: Color(0xFF9282FF),
    secondary: Color(0xFF5B7BFF),
    deep: Color(0xFF20265F),
    night: Color(0xFF050716),
  );

  /// Brighter version of [primary] for text / progress highlights.
  Color get highlight => Color.lerp(primary, const Color(0xFFFFFFFF), 0.36)!;

  LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [highlight, primary, secondary],
      );
}

/// Extracts a cinematic [CoverPalette] from album artwork bytes.
///
/// The extraction is cheap (the cover is decoded into a tiny 48×48 bitmap),
/// cached in memory per track, and always falls back to
/// [CoverPalette.fallback] so the immersive player never depends on a
/// successful image download.
class CoverPaletteExtractor {
  CoverPaletteExtractor._();

  static final Map<String, CoverPalette> _cache = {};
  static final Map<String, Future<CoverPalette>> _pending = {};

  static const int _maxCache = 64;

  /// Synchronous cache lookup so reopened players paint the right palette on
  /// the very first frame.
  static CoverPalette? cached(String key) => _cache[key];

  /// Raw artwork bytes for the blurred backdrop: local file first, then the
  /// shared [ArtworkLoader] (which already handles HTTP 403 hosts, caching and
  /// background pausing). Returns null when no artwork is available.
  static Future<Uint8List?> bytesFor({String? path, String? url}) async {
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) return bytes;
        }
      } catch (_) {}
    }
    if (url != null && url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
        try {
          return await ArtworkLoader.instance.load(url);
        } catch (_) {}
      }
    }
    return null;
  }

  /// Resolves the palette for a track, reusing [bytes] when the caller already
  /// has them.
  static Future<CoverPalette> paletteFor({
    String? path,
    String? url,
    required String cacheKey,
    Uint8List? bytes,
  }) {
    final hit = _cache[cacheKey];
    if (hit != null) return SynchronousFuture<CoverPalette>(hit);
    final inflight = _pending[cacheKey];
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final data = bytes ?? await bytesFor(path: path, url: url);
        if (data == null) return CoverPalette.fallback;
        final palette = await extractFromBytes(data);
        _remember(cacheKey, palette);
        return palette;
      } catch (_) {
        return CoverPalette.fallback;
      } finally {
        _pending.remove(cacheKey);
      }
    }();
    _pending[cacheKey] = future;
    return future;
  }

  static void _remember(String key, CoverPalette palette) {
    if (_cache.length >= _maxCache && !_cache.containsKey(key)) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = palette;
  }

  /// Decodes [bytes] at a tiny size and builds the palette from its pixels.
  static Future<CoverPalette> extractFromBytes(Uint8List bytes) async {
    ui.Image? image;
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 48, targetHeight: 48);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return CoverPalette.fallback;
      return paletteFromPixels(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (_) {
      return CoverPalette.fallback;
    } finally {
      image?.dispose();
    }
  }

  /// Pure pixel → palette logic (exposed for tests).
  ///
  /// Pixels are grouped into hue buckets weighted by saturation so a vivid
  /// accent in the artwork wins over large flat/neutral areas, while grey or
  /// monochrome covers fall back to the cinematic blue-purple palette.
  static CoverPalette paletteFromPixels(Uint8List rgba) {
    const bins = 24;
    final weight = List<double>.filled(bins, 0);
    final sumR = List<double>.filled(bins, 0);
    final sumG = List<double>.filled(bins, 0);
    final sumB = List<double>.filled(bins, 0);
    var totalWeight = 0.0;

    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final a = rgba[i + 3];
      if (a < 128) continue;
      final r = rgba[i] / 255.0;
      final g = rgba[i + 1] / 255.0;
      final b = rgba[i + 2] / 255.0;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final delta = maxC - minC;
      if (delta < 0.06) continue; // near-grey
      if (maxC < 0.12 || maxC > 0.97) continue; // nearly black / blown out
      final sat = delta / maxC;
      if (sat < 0.14) continue;

      double hue;
      if (maxC == r) {
        hue = 60 * (((g - b) / delta) % 6);
      } else if (maxC == g) {
        hue = 60 * (((b - r) / delta) + 2);
      } else {
        hue = 60 * (((r - g) / delta) + 4);
      }
      if (hue < 0) hue += 360;
      final bin = ((hue / 360.0) * bins).floor().clamp(0, bins - 1);
      // Mid-bright, saturated pixels carry the most visual identity.
      final brightnessBias = (1.0 - ((maxC - 0.58).abs() * 1.5)).clamp(0.15, 1.0);
      final w = sat * brightnessBias;
      weight[bin] += w;
      sumR[bin] += r * w;
      sumG[bin] += g * w;
      sumB[bin] += b * w;
      totalWeight += w;
    }

    if (totalWeight < 1.5) return CoverPalette.fallback;

    var best = 0;
    for (var i = 1; i < bins; i++) {
      if (weight[i] > weight[best]) best = i;
    }
    var second = -1;
    for (var i = 0; i < bins; i++) {
      if (i == best) continue;
      // Require a clearly different hue (skip neighbouring bins).
      final dist = (i - best).abs();
      final wrap = math.min(dist, bins - dist);
      if (wrap < 2) continue;
      if (second < 0 || weight[i] > weight[second]) second = i;
    }

    final p1 = _tuned(sumR[best] / weight[best], sumG[best] / weight[best], sumB[best] / weight[best],
        satMin: 0.48, satMax: 0.86, lightMin: 0.60, lightMax: 0.70, hueShift: 0.0);
    final Color p2;
    if (second >= 0 && weight[second] > totalWeight * 0.12) {
      p2 = _tuned(sumR[second] / weight[second], sumG[second] / weight[second], sumB[second] / weight[second],
          satMin: 0.45, satMax: 0.82, lightMin: 0.40, lightMax: 0.54, hueShift: 0.0);
    } else {
      // Single-hue cover: rotate slightly toward blue-violet for a richer
      // cinematic gradient.
      p2 = _tuned(sumR[best] / weight[best], sumG[best] / weight[best], sumB[best] / weight[best],
          satMin: 0.45, satMax: 0.82, lightMin: 0.42, lightMax: 0.54, hueShift: 0.075);
    }

    final deepBase = HSLColor.fromColor(p1).withSaturation(0.52).withLightness(0.20).toColor();
    final deep = Color.lerp(const Color(0xFF0B1030), deepBase, 0.58)!;
    final night = Color.lerp(const Color(0xFF04060F), deep, 0.42)!;
    return CoverPalette(primary: p1, secondary: p2, deep: deep, night: night);
  }

  static Color _tuned(
    double r,
    double g,
    double b, {
    required double satMin,
    required double satMax,
    required double lightMin,
    required double lightMax,
    required double hueShift,
  }) {
    final hsl = HSLColor.fromColor(Color.fromRGBO((r * 255).round(), (g * 255).round(), (b * 255).round(), 1));
    return hsl
        .withHue((hsl.hue + hueShift * 360) % 360)
        .withSaturation(hsl.saturation.clamp(satMin, satMax).toDouble())
        .withLightness(hsl.lightness.clamp(lightMin, lightMax).toDouble())
        .toColor();
  }

  @visibleForTesting
  static void resetForTest() {
    _cache.clear();
    _pending.clear();
  }
}
