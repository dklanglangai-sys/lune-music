import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/recommend.dart';
import '../models/source.dart';
import '../services/recommend_controller.dart';
import '../services/source_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/recommend_cards.dart';
import 'remote_playlist_screen.dart';

class DiscoverScreen extends StatefulWidget {
  final VoidCallback onOpenSources;
  const DiscoverScreen({super.key, required this.onOpenSources});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  int _tab = 0;
  String _sourceFilter = 'all';
  RecommendTag? _selectedTag;
  List<RecommendPlaylist> _tagItems = const [];
  bool _tagLoading = false;
  String? _tagError;
  int _tagPage = 1;
  bool _tagIsEnd = true;
  int _tagToken = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<RecommendController>().ensureLoaded();
    });
  }

  Future<void> _loadTag(RecommendTag tag, {int page = 1}) async {
    final token = ++_tagToken;
    setState(() {
      _tagLoading = true;
      if (page == 1) {
        _tagItems = const [];
        _tagError = null;
      }
    });
    final res = await context.read<SourceController>().fetchRecommendPlaylistsByTag(tag, page: page);
    if (!mounted || token != _tagToken) return;
    setState(() {
      _tagLoading = false;
      _tagError = res.error;
      _tagPage = page;
      _tagIsEnd = res.isEnd;
      _tagItems = page == 1 ? res.items : [..._tagItems, ...res.items];
    });
  }

  void _selectTag(RecommendTag? tag) {
    setState(() {
      _selectedTag = tag;
      _tagItems = const [];
      _tagError = null;
      _tagPage = 1;
      _tagIsEnd = true;
      _tagLoading = false;
    });
    if (tag != null) unawaited(_loadTag(tag));
  }

  void _openItem(RecommendPlaylist item) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RemotePlaylistScreen(item: item)));
  }

  bool _isRecommendSource(SourceEntry s) {
    if (!s.enabled || s.format.name != 'musicfree') return false;
    final m = s.methods;
    return m.contains('getTopLists') ||
        m.contains('getRecommendPlaylistTags') ||
        m.contains('getRecommendSheetTags') ||
        m.contains('getRecommendPlaylistsByTag') ||
        m.contains('getRecommendSheetsByTag');
  }

  @override
  Widget build(BuildContext context) {
    final recommend = context.watch<RecommendController>();
    final sources = context.watch<SourceController>();
    final recSources = sources.sources.where(_isRecommendSource).toList();
    if (recommend.isStale && !recommend.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) recommend.ensureLoaded();
      });
    }
    final padding = pagePadding(context);
    final allTags = <RecommendTag>[];
    final seenTag = <String>{};
    for (final g in recommend.tagGroups) {
      if (_sourceFilter != 'all' && g.sourceId != _sourceFilter) continue;
      for (final t in g.tags) {
        if (seenTag.add('${t.sourceId}_${t.id}_${t.title}')) allTags.add(t);
      }
    }
    final displayTags = allTags.take(22).toList();
    final effectiveTag = _selectedTag != null &&
            recSources.any((s) => s.id == _selectedTag!.sourceId) &&
            (_sourceFilter == 'all' || _selectedTag!.sourceId == _sourceFilter)
        ? _selectedTag
        : null;
    final defaultItems = recommend.playlists.where((p) => _sourceFilter == 'all' || p.sourceId == _sourceFilter).toList();
    final topGroups = recommend.topGroups.where((g) => _sourceFilter == 'all' || g.sourceId == _sourceFilter).toList();
    final topCount = topGroups.fold<int>(0, (s, g) => s + g.items.length);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
          }),
          child: SingleChildScrollView(
            padding: padding,
            child: PageBody(
              maxWidth: 1160,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconCircleButton(icon: Icons.arrow_back_rounded, size: 40, tooltip: '返回', onTap: () => Navigator.of(context).maybePop()),
                      const SizedBox(width: 12),
                      Expanded(child: Text('热门推荐', style: AppText.h3)),
                      IconCircleButton(
                        icon: Icons.refresh_rounded,
                        size: 38,
                        tooltip: '刷新推荐',
                        onTap: recommend.isLoading ? null : () => recommend.refresh(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _heroCard(recommend, recSources, defaultItems.length, topCount),
                  const SizedBox(height: 16),
                  if (recSources.isEmpty)
                    _noSourcesCard()
                  else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SegmentedControl<int>(
                          selected: _tab,
                          onChanged: (v) => setState(() => _tab = v),
                          items: [
                            (value: 0, label: '推荐歌单', icon: Icons.auto_awesome_rounded),
                            (value: 1, label: '热门榜单', icon: Icons.local_fire_department_rounded),
                          ],
                        ),
                        const SizedBox(width: 4),
                        FilterPill(label: '全部音源', selected: _sourceFilter == 'all', onTap: () {
                          setState(() {
                            _sourceFilter = 'all';
                          });
                          _selectTag(null);
                        }),
                        ...recSources.map((s) => FilterPill(
                              label: s.name,
                              selected: _sourceFilter == s.id,
                              onTap: () {
                                setState(() => _sourceFilter = s.id);
                                _selectTag(null);
                              },
                            )),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (recommend.errors.isNotEmpty && (defaultItems.isEmpty || recommend.isLoading))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: RecommendErrorBanner(errors: recommend.errors, onRetry: recommend.isLoading ? null : () => recommend.refresh()),
                      ),
                    if (_tab == 0)
                      _buildPlaylistsTab(recommend, defaultItems, displayTags, effectiveTag, recSources)
                    else
                      _buildTopTab(recommend, topGroups),
                  ],
                  const SizedBox(height: 22),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _heroCard(RecommendController recommend, List<SourceEntry> recSources, int playlistCount, int topCount) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2B2338), Color(0xFF17171F)]),
        boxShadow: AppShadows.floating,
      ),
      child: Stack(
        children: [
          Positioned(
            right: -50,
            top: -70,
            child: Container(
              width: 210,
              height: 210,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [AppColors.accent.withOpacity(0.5), AppColors.accent.withOpacity(0.0)])),
            ),
          ),
          Positioned(
            left: 80,
            bottom: -120,
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [AppColors.purple.withOpacity(0.45), AppColors.purple.withOpacity(0.0)])),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.local_fire_department_rounded, size: 15, color: Color(0xFFFFC56B)),
                  const SizedBox(width: 5),
                  Text('DISCOVER · 热门推荐', style: AppText.label.copyWith(color: const Color(0xFFFFD9AE), fontSize: 10.5)),
                ],
              ),
              const SizedBox(height: 8),
              Text('发现此刻正在流行的声音', style: AppText.h2.copyWith(color: Colors.white, fontSize: 21)),
              const SizedBox(height: 5),
              Text(
                '来自 ${recSources.length} 个已启用的 MusicFree 数据源：推荐歌单、分类标签与实时榜单，点开即可播放或下载。',
                style: TextStyle(fontSize: 12.5, color: Colors.white.withOpacity(0.64), fontWeight: FontWeight.w500, height: 1.5),
              ),
              const SizedBox(height: 13),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _heroStat('$playlistCount', '推荐歌单'),
                  _heroStat('$topCount', '热门榜单'),
                  _heroStat('${recSources.length}', '在线音源'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroStat(String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.09), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white.withOpacity(0.1))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(color: Colors.white.withOpacity(0.62), fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _noSourcesCard() {
    return SoftCard(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
      child: EmptyState(
        compact: true,
        icon: Icons.recommend_outlined,
        title: '导入 MusicFree 数据源后解锁推荐',
        message: '推荐歌单、分类标签与热门榜单由已启用的 MusicFree 数据源提供，导入并启用后会在这里自动展示。',
        action: PrimaryButton(label: '导入数据源', icon: Icons.hub_rounded, height: 40, onTap: widget.onOpenSources),
      ),
    );
  }

  Widget _buildPlaylistsTab(RecommendController recommend, List<RecommendPlaylist> defaultItems, List<RecommendTag> tags, RecommendTag? effectiveTag, List<SourceEntry> recSources) {
    final items = effectiveTag == null ? defaultItems : _tagItems;
    final loading = effectiveTag == null ? recommend.isLoading : _tagLoading;
    final error = effectiveTag == null ? (items.isEmpty && recommend.errors.isNotEmpty ? recommend.errors.first.message : null) : _tagError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tags.isNotEmpty) ...[
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterPill(label: '为你推荐', icon: Icons.recommend_rounded, selected: effectiveTag == null, onTap: () => _selectTag(null)),
                ),
                ...tags.map((t) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterPill(
                        label: t.title,
                        selected: effectiveTag?.sourceId == t.sourceId && effectiveTag?.id == t.id,
                        onTap: () => _selectTag(t),
                      ),
                    )),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (loading && items.isEmpty)
          _playlistGrid(List.generate(6, (i) => null))
        else if (error != null && items.isEmpty)
          SoftCard(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: EmptyState(
              compact: true,
              icon: Icons.cloud_off_rounded,
              title: '暂时没有拿到推荐内容',
              message: '$error\n\n不会自动重试；可以手动刷新，或切换到其他音源。',
              action: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  PrimaryButton(
                    label: '重试一次',
                    icon: Icons.refresh_rounded,
                    height: 40,
                    onTap: () {
                      if (effectiveTag != null) {
                        unawaited(_loadTag(effectiveTag));
                      } else {
                        recommend.refresh();
                      }
                    },
                  ),
                  SecondaryButton(label: '管理音乐源', height: 40, onTap: widget.onOpenSources),
                ],
              ),
            ),
          )
        else if (items.isEmpty)
          SoftCard(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: EmptyState(
              compact: true,
              icon: Icons.auto_awesome_outlined,
              title: '这个音源暂时没有推荐歌单',
              message: '切换标签或其他音源看看，或刷新一次。',
              action: SecondaryButton(label: '刷新推荐', icon: Icons.refresh_rounded, height: 40, onTap: () => recommend.refresh()),
            ),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  effectiveTag == null ? '为你推荐 · ${items.length} 个歌单' : '「${effectiveTag.title}」· ${items.length} 个歌单',
                  style: AppText.caption.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (loading)
                SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent)),
            ],
          ),
          const SizedBox(height: 10),
          _playlistGrid(items.map((e) => e).toList()),
          if (effectiveTag != null && !_tagIsEnd) ...[
            const SizedBox(height: 14),
            Center(
              child: SecondaryButton(
                label: _tagLoading ? '加载中…' : '加载更多',
                icon: _tagLoading ? null : Icons.expand_more_rounded,
                height: 40,
                onTap: _tagLoading ? null : () => _loadTag(effectiveTag, page: _tagPage + 1),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _playlistGrid(List<RecommendPlaylist?> items) {
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final cols = w >= 1020 ? 4 : (w >= 700 ? 3 : 2);
      const spacing = 16.0;
      final cardWidth = (w - spacing * (cols - 1)) / cols;
      return Wrap(
        spacing: spacing,
        runSpacing: 20,
        children: items.map((item) {
          if (item == null) return RecommendCardSkeleton(width: cardWidth);
          return RecommendCard(item: item, width: cardWidth, onTap: () => _openItem(item));
        }).toList(),
      );
    });
  }

  Widget _buildTopTab(RecommendController recommend, List<RecommendTopGroup> groups) {
    if (recommend.isLoading && groups.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 34),
        child: Center(
          child: Column(
            children: [
              SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.accent)),
              const SizedBox(height: 12),
              Text('正在获取热门榜单…', style: AppText.bodyMuted),
            ],
          ),
        ),
      );
    }
    if (groups.isEmpty) {
      return SoftCard(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: EmptyState(
          compact: true,
          icon: Icons.local_fire_department_outlined,
          title: '暂时没有可用的榜单',
          message: '当前音源没有返回榜单数据，可能受网络或上游接口影响。可以手动刷新，或切换其他音源。',
          action: Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              PrimaryButton(label: '重试一次', icon: Icons.refresh_rounded, height: 40, onTap: recommend.isLoading ? null : () => recommend.refresh()),
              SecondaryButton(label: '管理音乐源', height: 40, onTap: widget.onOpenSources),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (recommend.isLoading)
          Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: LinearProgressIndicator(minHeight: 2.5, color: AppColors.accent, backgroundColor: AppColors.fill),
          ),
        ...groups.map((g) => Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(g.title, style: AppText.h3.copyWith(fontSize: 16.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 8),
                      RecommendSourceBadge(name: g.sourceName),
                      const SizedBox(width: 6),
                      Text('${g.items.length} 个榜单', style: AppText.caption.copyWith(fontSize: 11.5)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 206,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      itemCount: g.items.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 13),
                      itemBuilder: (context, i) => RecommendCard(item: g.items[i], width: 136, onTap: () => _openItem(g.items[i])),
                    ),
                  ),
                ],
              ),
            )),
      ],
    );
  }
}
