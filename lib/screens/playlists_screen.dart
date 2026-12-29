import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/batch_favorite.dart';
import '../widgets/collection_sheets.dart';
import '../widgets/common.dart';
import '../widgets/share_actions.dart';
import '../widgets/track_actions.dart';
import '../widgets/track_row.dart';

class PlaylistsScreen extends StatelessWidget {
  final ValueChanged<String> onOpenPlaylist;
  const PlaylistsScreen({super.key, required this.onOpenPlaylist});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final padding = pagePadding(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        top: true,
        bottom: false,
        child: SingleChildScrollView(
      padding: padding.copyWith(top: padding.top + 12),
      child: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PageHeader(
              leading: Navigator.of(context).canPop()
                  ? IconCircleButton(
                      icon: Icons.arrow_back_rounded,
                      size: 40,
                      tooltip: '返回',
                      onTap: () => Navigator.of(context).maybePop(),
                    )
                  : null,
              title: '歌单',
              subtitle: '把喜欢的声音，收进自己的秩序里',
              actions: [
                SecondaryButton(
                  label: '导入分享',
                  icon: Icons.download_for_offline_rounded,
                  onTap: () async {
                    final result = await showImportShareSheet(context);
                    if (result == null || !context.mounted) return;
                    if (result.playedTrackTitle != null) {
                      showLuneSnack(context, '已定位并播放分享的单曲：${result.playedTrackTitle}', success: true, icon: Icons.play_circle_rounded);
                    } else if (result.playlistName != null) {
                      showLuneSnack(context, '已导入为歌单「${result.playlistName}」', success: true, icon: Icons.playlist_add_check_rounded);
                    }
                  },
                ),
                PrimaryButton(label: '新建歌单', icon: Icons.add_rounded, onTap: () => createPlaylistFlow(context)),
              ],
            ),
            LayoutBuilder(builder: (context, constraints) {
              final w = constraints.maxWidth;
              final cols = w >= 1020 ? 4 : (w >= 720 ? 3 : 2);
              const spacing = 16.0;
              final cardWidth = (w - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: 22,
                children: [
                  SizedBox(
                    width: cardWidth,
                    child: _PlaylistGridCard(
                      name: '我喜欢的音乐',
                      count: library.favoriteTracks.length,
                      cover: PlaylistCover(tracks: library.favoriteTracks, size: cardWidth, isFavorites: true),
                      onTap: () => onOpenPlaylist('favorites'),
                      onShare: () => showSharePlaylistSheet(
                        context,
                        title: '我喜欢的音乐',
                        description: '所有让你心动过的旋律',
                        tracks: library.favoriteTracks,
                      ),
                    ),
                  ),
                  ...library.playlists.map((pl) => SizedBox(
                        width: cardWidth,
                        child: _PlaylistGridCard(
                          name: pl.name,
                          count: pl.trackIds.length,
                          cover: PlaylistCover(tracks: library.playlistTracks(pl.id), size: cardWidth, seedName: pl.name),
                          onTap: () => onOpenPlaylist(pl.id),
                          onRename: () => _renamePlaylist(context, pl),
                          onDelete: () => _deletePlaylist(context, pl),
                          onShare: () => showSharePlaylistSheet(
                            context,
                            title: pl.name,
                            description: pl.description,
                            tracks: library.playlistTracks(pl.id),
                          ),
                        ),
                      )),
                  SizedBox(
                    width: cardWidth,
                    child: ScaleTap(
                      onTap: () => createPlaylistFlow(context),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: cardWidth,
                            height: cardWidth,
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(color: AppColors.accentSoft, shape: BoxShape.circle),
                                  child: Icon(Icons.add_rounded, size: 26, color: AppColors.accent),
                                ),
                                const SizedBox(height: 10),
                                Text('新建歌单', style: AppText.body.copyWith(fontWeight: FontWeight.w700, color: AppColors.sub)),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text('新建歌单', style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5)),
                          const SizedBox(height: 2),
                          Text('收藏下一段心情', style: AppText.caption),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }),
          ],
        ),
      ),
      ),
      ),
    );
  }

  Future<void> _renamePlaylist(BuildContext context, Playlist pl) async {
    final library = context.read<LibraryController>();
    final name = await showTextInputDialog(
      context,
      title: '重命名歌单',
      initialValue: pl.name,
      hint: '歌单名称',
      confirmLabel: '保存',
    );
    if (name == null || name.trim().isEmpty) return;
    await library.renamePlaylist(pl.id, name);
    if (context.mounted) showLuneSnack(context, '歌单已重命名', success: true);
  }

  Future<void> _deletePlaylist(BuildContext context, Playlist pl) async {
    final library = context.read<LibraryController>();
    final ok = await confirmRemoveLocalFiles(context, pl);
    if (!ok) return;
    await library.deletePlaylist(pl.id);
    if (context.mounted) showLuneSnack(context, '歌单「${pl.name}」已删除');
  }
}

class _PlaylistGridCard extends StatelessWidget {
  final String name;
  final int count;
  final Widget cover;
  final VoidCallback onTap;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;
  final VoidCallback? onShare;

  const _PlaylistGridCard({
    required this.name,
    required this.count,
    required this.cover,
    required this.onTap,
    this.onRename,
    this.onDelete,
    this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              cover,
              if (onRename != null || onShare != null)
                Positioned(
                  top: 8,
                  right: 8,
                  child: PopupMenuButton<String>(
                    tooltip: '歌单操作',
                    color: AppColors.surface,
                    elevation: 8,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    onSelected: (v) {
                      if (v == 'rename') onRename?.call();
                      if (v == 'delete') onDelete?.call();
                      if (v == 'share') onShare?.call();
                    },
                    itemBuilder: (_) => [
                      if (onShare != null)
                        PopupMenuItem(
                          value: 'share',
                          height: 40,
                          child: Row(children: [Icon(Icons.ios_share_rounded, size: 18, color: AppColors.blue), SizedBox(width: 9), Text('分享歌单', style: TextStyle(fontSize: 14))]),
                        ),
                      if (onRename != null)
                        PopupMenuItem(
                          value: 'rename',
                          height: 40,
                          child: Row(children: [Icon(Icons.edit_outlined, size: 18, color: AppColors.sub), SizedBox(width: 9), Text('重命名', style: TextStyle(fontSize: 14))]),
                        ),
                      if (onDelete != null)
                        PopupMenuItem(
                          value: 'delete',
                          height: 40,
                          child: Row(children: [Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFE5484D)), SizedBox(width: 9), Text('删除歌单', style: TextStyle(fontSize: 14, color: Color(0xFFE5484D)))]),
                        ),
                    ],
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.35),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.more_horiz_rounded, size: 18, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5)),
          const SizedBox(height: 2),
          Text('$count 首歌曲', style: AppText.caption),
        ],
      ),
    );
  }
}

class PlaylistDetailScreen extends StatefulWidget {
  final String playlistId;
  final VoidCallback? onExplore;
  const PlaylistDetailScreen({super.key, required this.playlistId, this.onExplore});

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  Future<void> _onMenu(BuildContext context, String value, String title, String description, List<Track> tracks, Playlist? playlist) async {
    final library = context.read<LibraryController>();
    if (value == 'share') {
      await showSharePlaylistSheet(context, title: title, description: description, tracks: tracks);
    } else if (value == 'rename' && playlist != null) {
      final name = await showTextInputDialog(context, title: '重命名歌单', initialValue: playlist.name, confirmLabel: '保存');
      if (name != null && name.trim().isNotEmpty) {
        await library.renamePlaylist(playlist.id, name);
        if (context.mounted) showLuneSnack(context, '歌单已重命名', success: true);
      }
    } else if (value == 'delete' && playlist != null) {
      final ok = await confirmRemoveLocalFiles(context, playlist);
      if (!ok) return;
      await library.deletePlaylist(playlist.id);
      if (context.mounted) Navigator.of(context).maybePop();
    }
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _toggleAll(List<Track> tracks) {
    setState(() {
      final allSelected = tracks.isNotEmpty && tracks.every((t) => _selectedIds.contains(t.id));
      if (allSelected) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(tracks.map((t) => t.id));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final player = context.read<PlayerController>();
    final isFavorites = widget.playlistId == 'favorites';
    final playlist = isFavorites ? null : library.playlistById(widget.playlistId);
    final tracks = isFavorites ? library.favoriteTracks : library.playlistTracks(widget.playlistId);
    final title = isFavorites ? '我喜欢的音乐' : (playlist?.name ?? '歌单');
    final description = isFavorites ? '所有让你心动过的旋律，都在这里。' : (playlist?.description ?? '');
    final total = tracks.fold(Duration.zero, (sum, t) => sum + (t.duration ?? Duration.zero));
    final localCount = tracks.where((t) => t.isLocal).length;
    final onlineCount = tracks.length - localCount;
    final padding = pagePadding(context);

    // Explicitly replace the whole queue with this playlist's songs.
    void usePlaylist() async {
      await player.playQueue(tracks, startIndex: 0);
      if (context.mounted) showLuneSnack(context, '已将「$title」设为播放队列', success: true);
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          Positioned(
            top: -130,
            right: -90,
            child: IgnorePointer(
              child: Container(
                width: 340,
                height: 340,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [AppColors.accent.withOpacity(0.16), AppColors.accent.withOpacity(0.0)])),
              ),
            ),
          ),
          Positioned(
            top: 160,
            left: -120,
            child: IgnorePointer(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [AppColors.purple.withOpacity(0.12), AppColors.purple.withOpacity(0.0)])),
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: padding,
              child: PageBody(
                maxWidth: 1080,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ------------------------------------------- Top bar
                    Row(
                      children: [
                        IconCircleButton(
                          icon: Icons.arrow_back_rounded,
                          size: 40,
                          tooltip: '返回',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(child: Text('歌单', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                        if (tracks.isNotEmpty && !isFavorites && !_selectionMode) ...[
                          const SizedBox(width: 8),
                          IconCircleButton(
                            icon: Icons.checklist_rounded,
                            size: 40,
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
                          IconCircleButton(
                            icon: Icons.link_rounded,
                            size: 40,
                            iconSize: 19,
                            tooltip: '生成分享链接',
                            onTap: tracks.isEmpty ? null : () => showSharePlaylistSheet(context, title: title, description: description, tracks: tracks),
                          ),
                          const SizedBox(width: 8),
                          PopupMenuButton<String>(
                          tooltip: '歌单操作',
                          color: AppColors.surface,
                          elevation: 8,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          onSelected: (v) => _onMenu(context, v, title, description, tracks, playlist),
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'share',
                              height: 40,
                              child: Row(children: [Icon(Icons.link_rounded, size: 18, color: AppColors.blue), SizedBox(width: 9), Text('生成分享链接…', style: TextStyle(fontSize: 14))]),
                            ),
                            if (playlist != null)
                              PopupMenuItem(
                                value: 'rename',
                                height: 40,
                                child: Row(children: [Icon(Icons.edit_outlined, size: 18, color: AppColors.sub), SizedBox(width: 9), Text('重命名', style: TextStyle(fontSize: 14))]),
                              ),
                            if (playlist != null)
                              PopupMenuItem(
                                value: 'delete',
                                height: 40,
                                child: Row(children: [Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFE5484D)), SizedBox(width: 9), Text('删除歌单', style: TextStyle(fontSize: 14, color: Color(0xFFE5484D)))]),
                              ),
                          ],
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(color: AppColors.surface, shape: BoxShape.circle, boxShadow: AppShadows.soft),
                            child: Icon(Icons.more_horiz_rounded, size: 20, color: AppColors.ink),
                          ),
                        ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 18),
                    // ------------------------------------------- Hero
                    _PlaylistHero(
                      title: title,
                      description: description,
                      isFavorites: isFavorites,
                      tracks: tracks,
                      total: total,
                      localCount: localCount,
                      onlineCount: onlineCount,
                      onUse: tracks.isEmpty ? null : usePlaylist,
                    ),
                    const SizedBox(height: 22),
                    if (tracks.isEmpty)
                      SoftCard(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: EmptyState(
                          compact: true,
                          icon: isFavorites ? Icons.favorite_border_rounded : Icons.queue_music_rounded,
                          title: isFavorites ? '还没有收藏的歌曲' : '这个歌单还是空的',
                          message: isFavorites ? '在任意歌曲上点击爱心，它就会出现在这里。' : '在曲库或搜索页点击歌曲右侧的「⋯」，就能把歌曲添加进来。',
                          action: SecondaryButton(
                            label: '去曲库看看',
                            icon: Icons.library_music_rounded,
                            height: 40,
                            onTap: () {
                              Navigator.of(context).maybePop();
                              widget.onExplore?.call();
                            },
                          ),
                        ),
                      )
                    else ...[
                      if (_selectionMode) ...[
                        const SizedBox(height: 8),
                        BatchFavoriteBar(
                          selectedCount: _selectedIds.length,
                          onCancel: () => setState(() {
                            _selectionMode = false;
                            _selectedIds.clear();
                          }),
                          onConfirm: () async {
                            await addSelectedToFavorites(context, tracks, _selectedIds);
                            if (!mounted) return;
                            setState(() {
                              _selectionMode = false;
                              _selectedIds.clear();
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                      ],
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                        child: Row(
                          children: [
                            Container(
                              width: 4,
                              height: 16,
                              decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(2)),
                            ),
                            const SizedBox(width: 9),
                            Text('歌曲列表', style: AppText.h3.copyWith(fontSize: 17)),
                            const Spacer(),
                            if (onlineCount > 0)
                              TagBadge(label: '$onlineCount 首在线', color: AppColors.purple, icon: Icons.cloud_outlined),
                            if (localCount > 0) ...[
                              const SizedBox(width: 6),
                              TagBadge(label: '$localCount 首本地', color: AppColors.green, icon: Icons.offline_pin_outlined),
                            ],
                          ],
                        ),
                      ),
                      TrackListCard(
                        tracks: tracks,
                        showIndex: true,
                        playlistId: isFavorites ? null : widget.playlistId,
                        selectionMode: _selectionMode,
                        selectedIds: _selectedIds,
                        onToggleSelection: _toggleSelection,
                        onToggleAllSelection: () => _toggleAll(tracks),
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistHero extends StatelessWidget {
  final String title;
  final String description;
  final bool isFavorites;
  final List<Track> tracks;
  final Duration total;
  final int localCount;
  final int onlineCount;
  final VoidCallback? onUse;

  const _PlaylistHero({
    required this.title,
    required this.description,
    required this.isFavorites,
    required this.tracks,
    required this.total,
    required this.localCount,
    required this.onlineCount,
    this.onUse,
  });

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF1C1B2A), Color(0xFF141520), Color(0xFF191627)]
              : const [Color(0xFFFFFFFF), Color(0xFFF8F7FC), Color(0xFFF2EFFA)],
        ),
        border: Border.all(color: dark ? Colors.white.withOpacity(0.07) : AppColors.line),
        boxShadow: AppShadows.floating,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -70,
            top: -80,
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [AppColors.accent.withOpacity(0.24), AppColors.accent.withOpacity(0.0)])),
            ),
          ),
          Positioned(
            left: -60,
            bottom: -120,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [AppColors.purple.withOpacity(0.16), AppColors.purple.withOpacity(0.0)])),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: LayoutBuilder(builder: (context, constraints) {
              final w = constraints.maxWidth;
              final compact = w < 640;
              // Scale the cover with the available width so it looks balanced
              // on both narrow phones and wide devices instead of leaving a
              // fixed-size cover stranded with empty space on the right.
              final coverSize = compact
                  ? (w * 0.66).clamp(176.0, 280.0)
                  : (w * 0.30).clamp(180.0, 264.0);
              final cover = PlaylistCover(
                tracks: tracks,
                size: coverSize,
                radius: 26,
                isFavorites: isFavorites,
                seedName: title,
              );

              final coverText = dark ? Colors.white : AppColors.ink;
              final info = Column(
                crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: isFavorites ? AppColors.accentSoft : AppColors.purpleSoft,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(isFavorites ? Icons.favorite_rounded : Icons.auto_awesome_rounded, size: 12, color: isFavorites ? AppColors.accentDeep : AppColors.purple),
                        const SizedBox(width: 5),
                        Text(
                          isFavorites ? '收藏歌单' : '自建歌单',
                          style: AppText.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: isFavorites ? AppColors.accentDeep : AppColors.purple),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: Text(
                      title,
                      textAlign: compact ? TextAlign.center : TextAlign.start,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.h1.copyWith(fontSize: compact ? 26 : 32, letterSpacing: -0.8, color: coverText),
                    ),
                  ),
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: Text(
                        description,
                        textAlign: compact ? TextAlign.center : TextAlign.start,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyMuted.copyWith(fontSize: 14, height: 1.5, color: dark ? Colors.white.withOpacity(0.68) : AppColors.sub),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: compact ? WrapAlignment.center : WrapAlignment.start,
                    children: [
                      _MetaChip(icon: Icons.music_note_rounded, label: '${tracks.length} 首歌曲'),
                      _MetaChip(icon: Icons.schedule_rounded, label: formatDurationLong(total)),
                      if (onlineCount > 0) _MetaChip(icon: Icons.cloud_outlined, label: '$onlineCount 首在线'),
                      if (localCount > 0) _MetaChip(icon: Icons.offline_pin_outlined, label: '$localCount 首本地'),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: PrimaryButton(
                      label: '使用此歌单',
                      icon: Icons.playlist_play_rounded,
                      height: 46,
                      expanded: true,
                      onTap: onUse,
                    ),
                  ),
                ],
              );

              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    cover,
                    const SizedBox(height: 20),
                    SizedBox(width: double.infinity, child: info),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  cover,
                  SizedBox(width: (w * 0.05).clamp(20.0, 36.0)),
                  Expanded(child: info),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _MetaChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: dark ? Colors.white.withOpacity(0.08) : Colors.white.withOpacity(0.78),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dark ? Colors.white.withOpacity(0.08) : AppColors.lineSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.sub),
          const SizedBox(width: 5),
          Text(label, style: AppText.caption.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600, color: dark ? Colors.white.withOpacity(0.78) : AppColors.inkSoft)),
        ],
      ),
    );
  }
}
