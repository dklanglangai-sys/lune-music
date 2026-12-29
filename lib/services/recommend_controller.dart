import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/recommend.dart';
import 'source_controller.dart';

/// Aggregates recommendation data (hot playlists, charts, tags) from every
/// enabled MusicFree source and keeps it fresh when sources change.
class RecommendController extends ChangeNotifier {
  RecommendController(this._sources) {
    _signature = _sig();
    _sources.addListener(_onSourcesChanged);
  }

  final SourceController _sources;
  Timer? _debounce;
  String _signature = '';

  List<RecommendPlaylist> _playlists = const [];
  List<RecommendTopGroup> _topGroups = const [];
  List<RecommendTagGroup> _tagGroups = const [];
  List<RecommendError> _errors = const [];
  bool _loading = false;
  bool _loaded = false;
  bool _stale = true;
  DateTime? _updatedAt;

  List<RecommendPlaylist> get playlists => _playlists;
  List<RecommendTopGroup> get topGroups => _topGroups;
  List<RecommendTagGroup> get tagGroups => _tagGroups;
  List<RecommendError> get errors => _errors;
  bool get isLoading => _loading;
  bool get isLoaded => _loaded;
  bool get isStale => _stale;
  DateTime? get updatedAt => _updatedAt;
  int get totalItems => _playlists.length + _topGroups.fold<int>(0, (s, g) => s + g.items.length);

  bool get hasRecommendSources => _sources.sources.any((s) =>
      s.enabled &&
      s.format.name == 'musicfree' &&
      (s.methods.contains('getTopLists') ||
          s.methods.contains('getRecommendPlaylistTags') ||
          s.methods.contains('getRecommendSheetTags') ||
          s.methods.contains('getRecommendPlaylistsByTag') ||
          s.methods.contains('getRecommendSheetsByTag')));

  String _sig() {
    final parts = _sources.sources
        .where((s) => s.format.name == 'musicfree')
        .map((s) => '${s.id}:${s.enabled}:${s.version}:${s.methods.join(',')}')
        .toList()
      ..sort();
    return parts.join('|');
  }

  void _onSourcesChanged() {
    final sig = _sig();
    if (sig == _signature) return;
    _signature = sig;
    _stale = true;
    notifyListeners();
    if (_loaded) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 900), () {
        if (!_loading) unawaited(refresh());
      });
    }
  }

  /// Loads recommendations once; call again with [force] to refresh.
  void ensureLoaded({bool force = false}) {
    if (_loading) return;
    if (_loaded && !_stale && !force) return;
    unawaited(refresh());
  }

  Future<void> refresh() async {
    if (_loading) return;
    if (!hasRecommendSources) {
      _playlists = const [];
      _topGroups = const [];
      _tagGroups = const [];
      _errors = const [];
      _loaded = true;
      _stale = false;
      _updatedAt = DateTime.now();
      notifyListeners();
      return;
    }
    _loading = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        _sources.fetchDefaultRecommendPlaylists(),
        _sources.fetchTopLists(),
        _sources.fetchRecommendTags(),
      ]);
      final rec = results[0] as ({List<RecommendPlaylist> items, List<RecommendError> errors});
      final tops = results[1] as ({List<RecommendTopGroup> groups, List<RecommendError> errors});
      final tags = results[2] as ({List<RecommendTagGroup> groups, List<RecommendError> errors});
      _playlists = rec.items;
      _topGroups = tops.groups;
      _tagGroups = tags.groups;
      final allErrors = <RecommendError>[...rec.errors, ...tops.errors, ...tags.errors];
      final seen = <String>{};
      _errors = allErrors.where((e) => seen.add('${e.scope}|${e.message}')).toList();
      _loaded = true;
      _stale = false;
      _updatedAt = DateTime.now();
    } catch (e) {
      _errors = [RecommendError('推荐', e.toString())];
      _loaded = true;
      _stale = false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _sources.removeListener(_onSourcesChanged);
    super.dispose();
  }
}
