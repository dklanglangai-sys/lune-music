import 'package:flutter/material.dart';

import '../models/source.dart';
import '../utils/formatters.dart';

/// Curated gradient sets for imported sources. Each source keeps a stable
/// palette (stored in [SourceEntry.accentIndex]) so its logo stays recognisable
/// across lists and the detail page.
const List<List<Color>> kSourceLogoPalettes = [
  [Color(0xFF6C5CE7), Color(0xFFA78BFA)],
  [Color(0xFF0FA3A3), Color(0xFF4CE0C8)],
  [Color(0xFFE0577A), Color(0xFFFF9A8B)],
  [Color(0xFF3B82F6), Color(0xFF60C8FF)],
  [Color(0xFFF08A3C), Color(0xFFFFC46B)],
  [Color(0xFF2FA36B), Color(0xFF7BE0A4)],
  [Color(0xFF8B5CF6), Color(0xFFF0A6FF)],
  [Color(0xFF3F5BD8), Color(0xFF8FA8FF)],
];

/// Squircle logo for an imported data source: a rich gradient tile with a
/// monogram, soft highlight ring and a small protocol badge. This replaces
/// the bare format icon so every imported source has a distinct identity.
class SourceLogo extends StatelessWidget {
  final SourceEntry entry;
  final double size;
  final bool showBadge;

  const SourceLogo({super.key, required this.entry, this.size = 48, this.showBadge = true});

  int get _paletteIndex {
    final hash = md5Hex('${entry.format.name}:${entry.name}:${entry.id}');
    final fromHash = int.tryParse(hash.substring(0, 4), radix: 16) ?? 0;
    return (entry.accentIndex + fromHash) % kSourceLogoPalettes.length;
  }

  String get _monogram {
    final name = entry.name.trim();
    if (name.isEmpty) return entry.format.shortLabel;
    final first = String.fromCharCode(name.runes.first);
    // Latin names read best with two initials (e.g. "LX"), Chinese names with
    // the leading character.
    if (RegExp(r'[A-Za-z0-9]').hasMatch(first)) {
      final parts = name.split(RegExp(r'[\s·\-_]+')).where((p) => p.isNotEmpty).toList();
      if (parts.length > 1) {
        return (String.fromCharCode(parts[0].runes.first) + String.fromCharCode(parts[1].runes.first)).toUpperCase();
      }
      return name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
    }
    return first;
  }

  @override
  Widget build(BuildContext context) {
    final palette = kSourceLogoPalettes[_paletteIndex];
    final radius = size * 0.30;
    final isMf = entry.format == SourceFormat.musicfree;
    final glyph = Icon(
      isMf ? Icons.extension_rounded : Icons.bolt_rounded,
      size: size * 0.30,
      color: Colors.white,
    );
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: palette,
              ),
              boxShadow: [
                BoxShadow(
                  color: palette.first.withOpacity(0.34),
                  blurRadius: size * 0.32,
                  offset: Offset(0, size * 0.13),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Soft light blooms for a glossy, dimensional feel.
                Positioned(
                  right: -size * 0.26,
                  top: -size * 0.30,
                  child: Container(
                    width: size * 0.86,
                    height: size * 0.86,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withOpacity(0.20),
                    ),
                  ),
                ),
                Positioned(
                  left: -size * 0.20,
                  bottom: -size * 0.30,
                  child: Container(
                    width: size * 0.72,
                    height: size * 0.72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withOpacity(0.12),
                    ),
                  ),
                ),
                // Inner rim highlight.
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(color: Colors.white.withOpacity(0.26), width: size * 0.02),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: showBadge ? size * 0.08 : 0),
                    child: Text(
                      _monogram,
                      maxLines: 1,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: size * (showBadge ? 0.36 : 0.40),
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                        letterSpacing: -0.4,
                        shadows: [
                          Shadow(color: Colors.black.withOpacity(0.22), blurRadius: size * 0.08, offset: Offset(0, size * 0.03)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (showBadge)
            Positioned(
              right: -size * 0.06,
              bottom: -size * 0.06,
              child: Container(
                width: size * 0.42,
                height: size * 0.42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(colors: [Color(0xFF262338), Color(0xFF15131F)]),
                  border: Border.all(color: Colors.white.withOpacity(0.85), width: size * 0.03),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.22), blurRadius: size * 0.10, offset: Offset(0, size * 0.03)),
                  ],
                ),
                child: Center(child: glyph),
              ),
            ),
        ],
      ),
    );
  }
}
