import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/source.dart';
import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/listen_together_controller.dart';
import '../services/player_controller.dart';
import '../services/source_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/source_logo.dart';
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

  @override
  void dispose() {
    _debounce?.cancel();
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

  Future<void> _runSearch(String q) async {
    if (q.isEmpty) return;
    final token = ++_token;
    final library = context.read<LibraryController>();
    final sources = context.read<SourceController>();
    unawaited(library.addSearchHistory(q));
    final local = library.searchLocal(q);
    final targets = sources.sources.where((s) => s.enabled && s.canSearch).toList();
    if (!mounted) return;
    setState(() {
      _activeQuery = q;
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
            const PageHeader(
              title: '搜索',
              subtitle: '本地优先，自动聚合可用音源，支持搜索外部音乐',
              padding: EdgeInsets.only(bottom: 16),
            ),
            Container(
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: hasQuery ? AppColors.accent.withOpacity(0.45) : AppColors.line, width: hasQuery ? 1.4 : 1),
                boxShadow: AppShadows.card,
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
                style: AppText.body.copyWith(fontSize: 15.5),
                decoration: InputDecoration(
                  hintText: '搜索歌曲、歌手或专辑',
                  hintStyle: AppText.bodyMuted.copyWith(color: AppColors.faint, fontSize: 15),
                  prefixIcon: Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(Icons.search_rounded, size: 22, color: AppColors.sub),
                  ),
                  suffixIcon: hasQuery
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            _debounce?.cancel();
                            _controller.clear();
                            _onChanged('');
                          },
                          child: Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: Icon(Icons.cancel_rounded, size: 20, color: AppColors.faint),
                          ),
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 15),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.travel_explore_rounded, size: 15, color: AppColors.green),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    searchable.isEmpty
                        ? '优先匹配本地曲库 · 还没有可用的在线音源，导入数据源后即可搜索外部音乐'
                        : '优先匹配本地曲库 · 自动聚合并发搜索 ${searchable.length} 个在线音源 · 每个分组展示前 $kSearchGroupPreviewCount 条',
                    style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.sub, height: 1.4),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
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
    final suggestions = <String>['周杰伦', '花海', '晴天', '林俊杰', '夜曲'];
    final artists = library.artists.take(4).map((a) => a.name).toList();
    final seen = <String>{};
    final chips = [...suggestions, ...artists].where(seen.add).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (library.searchHistory.isNotEmpty) ...[
          SoftCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(10)),
                      child: Icon(Icons.history_rounded, size: 18, color: AppColors.accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text('搜索历史', style: AppText.h3)),
                    SecondaryButton(
                      label: '清空',
                      icon: Icons.delete_outline_rounded,
                      height: 30,
                      onTap: () async {
                        await library.clearSearchHistory();
                        if (context.mounted) showLuneSnack(context, '已清空搜索历史');
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: library.searchHistory
                      .take(3)
                      .map((q) => _HistoryChip(label: q, onTap: () => _applyQuery(q), onDelete: () => unawaited(library.removeSearchHistory(q))))
                      .toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        SoftCard(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(11)),
                    child: Icon(Icons.travel_explore_rounded, size: 19, color: AppColors.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('试试这些关键词', style: AppText.h3),
                        const SizedBox(height: 2),
                        Text('点击即可搜索本地曲库与已启用的在线音源', style: AppText.caption),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: chips
                    .map((s) => FilterPill(label: s, icon: Icons.north_west_rounded, onTap: () => _applyQuery(s)))
                    .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        SectionHeader(
          title: '在线搜索音源',
          subtitle: searchable.isEmpty ? '启用 MusicFree 插件后即可搜索外部音乐' : '自动参与搜索 · 播放时自动选择当前可用音源',
          padding: const EdgeInsets.only(bottom: 12),
        ),
        if (searchable.isEmpty)
          SoftCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: AppColors.purpleSoft, borderRadius: BorderRadius.circular(14)),
                      child: Icon(Icons.extension_rounded, color: AppColors.purple, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('还没有可搜索的在线音源', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 3),
                          Text('导入 MusicFree 或 LXMUSIC 数据源后，即可在这里搜索外部音乐。', style: AppText.caption.copyWith(height: 1.45)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PrimaryButton(
                      label: '导入数据源',
                      icon: Icons.add_rounded,
                      height: 38,
                      onTap: widget.onOpenSources,
                    ),
                  ],
                ),
              ],
            ),
          )
        else ...[
          ...searchable.map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SoftCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  radius: 18,
                  onTap: () => _applyQuery(_activeQuery.isNotEmpty ? _activeQuery : '周杰伦'),
                  child: Row(
                    children: [
                      SourceLogo(entry: s, size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(
                              'MusicFree · v${s.version}${s.author.isNotEmpty ? ' · ${s.author}' : ''} · 支持搜索 ${s.searchTypes.isEmpty ? 'music' : s.searchTypes.join(' / ')}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (s.hasError)
                        TagBadge(label: '上次异常', color: AppColors.amber)
                      else ...[
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(color: AppColors.green, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Text('就绪', style: AppText.caption.copyWith(color: AppColors.green, fontWeight: FontWeight.w700)),
                      ],
                    ],
                  ),
                ),
              )),
        ],
        if (sources.lxCount > 0) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 16, color: Color(0xFF0E9F8A)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${sources.lxCount} 个 LXMUSIC 自定义源已就绪，与 MusicFree 插件并行参与取链、歌词与封面解析，无主次之分。',
                  style: AppText.caption.copyWith(height: 1.45),
                ),
              ),
            ],
          ),
        ],
        if (widget.onOpenDiscover != null) ...[
          const SizedBox(height: 20),
          SoftCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFF7A59), Color(0xFFFFB25C)]), borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.local_fire_department_rounded, size: 22, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('不知道听什么？看看热门推荐', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text('推荐歌单、分类标签与实时榜单，全部来自已启用的 MusicFree 音源。', style: AppText.caption.copyWith(height: 1.45)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SecondaryButton(label: '去发现', icon: Icons.explore_rounded, height: 36, onTap: widget.onOpenDiscover!),
              ],
            ),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '“$q” 的搜索结果',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.h3,
              ),
            ),
            if (anyLoading)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
              ),
          ],
        ),
        if (together.isActive) ...[
          const SizedBox(height: 10),
          _TogetherSearchBanner(together: together),
        ],
        const SizedBox(height: 14),
        if (_localResults.isNotEmpty) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: AppColors.successSoft, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Icon(Icons.check_circle_rounded, size: 15, color: AppColors.green),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '已在本地曲库优先匹配到 ${_localResults.length} 首歌曲，无需联网即可播放',
                    style: AppText.caption.copyWith(color: const Color(0xFF1B7A3E), fontWeight: FontWeight.w600, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          SectionHeader(
            title: '本地音乐 · 优先匹配',
            subtitle: '${_localResults.length} 首匹配歌曲${_localResults.length > kSearchGroupPreviewCount ? ' · 展示前 $kSearchGroupPreviewCount 条' : ''}',
            padding: const EdgeInsets.only(bottom: 10),
          ),
          TrackListCard(
            tracks: _localResults.take(kSearchGroupPreviewCount).toList(),
            actionBuilder: (t) => _togetherAction(context, t, together),
          ),
          if (_localResults.length > kSearchGroupPreviewCount)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(
                child: SecondaryButton(
                  label: '查看全部 ${_localResults.length} 首本地歌曲',
                  icon: Icons.expand_more_rounded,
                  height: 38,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => SearchResultListPage(title: '本地音乐 · “$q”', initialTracks: _localResults, query: q),
                  )),
                ),
              ),
            ),
          const SizedBox(height: 22),
        ],
        ...onlineEntries.map((entry) => _buildOnlineSection(context, entry, q, together)),
        if (onlineEntries.isEmpty)
          SoftCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: AppColors.sub),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '当前只搜索了本地曲库。启用或导入在线音源后，会自动同时搜索外部音乐。',
                        style: AppText.caption.copyWith(height: 1.45),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PrimaryButton(
                      label: '导入数据源',
                      icon: Icons.add_rounded,
                      height: 36,
                      onTap: widget.onOpenSources,
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (nothing)
          Padding(
            padding: const EdgeInsets.only(top: 26),
            child: EmptyState(
              compact: true,
              icon: Icons.search_off_rounded,
              title: '没有找到“$q”',
              message: '检查一下拼写，或者启用更多数据源再试试。',
            ),
          ),
        if (anyLoading && _localResults.isEmpty && onlineEntries.every((e) => _online[e.id] == null))
          Padding(
            padding: const EdgeInsets.only(top: 28),
            child: Center(
              child: Column(
                children: [
                  SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.accent)),
                  const SizedBox(height: 12),
                  Text('正在搜索在线音源…', style: AppText.bodyMuted),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildOnlineSection(BuildContext context, SourceEntry entry, String q, ListenTogetherController together) {
    final res = _online[entry.id];
    final loading = _loading.contains(entry.id);
    final isMf = entry.format == SourceFormat.musicfree;
    final color = isMf ? AppColors.purple : const Color(0xFF0E9F8A);
    final tracks = res?.tracks ?? const <Track>[];
    final preview = tracks.take(kSearchGroupPreviewCount).toList();
    final hasMore = tracks.length > kSearchGroupPreviewCount || (res != null && !res.isEnd);

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(9)),
                child: Icon(isMf ? Icons.extension_rounded : Icons.bolt_rounded, size: 15, color: color),
              ),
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
            TrackListCard(
              tracks: preview,
              actionBuilder: (t) => _togetherAction(context, t, together),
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


/// A search-history term with an inline remove button.
class _HistoryChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  const _HistoryChip({required this.label, required this.onTap, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.fill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.lineSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 7, 6, 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.search_rounded, size: 13, color: AppColors.sub),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.ink)),
                  ),
                ],
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDelete,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 7, 9, 7),
              child: Icon(Icons.close_rounded, size: 14, color: AppColors.faint),
            ),
          ),
        ],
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
    final queueLength = context.watch<PlayerController>().queue.length;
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
