import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/source.dart';
import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/listen_together_controller.dart';
import '../services/player_controller.dart';
import '../services/source_controller.dart';
import '../services/stats_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/share_codec.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/share_actions.dart';
import '../widgets/source_logo.dart';
import '../widgets/track_actions.dart';
import '../widgets/track_row.dart';

/// Number of results shown per group in the aggregated search page.
const int kSearchGroupPreviewCount = 3;

class SearchScreen extends StatefulWidget {
  final VoidCallback onOpenSources;
  final VoidCallback? onOpenDiscover;
  const SearchScreen({super.key, required this.onOpenSources, this.onOpenDiscover});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _debounce;
  String _query = '';
  String _activeQuery = '';
  int _token = 0;
  List<Track> _localResults = const [];
  final Map<String, SourceSearchResponse> _online = {};
  final Map<String, int> _pages = {};
  final Set<String> _loading = {};
  final Set<String> _loadingMore = {};
  bool _focused = false;
  /// Result filter: 'local', a source id, or 'all' (null = smart default).
  String? _filter;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (_focused != _focus.hasFocus) {
      setState(() => _focused = _focus.hasFocus);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_onFocusChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() => _query = value);
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      _token++;
      setState(() {
        _activeQuery = '';
        _localResults = const [];
        _online.clear();
        _pages.clear();
        _loading.clear();
        _loadingMore.clear();
        _filter = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 380), () {
      final q = value.trim();
      if (q.isNotEmpty) _runSearch(q);
    });
  }

  /// Tap on a suggestion chip: fill the field and search immediately without
  /// scheduling the debounce a second time.
  void _applyQuery(String q) {
    _debounce?.cancel();
    _controller.text = q;
    _controller.selection = TextSelection.collapsed(offset: q.length);
    setState(() => _query = q);
    _runSearch(q.trim());
  }

  /// Opens the paste-import sheet for shared single songs / playlists. Called
  /// from the small entry button beside the search field, or automatically
  /// when a share link is pasted straight into the search box.
  Future<void> _importShare({String? initialText}) async {
    final result = await showImportShareSheet(context, initialText: initialText);
    if (result == null || !mounted) return;
    if (result.playedTrackTitle != null) {
      showLuneSnack(context, '已定位并开始播放：${result.playedTrackTitle}', success: true, icon: Icons.play_circle_rounded);
    } else if (result.playlistName != null) {
      showLuneSnack(context, '已解析并保存为歌单「${result.playlistName}」，可在歌单页查看', success: true, icon: Icons.playlist_add_check_rounded);
    }
  }

  Future<void> _runSearch(String q) async {
    if (q.isEmpty) return;
    if (looksLikeShareLink(q)) {
      _debounce?.cancel();
      if (_controller.text.trim() == q) _controller.clear();
      setState(() {
        _query = '';
        _activeQuery = '';
        _localResults = const [];
        _online.clear();
        _pages.clear();
        _loading.clear();
        _loadingMore.clear();
        _filter = null;
      });
      await _importShare(initialText: q);
      return;
    }
    final token = ++_token;
    final library = context.read<LibraryController>();
    final sources = context.read<SourceController>();
    unawaited(library.addSearchHistory(q));
    final local = library.searchLocal(q);
    final targets = sources.sources.where((s) => s.enabled && s.canSearch).toList();
    if (!mounted) return;
    setState(() {
      _activeQuery = q;
      _filter = null;
      _localResults = local;
      _online.clear();
      _pages.clear();
      _loading
        ..clear()
        ..addAll(targets.map((e) => e.id));
      _loadingMore.clear();
    });
    for (final entry in targets) {
      unawaited(_searchEntry(entry, q, 1, token));
    }
  }

  Future<void> _searchEntry(SourceEntry entry, String q, int page, int token) async {
    final controller = context.read<SourceController>();
    try {
      final res = await controller.searchSource(entry, q, page: page);
      if (!mounted || token != _token) return;
      setState(() {
        if (page == 1) {
          _online[entry.id] = res;
        } else {
          final old = _online[entry.id];
          _online[entry.id] = SourceSearchResponse(
            tracks: [...?old?.tracks, ...res.tracks],
            isEnd: res.isEnd,
            error: res.error,
          );
        }
        _pages[entry.id] = page;
        _loading.remove(entry.id);
        _loadingMore.remove(entry.id);
      });
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _online[entry.id] = SourceSearchResponse(tracks: _online[entry.id]?.tracks ?? const [], isEnd: true, error: e.toString());
        _loading.remove(entry.id);
        _loadingMore.remove(entry.id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sources = context.watch<SourceController>();
    final library = context.watch<LibraryController>();
    final padding = pagePadding(context);
    final searchable = sources.sources.where((s) => s.enabled && s.canSearch).toList();
    final hasQuery = _query.trim().isNotEmpty;

    return SingleChildScrollView(
      padding: padding,
      child: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '搜索',
              style: AppText.h1.copyWith(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5),
            ),
            const SizedBox(height: 4),
            Text('发现更多好音乐', style: AppText.bodyMuted.copyWith(fontSize: 13)),
            const SizedBox(height: 16),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              height: 54,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(27),
                border: Border.all(
                  color: (_focused || hasQuery) ? AppColors.accent.withOpacity(0.55) : AppColors.line.withOpacity(0.6),
                  width: (_focused || hasQuery) ? 1.4 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.accent.withOpacity(_focused ? 0.16 : 0.05),
                    blurRadius: 20,
                    spreadRadius: -4,
                    offset: const Offset(0, 7),
                  ),
                  const BoxShadow(color: Color(0x0D171923), blurRadius: 8, offset: Offset(0, 2)),
                ],
              ),
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                onChanged: _onChanged,
                onSubmitted: (v) {
                  _debounce?.cancel();
                  final q = v.trim();
                  if (q.isNotEmpty) _runSearch(q);
                },
                textInputAction: TextInputAction.search,
                style: AppText.body.copyWith(fontSize: 15.5, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  hintText: '搜索歌曲、歌手或专辑',
                  hintStyle: AppText.bodyMuted.copyWith(color: AppColors.faint, fontSize: 15),
                  prefixIcon: Padding(
                    padding: const EdgeInsets.only(left: 14, right: 8),
                    child: Icon(Icons.search_rounded, size: 22, color: AppColors.sub),
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  suffixIcon: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _debounce?.cancel();
                        if (_controller.text.isEmpty) {
                          _focus.unfocus();
                          return;
                        }
                        _controller.clear();
                        _onChanged('');
                        _focus.unfocus();
                      },
                      child: Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.fillStrong.withOpacity(0.8),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.close_rounded, size: 14, color: AppColors.sub),
                      ),
                    ),
                  ),
                  suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (!hasQuery)
              _buildExplore(context, searchable, library, sources)
            else
              _buildResults(context, searchable),
          ],
        ),
      ),
    );
  }

  /// Action pill shown on search result rows only while a listen-together room
  /// is active: adds the song to the shared room queue.
  Widget? _togetherAction(BuildContext context, Track track, ListenTogetherController together) {
    if (!together.isActive || together.closed) return null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _addToTogether(context, track),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.accentSoft,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.accent.withOpacity(0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.group_add_rounded, size: 13, color: AppColors.accentDeep),
            const SizedBox(width: 3),
            Text('一起听', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
          ],
        ),
      ),
    );
  }

  Future<void> _addToTogether(BuildContext context, Track track) async {
    final together = context.read<ListenTogetherController>();
    final ok = await together.addTrackToQueue(track);
    if (!mounted) return;
    showLuneSnack(
      context,
      ok ? '已把「${track.title}」加入一起听队列' : (together.error ?? '加入一起听队列失败'),
      success: ok,
      error: !ok,
    );
  }

  Widget _buildExplore(BuildContext context, List<SourceEntry> searchable, LibraryController library, SourceController sources) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (library.searchHistory.isNotEmpty) ...[
          Row(
            children: [
              Icon(Icons.access_time_rounded, size: 17, color: AppColors.sub),
              const SizedBox(width: 6),
              Text('搜索历史', style: AppText.body.copyWith(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink)),
              const Spacer(),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  await library.clearSearchHistory();
                  if (context.mounted) showLuneSnack(context, '已清空搜索历史');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                  child: Text('清空', style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.sub, fontSize: 12.5)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: library.searchHistory
                .take(3)
                .map((q) => _HistoryChip(label: q, onTap: () => _applyQuery(q), onDelete: () => unawaited(library.removeSearchHistory(q))))
                .toList(),
          ),
          const SizedBox(height: 20),
        ],
        _HotSearchSection(library: library, onSearch: _applyQuery, onOpenDiscover: widget.onOpenDiscover),
        const SizedBox(height: 22),
        Row(
          children: [
            Icon(Icons.hub_rounded, size: 16, color: AppColors.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text('在线搜索音源', style: AppText.h2.copyWith(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpenSources,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('管理', style: AppText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.sub)),
                    Icon(Icons.chevron_right_rounded, size: 17, color: AppColors.sub),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (searchable.isEmpty)
          SoftCard(
            padding: const EdgeInsets.all(16),
            radius: 20,
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: AppColors.purpleSoft, borderRadius: BorderRadius.circular(13)),
                  child: Icon(Icons.extension_rounded, color: AppColors.purple, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('还没有可搜索的在线音源', style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5)),
                      const SizedBox(height: 2),
                      Text('导入 MusicFree 或 LXMUSIC 数据源后，即可搜索外部音乐。', style: AppText.caption.copyWith(height: 1.4)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SecondaryButton(label: '导入', icon: Icons.add_rounded, height: 34, onTap: widget.onOpenSources),
              ],
            ),
          )
        else
          Column(
            children: searchable.map((s) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    radius: 18,
                    onTap: () => _focus.requestFocus(),
                    child: Row(
                      children: [
                        SourceLogo(entry: s, size: 36),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5)),
                              const SizedBox(height: 1),
                              Text(
                                '${s.format.label} · v${s.version}${s.author.isNotEmpty ? ' · ${s.author}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.copyWith(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        if (s.hasError)
                          TagBadge(label: '上次异常', color: AppColors.amber)
                        else
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: AppColors.green, shape: BoxShape.circle),
                          ),
                      ],
                    ),
                  ),
                )).toList(),
          ),
        if (sources.lxCount > 0) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 15, color: Color(0xFF0E9F8A)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${sources.lxCount} 个 LXMUSIC 自定义源已就绪，与 MusicFree 并行参与取链、歌词与封面解析。',
                  style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildResults(BuildContext context, List<SourceEntry> searchable) {
    final together = context.watch<ListenTogetherController>();
    final anyLoading = _loading.isNotEmpty;
    final onlineEntries = searchable;
    final allOnlineEmpty = onlineEntries.every((e) => (_online[e.id]?.tracks.isEmpty ?? true) && !_loading.contains(e.id));
    final nothing = _localResults.isEmpty && allOnlineEmpty && !anyLoading && onlineEntries.isNotEmpty;
    final q = _activeQuery.isNotEmpty ? _activeQuery : _query.trim();
    final filter = _filter ?? (_localResults.isNotEmpty ? 'local' : 'all');
    final activeSource = filter == 'local' || filter == 'all' ? null : onlineEntries.where((e) => e.id == filter).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (together.isActive) ...[
          _TogetherSearchBanner(together: together),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Container(
              width: 3.5,
              height: 16,
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 8),
            Text('搜索结果', style: AppText.h2.copyWith(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                q,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(fontSize: 12, color: AppColors.sub),
              ),
            ),
            if (anyLoading)
              SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              _ResultFilterChip(
                label: '本地歌曲',
                selected: filter == 'local',
                onTap: () => setState(() => _filter = 'local'),
              ),
              for (final entry in onlineEntries) ...[
                const SizedBox(width: 8),
                _ResultFilterChip(
                  label: entry.name,
                  selected: filter == entry.id,
                  onTap: () => setState(() => _filter = entry.id),
                ),
              ],
              const SizedBox(width: 8),
              _ResultFilterChip(
                label: '全部',
                selected: filter == 'all',
                trailingArrow: true,
                onTap: () => setState(() => _filter = 'all'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (filter == 'local') ...[
          if (_localResults.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: EmptyState(
                compact: true,
                icon: Icons.search_off_rounded,
                title: '本地没有找到“$q”',
                message: '换个关键词，或者切换到在线音源看看。',
              ),
            )
          else
            ..._localRows(context, together, showAll: true),
        ] else if (activeSource != null) ...[
          _buildOnlineSection(context, activeSource, q, together, expanded: true),
        ] else ...[
          ..._localRows(context, together, showAll: false),
          ...onlineEntries.map((entry) => _buildOnlineSection(context, entry, q, together)),
          if (onlineEntries.isEmpty)
            SoftCard(
              padding: const EdgeInsets.all(16),
              radius: 20,
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, color: AppColors.sub),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '当前只搜索了本地曲库。启用或导入在线音源后，会自动同时搜索外部音乐。',
                      style: AppText.caption.copyWith(height: 1.45),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SecondaryButton(label: '导入', icon: Icons.add_rounded, height: 34, onTap: widget.onOpenSources),
                ],
              ),
            ),
          if (nothing)
            Padding(
              padding: const EdgeInsets.only(top: 22),
              child: EmptyState(
                compact: true,
                icon: Icons.search_off_rounded,
                title: '没有找到“$q”',
                message: '检查一下拼写，或者启用更多数据源再试试。',
              ),
            ),
          if (anyLoading && _localResults.isEmpty && onlineEntries.every((e) => _online[e.id] == null))
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Center(
                child: Column(
                  children: [
                    SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.accent)),
                    const SizedBox(height: 10),
                    Text('正在搜索在线音源…', style: AppText.bodyMuted),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  List<Widget> _localRows(BuildContext context, ListenTogetherController together, {required bool showAll}) {
    if (_localResults.isEmpty) return const [];
    final tracks = showAll ? _localResults : _localResults.take(5).toList();
    final q = _activeQuery.isNotEmpty ? _activeQuery : _query.trim();
    return [
      for (var i = 0; i < tracks.length; i++)
        _SearchTrackTile(
          track: tracks[i],
          badge: i == 0 ? '本地可播放' : null,
          trailing: _togetherAction(context, tracks[i], together),
          onTap: () => context.read<PlayerController>().playTrackKeepQueue(tracks[i]),
          onMore: () => showTrackActions(context, tracks[i]),
        ),
      if (!showAll && _localResults.length > tracks.length)
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Center(
            child: SecondaryButton(
              label: '查看全部 ${_localResults.length} 首本地歌曲',
              icon: Icons.expand_more_rounded,
              height: 36,
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => SearchResultListPage(title: '本地音乐 · “$q”', initialTracks: _localResults, query: q),
              )),
            ),
          ),
        ),
      if (showAll) const SizedBox(height: 10),
    ];
  }

  Widget _buildOnlineSection(BuildContext context, SourceEntry entry, String q, ListenTogetherController together, {bool expanded = false}) {
    final res = _online[entry.id];
    final loading = _loading.contains(entry.id);
    final isMf = entry.format == SourceFormat.musicfree;
    final color = isMf ? AppColors.purple : const Color(0xFF0E9F8A);
    final tracks = res?.tracks ?? const <Track>[];
    final preview = expanded ? tracks : tracks.take(kSearchGroupPreviewCount).toList();
    final hasMore = tracks.length > preview.length || (res != null && !res.isEnd);

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SourceLogo(entry: entry, size: 28),
              const SizedBox(width: 9),
              Expanded(
                child: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.h3.copyWith(fontSize: 16)),
              ),
              const SizedBox(width: 8),
              TagBadge(label: entry.format.label, color: color),
              if (tracks.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  tracks.length > kSearchGroupPreviewCount ? '前 $kSearchGroupPreviewCount 条 / 共 ${tracks.length}${res!.isEnd ? '' : '+'} 首' : '${tracks.length} 首',
                  style: AppText.caption.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          if (loading && tracks.isEmpty)
            SoftCard(
              padding: const EdgeInsets.all(18),
              radius: 18,
              child: Row(
                children: [
                  SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent)),
                  const SizedBox(width: 12),
                  Text('正在通过「${entry.name}」搜索外部音乐…', style: AppText.bodyMuted),
                ],
              ),
            )
          else if (res?.error != null && tracks.isEmpty)
            SoftCard(
              padding: const EdgeInsets.all(16),
              radius: 18,
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, size: 20, color: Color(0xFFD93A3F)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('「${entry.name}」搜索失败', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(res!.error!, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(color: const Color(0xFFB3261E))),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SecondaryButton(
                    label: '重试',
                    height: 34,
                    onTap: () {
                      final token = _token;
                      setState(() => _loading.add(entry.id));
                      unawaited(_searchEntry(entry, q, 1, token));
                    },
                  ),
                ],
              ),
            )
          else if (res == null)
            const SizedBox.shrink()
          else if (tracks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Text('「${entry.name}」没有找到相关歌曲', style: AppText.caption),
            )
          else ...[
            Column(
              children: [
                for (final t in preview)
                  _SearchTrackTile(
                    track: t,
                    trailing: _togetherAction(context, t, together),
                    onTap: () => context.read<PlayerController>().playTrackKeepQueue(t),
                    onMore: () => showTrackActions(context, t),
                  ),
              ],
            ),
            if (res.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text('部分结果加载失败：${res.error}', maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(color: AppColors.amber, fontSize: 11.5)),
              ),
            if (hasMore) ...[
              const SizedBox(height: 8),
              Center(
                child: SecondaryButton(
                  label: '查看全部 ${entry.name} 的结果${res.isEnd ? '（${tracks.length} 首）' : ''}',
                  icon: Icons.expand_more_rounded,
                  height: 38,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => SearchResultListPage(
                      title: '${entry.name} · “$q”',
                      query: q,
                      entry: entry,
                      initialTracks: tracks,
                      initialPage: _pages[entry.id] ?? 1,
                      initialIsEnd: res.isEnd,
                    ),
                  )),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Full result list for one search group (local library or a single online
/// source), with paging for online sources.
class SearchResultListPage extends StatefulWidget {
  final String title;
  final String query;
  final SourceEntry? entry;
  final List<Track> initialTracks;
  final int initialPage;
  final bool initialIsEnd;

  const SearchResultListPage({
    super.key,
    required this.title,
    required this.query,
    this.entry,
    this.initialTracks = const [],
    this.initialPage = 1,
    this.initialIsEnd = true,
  });

  @override
  State<SearchResultListPage> createState() => _SearchResultListPageState();
}

class _SearchResultListPageState extends State<SearchResultListPage> {
  late List<Track> _tracks;
  late int _page;
  late bool _isEnd;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tracks = List<Track>.from(widget.initialTracks);
    _page = widget.initialPage;
    _isEnd = widget.initialIsEnd;
  }

  Future<void> _loadMore() async {
    final entry = widget.entry;
    if (entry == null || _loadingMore || _isEnd) return;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    final controller = context.read<SourceController>();
    final res = await controller.searchSource(entry, widget.query, page: _page + 1);
    if (!mounted) return;
    setState(() {
      _loadingMore = false;
      if (res.error != null && res.tracks.isEmpty) {
        _error = res.error;
        return;
      }
      _tracks = [..._tracks, ...res.tracks];
      _page = _page + 1;
      _isEnd = res.isEnd;
      _error = res.error;
    });
  }

  Future<void> _addToTogether(Track track) async {
    final together = context.read<ListenTogetherController>();
    final ok = await together.addTrackToQueue(track);
    if (!mounted) return;
    showLuneSnack(
      context,
      ok ? '已把「${track.title}」加入一起听队列' : (together.error ?? '加入一起听队列失败'),
      success: ok,
      error: !ok,
    );
  }

  Widget? _togetherAction(Track track, ListenTogetherController together) {
    if (!together.isActive || together.closed) return null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _addToTogether(track),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.accentSoft,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.accent.withOpacity(0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.group_add_rounded, size: 13, color: AppColors.accentDeep),
            const SizedBox(width: 3),
            Text('一起听', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    final together = context.watch<ListenTogetherController>();
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 860,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PageHeader(
                  leading: IconCircleButton(
                    icon: Icons.arrow_back_rounded,
                    size: 40,
                    tooltip: '返回',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  title: widget.title,
                  subtitle: '${_tracks.length} 首歌曲${widget.entry != null && !_isEnd ? ' · 可继续加载' : ''}',
                  padding: const EdgeInsets.only(bottom: 14),
                ),
                if (together.isActive) ...[
                  _TogetherSearchBanner(together: together),
                  const SizedBox(height: 12),
                ],
                if (_tracks.isEmpty)
                  const EmptyState(icon: Icons.search_off_rounded, title: '没有更多结果', message: '换个关键词或者返回上一页查看其他分组。')
                else
                  TrackListCard(
                    tracks: _tracks,
                    showIndex: true,
                          actionBuilder: (t) => _togetherAction(t, together),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: AppText.caption.copyWith(color: AppColors.dangerDeep, fontWeight: FontWeight.w600)),
                ],
                if (widget.entry != null && !_isEnd) ...[
                  const SizedBox(height: 14),
                  Center(
                    child: SecondaryButton(
                      label: _loadingMore ? '加载中…' : '加载更多',
                      icon: _loadingMore ? null : Icons.expand_more_rounded,
                      height: 40,
                      onTap: _loadingMore ? null : _loadMore,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// Lavender history term pill (long press removes it).
class _HistoryChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  const _HistoryChip({required this.label, required this.onTap, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      onLongPress: onDelete,
      pressedScale: 0.95,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.isDark ? AppColors.fill : const Color(0xFFF1EEFA),
          borderRadius: BorderRadius.circular(12),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 150),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.inkSoft, fontSize: 12.5),
          ),
        ),
      ),
    );
  }
}

class _HotItem {
  final String title;
  final String subtitle;
  final String query;
  final Track? cover;
  const _HotItem({required this.title, required this.subtitle, required this.query, this.cover});
}

/// Hot search strip built from real listening statistics & local library.
class _HotSearchSection extends StatelessWidget {
  final LibraryController library;
  final ValueChanged<String> onSearch;
  final VoidCallback? onOpenDiscover;
  const _HotSearchSection({required this.library, required this.onSearch, this.onOpenDiscover});

  List<_HotItem> _items(BuildContext context) {
    final stats = context.watch<ListeningStatsController>();
    final year = stats.summary(StatsPeriod.year);
    final items = <_HotItem>[];
    final used = <String>{};
    Track? repForArtist(String name) {
      for (final t in library.localTracks) {
        if (t.artist.toLowerCase() == name.toLowerCase()) return t;
      }
      return null;
    }

    for (final a in year.topArtists) {
      if (items.length >= 3) break;
      if (!used.add(a.name)) continue;
      items.add(_HotItem(title: a.name, subtitle: '热门歌手', query: a.name, cover: repForArtist(a.name)));
    }
    for (final t in year.topTracks) {
      if (items.length >= 3) break;
      if (!used.add(t.title)) continue;
      items.add(_HotItem(title: t.title, subtitle: t.artist, query: t.title, cover: library.trackById(t.trackId)));
    }
    for (final a in library.artists) {
      if (items.length >= 3) break;
      if (!used.add(a.name)) continue;
      items.add(_HotItem(title: a.name, subtitle: '热门歌手', query: a.name, cover: a.representative));
    }
    for (final t in library.localTracks) {
      if (items.length >= 3) break;
      if (!used.add(t.title)) continue;
      items.add(_HotItem(title: t.title, subtitle: t.displayArtist, query: t.title, cover: t));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final items = _items(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.local_fire_department_rounded, size: 19, color: AppColors.accent),
            const SizedBox(width: 5),
            Text('热门搜索', style: AppText.h2.copyWith(fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 130,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: items.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              if (i == items.length) {
                return _HotTopCard(
                  onTap: () {
                    if (onOpenDiscover != null) {
                      onOpenDiscover!();
                    } else {
                      showLuneSnack(context, '启用推荐音源后可在发现页浏览榜单', icon: Icons.explore_rounded);
                    }
                  },
                );
              }
              final item = items[i];
              return SizedBox(
                width: 86,
                child: ScaleTap(
                  onTap: () => onSearch(item.query),
                  pressedScale: 0.96,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 86,
                        height: 86,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(17),
                          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 5))],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: item.cover != null
                              ? CoverArt(track: item.cover!, size: 86, radius: 17, showTitle: false)
                              : Container(
                                  color: AppColors.accentSoft,
                                  alignment: Alignment.center,
                                  child: Icon(Icons.music_note_rounded, size: 30, color: AppColors.accent),
                                ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.2)),
                      const SizedBox(height: 2),
                      Text(item.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 10.5, height: 1.2)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HotTopCard extends StatelessWidget {
  final VoidCallback onTap;
  const _HotTopCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 86,
      child: ScaleTap(
        onTap: onTap,
        pressedScale: 0.96,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 86,
              height: 86,
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                borderRadius: BorderRadius.circular(17),
                boxShadow: [BoxShadow(color: AppColors.accent.withOpacity(0.28), blurRadius: 14, offset: const Offset(0, 6))],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.bar_chart_rounded, size: 24, color: Colors.white),
                  const SizedBox(height: 3),
                  const Text('TOP100', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.2)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text('热门榜单', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.2)),
            const SizedBox(height: 2),
            Text('查看全部', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 10.5, height: 1.2)),
          ],
        ),
      ),
    );
  }
}

/// Result source filter pill.
class _ResultFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool trailingArrow;
  final VoidCallback onTap;
  const _ResultFilterChip({required this.label, required this.selected, required this.onTap, this.trailingArrow = false});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.96,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          gradient: selected ? AppColors.brandGradient : null,
          color: selected ? null : AppColors.isDark ? AppColors.fill : const Color(0xFFF1EFF8),
          borderRadius: BorderRadius.circular(16),
          boxShadow: selected ? [BoxShadow(color: AppColors.accent.withOpacity(0.26), blurRadius: 10, offset: const Offset(0, 4))] : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? Colors.white : AppColors.inkSoft,
                ),
              ),
            ),
            if (trailingArrow) ...[
              const SizedBox(width: 1),
              Icon(Icons.chevron_right_rounded, size: 16, color: selected ? Colors.white : AppColors.sub),
            ],
          ],
        ),
      ),
    );
  }
}

/// Unified result row: rounded cover, title (with optional badge), artist,
/// duration and more actions.
class _SearchTrackTile extends StatelessWidget {
  final Track track;
  final String? badge;
  final Widget? trailing;
  final VoidCallback onTap;
  final VoidCallback onMore;
  const _SearchTrackTile({required this.track, this.badge, this.trailing, required this.onTap, required this.onMore});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          children: [
            CoverArt(track: track, size: 50, radius: 14, shadow: false),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5, height: 1.2),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.isDark ? AppColors.accentSoft : const Color(0xFFEFE9FF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            badge!,
                            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.accentDeep, height: 1.1),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    track.displayArtist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(fontSize: 11.5, height: 1.2),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            const SizedBox(width: 6),
            Text(
              formatDuration(track.duration),
              style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.sub, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onMore,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                child: Icon(Icons.more_horiz_rounded, size: 19, color: AppColors.sub),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Banner shown above search results while a listen-together room is active.
class _TogetherSearchBanner extends StatelessWidget {
  final ListenTogetherController together;
  const _TogetherSearchBanner({required this.together});

  @override
  Widget build(BuildContext context) {
    final queueLength = context.select<PlayerController, int>((p) => p.queue.length);
    final closed = together.closed;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [AppColors.accentSoft, AppColors.accentWarm.withOpacity(0.14)]),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.accent.withOpacity(0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(10)),
            child: const Icon(Icons.podcasts_rounded, size: 17, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  closed ? '一起听 · 房间已关闭' : '一起听进行中 · 房间 ${together.code ?? ''}',
                  style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppColors.accentDeep),
                ),
                const SizedBox(height: 2),
                Text(
                  closed
                      ? '房间已关闭，无法继续加歌。'
                      : '点击搜索结果右侧的「一起听」即可把歌曲加入房间队列，所有成员都可以加歌 · 当前队列 $queueLength 首',
                  style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45, color: AppColors.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
