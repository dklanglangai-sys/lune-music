import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/recommend.dart';
import '../models/track.dart';
import '../services/player_controller.dart';
import '../services/source_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/batch_favorite.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/track_row.dart';

/// Remote playlist / chart detail backed by a MusicFree plugin.
class RemotePlaylistScreen extends StatefulWidget {
  final RecommendPlaylist item;
  const RemotePlaylistScreen({super.key, required this.item});

  @override
  State<RemotePlaylistScreen> createState() => _RemotePlaylistScreenState();
}

class _RemotePlaylistScreenState extends State<RemotePlaylistScreen> {
  List<Track> _tracks = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _isEnd = true;
  int _page = 1;
  String? _error;
  String? _title;
  String? _description;
  String? _artwork;
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _toggleAll() {
    setState(() {
      final allSelected = _tracks.isNotEmpty && _tracks.every((t) => _selectedIds.contains(t.id));
      if (allSelected) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(_tracks.map((t) => t.id));
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _title = widget.item.title;
    _description = widget.item.description;
    _artwork = widget.item.artwork;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(1));
  }

  Future<void> _load(int page) async {
    if (page > 1 && (_loadingMore || _isEnd)) return;
    setState(() {
      if (page == 1) {
        _loading = true;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    final controller = context.read<SourceController>();
    // Detail pages never auto-retry: a failure surfaces with an explicit retry.
    final res = await controller.fetchRemotePlaylist(widget.item, page: page);
    if (!mounted) return;
    setState(() {
      if (page == 1) {
        _tracks = res.tracks;
        _error = res.error;
        _loading = false;
      } else {
        _tracks = [..._tracks, ...res.tracks];
        _loadingMore = false;
      }
      if (res.error == null) {
        _page = page;
        _isEnd = res.isEnd;
        if (res.title != null && res.title!.isNotEmpty) _title = res.title;
        if (res.description != null && res.description!.isNotEmpty) _description = res.description;
        if (res.artwork != null && res.artwork!.isNotEmpty) _artwork = res.artwork;
      } else if (page > 1) {
        // Keep already-loaded songs; show a snackbar for the failed page.
        showLuneSnack(context, '加载更多失败：${res.error}', error: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final padding = pagePadding(context);
    final total = _tracks.fold(Duration.zero, (s, t) => s + (t.duration ?? Duration.zero));
    final title = _title ?? widget.item.title;
    final artwork = _artwork ?? widget.item.artwork;

    Future<void> usePlaylist() async {
      await player.playQueue(_tracks, startIndex: 0);
      if (mounted) showLuneSnack(context, '已将「$title」设为播放队列', success: true);
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 1020,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconCircleButton(icon: Icons.arrow_back_rounded, size: 40, tooltip: '返回', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 12),
                    Expanded(child: Text(widget.item.isTop ? '热门榜单' : '推荐歌单', style: AppText.h3)),
                    if (_tracks.isNotEmpty && !_selectionMode) ...[
                      const SizedBox(width: 8),
                      IconCircleButton(
                        icon: Icons.checklist_rounded,
                        size: 38,
                        iconSize: 19,
                        tooltip: '批量加入我喜欢',
                        onTap: () => setState(() {
                          _selectionMode = true;
                          _selectedIds.clear();
                        }),
                      ),
                    ],
                    if (!_selectionMode) ...[
                      const SizedBox(width: 8),
                      IconCircleButton(icon: Icons.refresh_rounded, size: 38, tooltip: '刷新', onTap: _loading ? null : () => _load(1)),
                    ],
                  ],
                ),
                const SizedBox(height: 18),
                LayoutBuilder(builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  final compact = w < 640;
                  final coverSize = compact ? (w * 0.66).clamp(176.0, 280.0) : (w * 0.28).clamp(180.0, 264.0);
                  final cover = CoverArt(
                    artworkUrl: artwork,
                    title: title,
                    seed: widget.item.paletteKey,
                    size: coverSize,
                    radius: 26,
                    shadow: true,
                    showTitle: false,
                  );
                  final info = Column(
                    crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: compact ? WrapAlignment.center : WrapAlignment.start,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TagBadge(
                            label: widget.item.platform,
                            color: AppColors.purple,
                            icon: widget.item.isTop ? Icons.local_fire_department_rounded : Icons.extension_rounded,
                          ),
                          if (!_loading) TagBadge(label: '${_tracks.length} 首歌曲', color: AppColors.sub),
                          if (!_loading && total > Duration.zero) TagBadge(label: formatDurationLong(total), color: AppColors.sub),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: Text(title, textAlign: compact ? TextAlign.center : TextAlign.start, style: AppText.h1.copyWith(fontSize: compact ? 26 : 30)),
                      ),
                      if (_description != null && _description!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: Text(_description!, maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: compact ? TextAlign.center : TextAlign.start, style: AppText.bodyMuted.copyWith(height: 1.5)),
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: PrimaryButton(
                          label: '使用此歌单',
                          icon: Icons.playlist_play_rounded,
                          expanded: true,
                          height: 46,
                          onTap: _tracks.isEmpty ? null : usePlaylist,
                        ),
                      ),
                    ],
                  );
                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [cover, const SizedBox(height: 20), SizedBox(width: double.infinity, child: info)],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [cover, const SizedBox(width: 28), Expanded(child: info)],
                  );
                }),
                const SizedBox(height: 24),
                if (_loading)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Center(
                      child: Column(
                        children: [
                          SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.accent)),
                          const SizedBox(height: 12),
                          Text('正在从「${widget.item.platform}」载入歌曲…', style: AppText.bodyMuted),
                        ],
                      ),
                    ),
                  )
                else if (_error != null && _tracks.isEmpty)
                  SoftCard(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: EmptyState(
                      compact: true,
                      icon: Icons.cloud_off_rounded,
                      title: '歌单加载失败',
                      message: '$_error\n\n失败后不会自动重试。你可以稍后手动再试一次，或返回选择其他推荐。',
                      action: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          PrimaryButton(label: '重试一次', icon: Icons.refresh_rounded, height: 40, onTap: () => _load(1)),
                          SecondaryButton(label: '返回', height: 40, onTap: () => Navigator.of(context).maybePop()),
                        ],
                      ),
                    ),
                  )
                else if (_tracks.isEmpty)
                  SoftCard(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: EmptyState(
                      compact: true,
                      icon: Icons.music_off_rounded,
                      title: '这里暂时没有可播放的歌曲',
                      message: '换个歌单或榜单试试，内容由「${widget.item.platform}」提供。',
                    ),
                  )
                else ...[
                  if (_selectionMode) ...[
                    BatchFavoriteBar(
                      selectedCount: _selectedIds.length,
                      onCancel: () => setState(() {
                        _selectionMode = false;
                        _selectedIds.clear();
                      }),
                      onConfirm: () async {
                        await addSelectedToFavorites(context, _tracks, _selectedIds);
                        if (!mounted) return;
                        setState(() {
                          _selectionMode = false;
                          _selectedIds.clear();
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  SectionHeader(
                    title: '歌曲列表',
                    subtitle: _isEnd ? null : '可继续加载',
                    padding: const EdgeInsets.only(bottom: 10),
                  ),
                  TrackListCard(
                    tracks: _tracks,
                    showIndex: true,
                    selectionMode: _selectionMode,
                    selectedIds: _selectedIds,
                    onToggleSelection: _toggleSelection,
                    onToggleAllSelection: _toggleAll,
                  ),
                  if (!_isEnd) ...[
                    const SizedBox(height: 14),
                    Center(
                      child: SecondaryButton(
                        label: _loadingMore ? '加载中…' : '加载更多',
                        icon: _loadingMore ? null : Icons.expand_more_rounded,
                        onTap: _loadingMore ? null : () => _load(_page + 1),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
