/// A parsed lyric line with optional translated text.
class LyricLine {
  final Duration time;
  final String text;
  final String translation;

  const LyricLine({required this.time, required this.text, this.translation = ''});
}

final RegExp _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final RegExp _wordTag = RegExp(r'<\d+,\d+>');
final RegExp _lxWordTag = RegExp(r'<\d+:\d+(?:\.\d+)?>');

/// Parses standard LRC, LXMUSIC word-by-word lyrics and plain text into a
/// time-sorted list. Pure text lines are returned with zero timestamps.
List<LyricLine> parseLyric(String? raw, {String? translation}) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return const [];
  final transMap = _parseTranslationMap(translation ?? '');
  final result = <LyricLine>[];
  final lines = text.split(RegExp(r'\r?\n'));
  var hasTimestamps = false;

  for (final rawLine in lines) {
    final line = rawLine.trimRight();
    if (line.trim().isEmpty) continue;
    final matches = _timeTag.allMatches(line).toList();
    if (matches.isEmpty) {
      result.add(LyricLine(time: Duration.zero, text: _clean(line)));
      continue;
    }
    hasTimestamps = true;
    var content = line.replaceAll(_timeTag, '').trim();
    content = _clean(content);
    if (content.isEmpty) continue;
    for (final m in matches) {
      final min = int.tryParse(m.group(1) ?? '0') ?? 0;
      final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
      final fracRaw = m.group(3) ?? '';
      var ms = 0;
      if (fracRaw.length == 1) {
        ms = (int.tryParse(fracRaw) ?? 0) * 100;
      } else if (fracRaw.length == 2) {
        ms = (int.tryParse(fracRaw) ?? 0) * 10;
      } else if (fracRaw.length >= 3) {
        ms = int.tryParse(fracRaw.substring(0, 3)) ?? 0;
      }
      final time = Duration(minutes: min, seconds: sec, milliseconds: ms);
      result.add(LyricLine(
        time: time,
        text: content,
        translation: _lookupTranslation(transMap, time),
      ));
    }
  }

  if (!hasTimestamps) {
    // Plain text: distribute evenly so the viewer can still follow along.
    return result;
  }
  result.sort((a, b) => a.time.compareTo(b.time));
  return result;
}

String _clean(String s) {
  return s
      .replaceAll(_wordTag, '')
      .replaceAll(_lxWordTag, '')
      .replaceAll(RegExp(r'\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]'), '')
      .trim();
}

Map<int, String> _parseTranslationMap(String raw) {
  final map = <int, String>{};
  if (raw.trim().isEmpty) return map;
  for (final line in raw.split(RegExp(r'\r?\n'))) {
    final matches = _timeTag.allMatches(line).toList();
    if (matches.isEmpty) continue;
    final content = _clean(line.replaceAll(_timeTag, ''));
    if (content.isEmpty) continue;
    for (final m in matches) {
      final min = int.tryParse(m.group(1) ?? '0') ?? 0;
      final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
      final fracRaw = m.group(3) ?? '';
      var ms = 0;
      if (fracRaw.length == 1) {
        ms = (int.tryParse(fracRaw) ?? 0) * 100;
      } else if (fracRaw.length == 2) {
        ms = (int.tryParse(fracRaw) ?? 0) * 10;
      } else if (fracRaw.length >= 3) {
        ms = int.tryParse(fracRaw.substring(0, 3)) ?? 0;
      }
      map[Duration(minutes: min, seconds: sec, milliseconds: ms).inMilliseconds] = content;
    }
  }
  return map;
}

String _lookupTranslation(Map<int, String> map, Duration time) {
  if (map.isEmpty) return '';
  final exact = map[time.inMilliseconds];
  if (exact != null) return exact;
  int? bestKey;
  var bestDiff = 1 << 30;
  for (final key in map.keys) {
    final diff = (key - time.inMilliseconds).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      bestKey = key;
    }
  }
  if (bestKey != null && bestDiff <= 300) return map[bestKey] ?? '';
  return '';
}

int activeLyricIndex(List<LyricLine> lines, Duration position) {
  if (lines.isEmpty) return -1;
  var lo = 0;
  var hi = lines.length - 1;
  var ans = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (lines[mid].time <= position) {
      ans = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return ans;
}
