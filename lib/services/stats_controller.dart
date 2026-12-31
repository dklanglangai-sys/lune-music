import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/track.dart';
import 'storage_service.dart';

enum StatsPeriod { day, month, year }

extension StatsPeriodX on StatsPeriod {
  String get label {
    switch (this) {
      case StatsPeriod.day:
        return '日';
      case StatsPeriod.month:
        return '月';
      case StatsPeriod.year:
        return '年';
    }
  }
}

class StatsBar {
  final String label;
  final int seconds;
  final bool highlight;
  const StatsBar(this.label, this.seconds, {this.highlight = false});
}

class StatsTrack {
  final String trackId;
  final String title;
  final String artist;
  final String album;
  final int seconds;
  final int plays;
  const StatsTrack({
    this.trackId = '',
    required this.title,
    required this.artist,
    this.album = '',
    required this.seconds,
    required this.plays,
  });
}

/// One row of the album leaderboard (aggregated from played tracks).
class StatsAlbum {
  final String name;
  final String artist;
  final int seconds;
  final int plays;
  const StatsAlbum({required this.name, this.artist = '', required this.seconds, required this.plays});
}

/// Full all-time leaderboard data used by the dedicated ranking page.
class LeaderboardData {
  final int totalPlays;
  final int totalSeconds;
  final List<StatsTrack> tracks;
  final List<StatsArtist> artists;
  final List<StatsAlbum> albums;
  const LeaderboardData({
    required this.totalPlays,
    required this.totalSeconds,
    required this.tracks,
    required this.artists,
    required this.albums,
  });
  bool get isEmpty => tracks.isEmpty && artists.isEmpty && albums.isEmpty;
}

/// One entry in the recently played list.
class RecentPlay {
  final Track track;
  final int playedAtMs;
  const RecentPlay({required this.track, required this.playedAtMs});
  DateTime get playedAt => DateTime.fromMillisecondsSinceEpoch(playedAtMs);
}

class StatsArtist {
  final String name;
  final int seconds;
  final int plays;
  const StatsArtist({required this.name, required this.seconds, required this.plays});
}

class StatsSummary {
  final StatsPeriod period;
  final int totalSeconds;
  final int plays;
  final int activeDays;
  final String rangeLabel;
  final List<StatsBar> chart;
  final List<StatsTrack> topTracks;
  final List<StatsArtist> topArtists;
  final List<StatsAlbum> topAlbums;

  const StatsSummary({
    required this.period,
    required this.totalSeconds,
    required this.plays,
    required this.activeDays,
    required this.rangeLabel,
    required this.chart,
    required this.topTracks,
    required this.topArtists,
    this.topAlbums = const [],
  });

  bool get hasData => totalSeconds > 0 || plays > 0;
}

class _TrackStat {
  String id;
  String title;
  String artist;
  String album;
  int seconds;
  int plays;
  _TrackStat({this.id = '', required this.title, required this.artist, this.album = '', this.seconds = 0, this.plays = 0});

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'artist': artist, 'album': album, 'seconds': seconds, 'plays': plays};
  factory _TrackStat.fromJson(Map<String, dynamic> json) => _TrackStat(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '未知歌曲',
        artist: json['artist']?.toString() ?? '未知歌手',
        album: json['album']?.toString() ?? '',
        seconds: (json['seconds'] as num?)?.toInt() ?? 0,
        plays: (json['plays'] as num?)?.toInt() ?? 0,
      );
}

class _DayStat {
  int seconds;
  int plays;
  final Map<String, _TrackStat> tracks;
  _DayStat({this.seconds = 0, this.plays = 0, Map<String, _TrackStat>? tracks}) : tracks = tracks ?? {};

  Map<String, dynamic> toJson() => {
        'seconds': seconds,
        'plays': plays,
        'tracks': tracks.map((k, v) => MapEntry(k, v.toJson())),
      };

  factory _DayStat.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'];
    final map = <String, _TrackStat>{};
    if (rawTracks is Map) {
      rawTracks.forEach((k, v) {
        if (v is Map) map[k.toString()] = _TrackStat.fromJson(Map<String, dynamic>.from(v));
      });
    }
    return _DayStat(
      seconds: (json['seconds'] as num?)?.toInt() ?? 0,
      plays: (json['plays'] as num?)?.toInt() ?? 0,
      tracks: map,
    );
  }
}

/// Day header label used when recent plays are grouped by day.
String recentDayLabel(DateTime when, DateTime now) {
  final day = DateTime(when.year, when.month, when.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  if (day.year != today.year) return '${day.year} 年 ${day.month} 月 ${day.day} 日';
  return '${day.month} 月 ${day.day} 日';
}

/// Tracks listening time and play counts locally, with day / month / year
/// summaries. Time is accumulated by a 1-second tick while audio is playing.
class ListeningStatsController extends ChangeNotifier {
  ListeningStatsController(this.storage);
  final StorageService storage;

  final Map<String, _DayStat> _days = {};
  final List<RecentPlay> _recent = [];
  bool _loaded = false;
  Timer? _persistTimer;
  DateTime Function() clock = DateTime.now;
  int _recentRetentionDays = 1;

  static const int maxRecent = 100;

  /// Number of calendar days of recent-play history kept (default: today only).
  int get recentRetentionDays => _recentRetentionDays;

  /// Updates the retention window; older records are pruned immediately.
  void setRecentRetentionDays(int days) {
    final next = days.clamp(1, 30);
    if (_recentRetentionDays == next) return;
    _recentRetentionDays = next;
    final before = _recent.length;
    _pruneRecentByRetention();
    notifyListeners();
    if (_recent.length != before) _schedulePersist();
  }

  bool _withinRetention(DateTime playedAt, DateTime now, int days) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(playedAt.year, playedAt.month, playedAt.day);
    return today.difference(day).inDays < days;
  }

  void _pruneRecentByRetention() {
    final now = clock();
    _recent.removeWhere((e) => !_withinRetention(e.playedAt, now, _recentRetentionDays));
  }

  bool get isLoaded => _loaded;
  int get totalSecondsAll => _days.values.fold(0, (s, d) => s + d.seconds);

  /// Most recently played tracks within the retention window, newest first.
  List<RecentPlay> get recentPlays {
    final now = clock();
    return List.unmodifiable(_recent.where((e) => _withinRetention(e.playedAt, now, _recentRetentionDays)));
  }

  List<Track> get recentTracks => recentPlays.map((e) => e.track).toList();

  Future<void> init() async {
    final data = await storage.readMap('stats.json');
    _days.clear();
    _recent.clear();
    if (data != null && data['days'] is Map) {
      (data['days'] as Map).forEach((k, v) {
        if (v is Map) _days[k.toString()] = _DayStat.fromJson(Map<String, dynamic>.from(v));
      });
    }
    if (data != null && data['recent'] is List) {
      for (final raw in data['recent'] as List) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final trackMap = map['track'];
        if (trackMap is! Map) continue;
        try {
          final track = Track.fromJson(Map<String, dynamic>.from(trackMap));
          if (track.id.isEmpty) continue;
          _recent.add(RecentPlay(track: track, playedAtMs: (map['playedAtMs'] as num?)?.toInt() ?? 0));
        } catch (_) {}
      }
    }
    _pruneOldDays();
    _pruneRecentByRetention();
    _loaded = true;
    notifyListeners();
  }

  void _pruneOldDays() {
    final cutoff = clock().subtract(const Duration(days: 800));
    final cutoffKey = _key(cutoff);
    _days.removeWhere((k, _) => k.compareTo(cutoffKey) < 0);
  }

  String _key(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  _DayStat _today() {
    final k = _key(clock());
    return _days.putIfAbsent(k, () => _DayStat());
  }

  /// Called when a track actually starts playing.
  void recordPlay(Track track) {
    final day = _today();
    day.plays++;
    final ts = day.tracks.putIfAbsent(
      track.id,
      () => _TrackStat(id: track.id, title: track.title, artist: track.displayArtist, album: track.displayAlbum),
    );
    ts.title = track.title;
    ts.artist = track.displayArtist;
    ts.album = track.displayAlbum;
    ts.plays++;
    _rememberRecent(track);
    _schedulePersist();
    notifyListeners();
  }

  void _rememberRecent(Track track) {
    final now = clock();
    final dayKey = _key(now);
    // Recent plays are recorded per day: playing the same song again today only
    // refreshes its timestamp, while plays on earlier days stay as history.
    _recent.removeWhere((e) => e.track.id == track.id && _key(e.playedAt) == dayKey);
    _recent.insert(0, RecentPlay(track: _stripHeavy(track), playedAtMs: now.millisecondsSinceEpoch));
    _pruneRecentByRetention();
    if (_recent.length > maxRecent) _recent.removeRange(maxRecent, _recent.length);
  }

  Track _stripHeavy(Track track) {
    final json = Map<String, dynamic>.from(track.toJson());
    json.remove('lyric');
    json.remove('translation');
    return Track.fromJson(json);
  }

  /// Called once per second while audio is playing.
  void addListeningSecond(Track track) {
    final day = _today();
    day.seconds++;
    final ts = day.tracks.putIfAbsent(
      track.id,
      () => _TrackStat(id: track.id, title: track.title, artist: track.displayArtist, album: track.displayAlbum),
    );
    ts.title = track.title;
    ts.artist = track.displayArtist;
    if (ts.album.isEmpty) ts.album = track.displayAlbum;
    ts.seconds++;
    _schedulePersist();
    notifyListeners();
  }

  /// Clears the recently played list (used by the detail page's clear button).
  Future<void> clearRecent() async {
    if (_recent.isEmpty) return;
    _recent.clear();
    notifyListeners();
    await persist();
  }

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(seconds: 4), () => unawaited(persist()));
  }

  Future<void> persist() async {
    await storage.writeMap('stats.json', {
      'version': 2,
      'days': _days.map((k, v) => MapEntry(k, v.toJson())),
      'recent': _recent
          .map((e) => {
                'track': Map<String, dynamic>.from(e.track.toJson())..remove('lyric')..remove('translation'),
                'playedAtMs': e.playedAtMs,
              })
          .toList(),
    });
  }

  StatsSummary summary(StatsPeriod period) {
    final now = clock();
    switch (period) {
      case StatsPeriod.day:
        return _daySummary(now);
      case StatsPeriod.month:
        return _monthSummary(now);
      case StatsPeriod.year:
        return _yearSummary(now);
    }
  }

  StatsSummary _daySummary(DateTime now) {
    final todayKey = _key(now);
    final today = _days[todayKey];
    final bars = <StatsBar>[];
    final weekNames = ['一', '二', '三', '四', '五', '六', '日'];
    const total = 7;
    for (var i = total - 1; i >= 0; i--) {
      final d = now.subtract(Duration(days: i));
      final stat = _days[_key(d)];
      bars.add(StatsBar(i == 0 ? '今天' : '周${weekNames[d.weekday - 1]}', stat?.seconds ?? 0, highlight: i == 0));
    }
    final tracks = <_TrackStat>[];
    if (today != null) tracks.addAll(today.tracks.values);
    return StatsSummary(
      period: StatsPeriod.day,
      totalSeconds: today?.seconds ?? 0,
      plays: today?.plays ?? 0,
      activeDays: (today?.seconds ?? 0) > 0 ? 1 : 0,
      rangeLabel: '${now.month} 月 ${now.day} 日 · 今日',
      chart: bars,
      topTracks: _rankTracks(tracks),
      topArtists: _rankArtists(tracks).take(3).toList(),
      topAlbums: _rankAlbums(tracks),
    );
  }

  StatsSummary _monthSummary(DateTime now) {
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final bars = <StatsBar>[];
    final collected = <_TrackStat>[];
    var seconds = 0;
    var plays = 0;
    var activeDays = 0;
    for (var d = 1; d <= daysInMonth; d++) {
      final stat = _days[_key(DateTime(now.year, now.month, d))];
      final sec = stat?.seconds ?? 0;
      seconds += sec;
      plays += stat?.plays ?? 0;
      if (sec > 0) activeDays++;
      if (stat != null) collected.addAll(stat.tracks.values);
      bars.add(StatsBar('$d', sec, highlight: d == now.day));
    }
    return StatsSummary(
      period: StatsPeriod.month,
      totalSeconds: seconds,
      plays: plays,
      activeDays: activeDays,
      rangeLabel: '${now.year} 年 ${now.month} 月',
      chart: bars,
      topTracks: _rankTracks(collected),
      topArtists: _rankArtists(collected).take(3).toList(),
      topAlbums: _rankAlbums(collected),
    );
  }

  StatsSummary _yearSummary(DateTime now) {
    final bars = <StatsBar>[];
    final collected = <_TrackStat>[];
    var seconds = 0;
    var plays = 0;
    var activeDays = 0;
    for (var m = 1; m <= 12; m++) {
      var monthSec = 0;
      final daysInMonth = DateTime(now.year, m + 1, 0).day;
      for (var d = 1; d <= daysInMonth; d++) {
        final stat = _days[_key(DateTime(now.year, m, d))];
        if (stat == null) continue;
        monthSec += stat.seconds;
        plays += stat.plays;
        if (stat.seconds > 0) activeDays++;
        collected.addAll(stat.tracks.values);
      }
      seconds += monthSec;
      bars.add(StatsBar('$m月', monthSec, highlight: m == now.month));
    }
    return StatsSummary(
      period: StatsPeriod.year,
      totalSeconds: seconds,
      plays: plays,
      activeDays: activeDays,
      rangeLabel: '${now.year} 年',
      chart: bars,
      topTracks: _rankTracks(collected),
      topArtists: _rankArtists(collected).take(3).toList(),
      topAlbums: _rankAlbums(collected),
    );
  }

  List<StatsTrack> _rankTracks(Iterable<_TrackStat> stats) {
    final merged = <String, _TrackStat>{};
    for (final s in stats) {
      final key = '${s.title}|${s.artist}';
      final cur = merged.putIfAbsent(key, () => _TrackStat(id: s.id, title: s.title, artist: s.artist, album: s.album));
      if (cur.id.isEmpty && s.id.isNotEmpty) cur.id = s.id;
      if (cur.album.isEmpty && s.album.isNotEmpty) cur.album = s.album;
      cur.seconds += s.seconds;
      cur.plays += s.plays;
    }
    // Leaderboard is ranked by plays for the selected day / month / year.
    final list = merged.values.toList()..sort((a, b) {
        final c = b.plays.compareTo(a.plays);
        return c != 0 ? c : b.seconds.compareTo(a.seconds);
      });
    return list
        .map((e) => StatsTrack(trackId: e.id, title: e.title, artist: e.artist, album: e.album, seconds: e.seconds, plays: e.plays))
        .toList();
  }

  List<StatsArtist> _rankArtists(Iterable<_TrackStat> stats) {
    final merged = <String, StatsArtist>{};
    for (final s in stats) {
      final cur = merged[s.artist];
      merged[s.artist] = StatsArtist(name: s.artist, seconds: (cur?.seconds ?? 0) + s.seconds, plays: (cur?.plays ?? 0) + s.plays);
    }
    final list = merged.values.toList()..sort((a, b) => b.seconds.compareTo(a.seconds));
    return list;
  }

  List<StatsAlbum> _rankAlbums(Iterable<_TrackStat> stats) {
    final merged = <String, StatsAlbum>{};
    for (final s in stats) {
      final album = s.album.trim().isEmpty ? '未知专辑' : s.album.trim();
      final key = '$album|${s.artist}';
      final cur = merged[key];
      merged[key] = StatsAlbum(
        name: album,
        artist: s.artist,
        seconds: (cur?.seconds ?? 0) + s.seconds,
        plays: (cur?.plays ?? 0) + s.plays,
      );
    }
    final list = merged.values.toList()..sort((a, b) {
        final c = b.plays.compareTo(a.plays);
        return c != 0 ? c : b.seconds.compareTo(a.seconds);
      });
    return list;
  }

  /// All-time leaderboard (tracks / artists / albums) for the ranking page.
  LeaderboardData leaderboardAllTime() {
    final collected = <_TrackStat>[];
    var plays = 0;
    var seconds = 0;
    for (final day in _days.values) {
      plays += day.plays;
      seconds += day.seconds;
      collected.addAll(day.tracks.values);
    }
    final tracks = _rankTracks(collected);
    return LeaderboardData(
      totalPlays: plays,
      totalSeconds: seconds,
      tracks: tracks,
      artists: _rankArtists(collected),
      albums: _rankAlbums(collected),
    );
  }

  @override
  void dispose() {
    _persistTimer?.cancel();
    super.dispose();
  }
}
