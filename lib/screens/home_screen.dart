import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/recommend.dart';
import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../services/recommend_controller.dart';
import '../services/stats_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/collection_sheets.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/recommend_cards.dart';
import 'now_playing_screen.dart';
import 'remote_playlist_screen.dart';

class HomeScreen extends StatelessWidget {
  final ValueChanged<int> onNavigate;
  final VoidCallback onOpenSettings;
  final ValueChanged<String> onOpenPlaylist;
  final VoidCallback onOpenDiscover;
  final VoidCallback onOpenSources;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenPlaylists;

  const HomeScreen({
    super.key,
    required this.onNavigate,
    required this.onOpenSettings,
    required this.onOpenPlaylist,
    required this.onOpenDiscover,
    required this.onOpenSources,
    required this.onOpenLibrary,
    required this.onOpenPlaylists,
  });

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final player = context.watch<PlayerController>();
    final stats = context.watch<ListeningStatsController>();
    final todayPlays = stats.summary(StatsPeriod.day).plays;
    final now = DateTime.now();
    final padding = pagePadding(context);

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(dragDevices: const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      }),
      child: SingleChildScrollView(
        padding: padding,
        child: PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${now.month} 月 ${now.day} 日 · ${weekdayCn(now)}',
                          style: AppText.label.copyWith(color: AppColors.accent, letterSpacing: 0.8),
                        ),
                        const SizedBox(height: 6),
                        Text('${greetingForNow()}，${player.current != null ? '继续听首歌吧' : '想听点什么？'}', style: AppText.h1),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconCircleButton(
                    icon: Icons.settings_outlined,
                    size: 42,
                    tooltip: '设置',
                    onTap: onOpenSettings,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _HeroCard(
                library: library,
                player: player,
                onOpenPlayer: () => openNowPlaying(context),
                onExplore: onOpenLibrary,
              ),
              const SizedBox(height: 18),
              _StatsRow(
                items: [
                  _StatItem(icon: Icons.library_music_rounded, color: AppColors.accent, value: '${library.localCount}', label: '本地歌曲', onTap: onOpenLibrary),
                  _StatItem(icon: Icons.queue_music_rounded, color: AppColors.purple, value: '${library.playlists.length + 1}', label: '歌单', onTap: onOpenPlaylists),
                  _StatItem(icon: Icons.album_rounded, color: AppColors.blue, value: '${library.albumCount}', label: '专辑', onTap: onOpenLibrary),
                  _StatItem(
                    icon: Icons.insights_rounded,
                    color: AppColors.green,
                    value: '$todayPlays',
                    label: '今日播放',
                    onTap: () => onNavigate(2),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              _RecommendPreview(onOpenDiscover: onOpenDiscover, onOpenSources: onOpenSources),
              const SizedBox(height: 26),
              _RecentSection(library: library, onExplore: onOpenLibrary),
              const SizedBox(height: 26),
              _PlaylistsSection(library: library, onOpenPlaylist: onOpenPlaylist, onSeeAll: onOpenPlaylists),
              const SizedBox(height: 28),
              Center(
                child: Text(
                  'Lune · 本地优先，安静地播放',
                  style: AppText.caption.copyWith(color: AppColors.faint, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecommendPreview extends StatefulWidget {
  final VoidCallback onOpenDiscover;
  final VoidCallback onOpenSources;
  const _RecommendPreview({required this.onOpenDiscover, required this.onOpenSources});

  @override
  State<_RecommendPreview> createState() => _RecommendPreviewState();
}

class _RecommendPreviewState extends State<_RecommendPreview> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<RecommendController>().ensureLoaded();
    });
  }

  @override
  Widget build(BuildContext context) {
    final rec = context.watch<RecommendController>();
    if (rec.isStale && !rec.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) rec.ensureLoaded();
      });
    }
    if (!rec.hasRecommendSources) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: '热门推荐', subtitle: 'MusicFree 数据源的推荐歌单与实时榜单', actionLabel: '探索更多', onAction: widget.onOpenDiscover),
          SoftCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(14)),
                  child: Icon(Icons.local_fire_department_rounded, size: 22, color: AppColors.accentWarm),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('导入 MusicFree 数据源，解锁热门推荐', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text('带推荐能力的 MusicFree 数据源会提供推荐歌单与热门榜单，导入并启用后自动展示在这里。', style: AppText.caption.copyWith(height: 1.45)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SecondaryButton(label: '导入数据源', icon: Icons.hub_rounded, height: 36, onTap: widget.onOpenSources),
              ],
            ),
          ),
        ],
      );
    }
    final hotItems = <RecommendPlaylist>[];
    for (final g in rec.topGroups) {
      hotItems.addAll(g.items);
    }
    final items = <RecommendPlaylist>[...hotItems.take(6), ...rec.playlists.where((p) => !hotItems.contains(p))];
    final showLoading = rec.isLoading && items.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '热门推荐',
          subtitle: items.isEmpty ? '来自已启用的 MusicFree 音源' : '实时榜单与编辑推荐 · 自动使用当前可用音源',
          actionLabel: '探索更多',
          onAction: widget.onOpenDiscover,
        ),
        if (showLoading)
          SizedBox(
            height: 206,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: 4,
              separatorBuilder: (_, __) => const SizedBox(width: 13),
              itemBuilder: (_, __) => const RecommendCardSkeleton(width: 136),
            ),
          )
        else if (items.isEmpty)
          SoftCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: AppColors.warningSoft, borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.cloud_off_rounded, size: 20, color: AppColors.amber),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('暂时没有拿到推荐内容', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                        rec.errors.isNotEmpty ? '${rec.errors.first.scope}：${rec.errors.first.message}' : '音源没有返回推荐数据，可能受上游接口影响，不会自动重试。',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(height: 1.4),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SecondaryButton(label: '重试', icon: Icons.refresh_rounded, height: 36, onTap: rec.isLoading ? null : () => rec.refresh()),
              ],
            ),
          )
        else ...[
          if (rec.isLoading) Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2.5, color: AppColors.accent, backgroundColor: AppColors.fill)),
          SizedBox(
            height: 206,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: items.take(10).length,
              separatorBuilder: (_, __) => const SizedBox(width: 13),
              itemBuilder: (context, i) {
                final item = items.take(10).elementAt(i);
                return RecommendCard(
                  item: item,
                  width: 136,
                  showSource: true,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RemotePlaylistScreen(item: item))),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _HeroCard extends StatelessWidget {
  final LibraryController library;
  final PlayerController player;
  final VoidCallback onOpenPlayer;
  final VoidCallback onExplore;

  const _HeroCard({required this.library, required this.player, required this.onOpenPlayer, required this.onExplore});

  List<Track> get _featured {
    for (final pl in library.playlists) {
      if (pl.name == '夜晚漫游') {
        final tracks = library.playlistTracks(pl.id);
        if (tracks.isNotEmpty) return tracks;
      }
    }
    return library.sortedLocal(LibrarySort.recent);
  }

  @override
  Widget build(BuildContext context) {
    final current = player.current;
    final featured = _featured;
    final hasCurrent = current != null;

    void playFeatured() {
      if (featured.isEmpty) {
        onExplore();
        return;
      }
      player.playQueue(featured, startIndex: 0);
    }

    final textBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.18)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(hasCurrent ? Icons.graphic_eq_rounded : Icons.auto_awesome_rounded, size: 13, color: Colors.white.withOpacity(0.92)),
              const SizedBox(width: 6),
              Text(
                hasCurrent ? '继续聆听' : 'LUNE · 今日精选',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white.withOpacity(0.92), letterSpacing: 0.6),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          hasCurrent ? current.title : '让音乐，回到\n最纯粹的样子',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppText.hero.copyWith(color: Colors.white, fontSize: 30, height: 1.16),
        ),
        const SizedBox(height: 9),
        Text(
          hasCurrent
              ? '${current.displayArtist} · ${current.displayAlbum}'
              : '你的本地曲库，加上开放的数据源。\n离线可听，也能探索更多。',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, height: 1.5, color: Colors.white.withOpacity(0.72), fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (hasCurrent)
              PrimaryButton(
                label: player.isPlaying ? '打开播放器' : '继续播放',
                icon: Icons.play_arrow_rounded,
                height: 42,
                onTap: onOpenPlayer,
              )
            else
              PrimaryButton(
                label: featured.isEmpty ? '导入音乐' : '播放精选',
                icon: featured.isEmpty ? Icons.add_rounded : Icons.play_arrow_rounded,
                height: 42,
                onTap: featured.isEmpty ? onExplore : () => playFeatured(),
              ),
          ],
        ),
      ],
    );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(AppColors.accentDeep, const Color(0xFF1C1B26), 0.62)!, const Color(0xFF15141C)],
        ),
        boxShadow: AppShadows.floating,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -70,
            top: -90,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [AppColors.accent.withOpacity(0.55), AppColors.accent.withOpacity(0.0)]),
              ),
            ),
          ),
          Positioned(
            left: 120,
            bottom: -150,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [AppColors.purple.withOpacity(0.35), AppColors.purple.withOpacity(0.0)]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 20, 24),
            child: LayoutBuilder(builder: (context, constraints) {
              if (constraints.maxWidth < 640) {
                return textBlock;
              }
              final covers = library.sortedLocal(LibrarySort.recent).take(3).toList();
              return Row(
                children: [
                  Expanded(child: textBlock),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 250,
                    height: 190,
                    child: covers.isEmpty
                        ? null
                        : Stack(
                            alignment: Alignment.center,
                            children: [
                              if (covers.length > 2)
                                Positioned(
                                  right: 6,
                                  child: Transform.rotate(
                                    angle: 0.12,
                                    child: CoverArt(track: covers[2], size: 142, radius: 20, shadow: true),
                                  ),
                                ),
                              if (covers.length > 1)
                                Positioned(
                                  left: 12,
                                  child: Transform.rotate(
                                    angle: -0.11,
                                    child: CoverArt(track: covers[1], size: 142, radius: 20, shadow: true),
                                  ),
                                ),
                              Positioned(
                                child: CoverArt(track: covers[0], size: 152, radius: 22, shadow: true),
                              ),
                            ],
                          ),
                  ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _StatItem {
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  final VoidCallback onTap;
  const _StatItem({required this.icon, required this.color, required this.value, required this.label, required this.onTap});
}

class _StatsRow extends StatelessWidget {
  final List<_StatItem> items;
  const _StatsRow({required this.items});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 660 ? 4 : 2;
      final spacing = 12.0;
      final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: items
            .map((item) => SizedBox(
                  width: width,
                  child: ScaleTap(
                    onTap: item.onTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.line.withOpacity(0.7)),
                        boxShadow: AppShadows.soft,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(color: item.color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                            child: Icon(item.icon, size: 20, color: item.color),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(item.value, style: AppText.h2.copyWith(fontSize: 20, height: 1.1)),
                                const SizedBox(height: 2),
                                Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ))
            .toList(),
      );
    });
  }
}

class _RecentSection extends StatelessWidget {
  final LibraryController library;
  final VoidCallback onExplore;
  const _RecentSection({required this.library, required this.onExplore});

  @override
  Widget build(BuildContext context) {
    final recent = library.sortedLocal(LibrarySort.recent).take(10).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '最近添加', subtitle: '刚刚来到你曲库里的声音', padding: EdgeInsets.only(bottom: 12)),
        if (recent.isEmpty)
          SoftCard(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: EmptyState(
              compact: true,
              icon: Icons.library_music_outlined,
              title: '曲库还是空的',
              message: '导入几首喜欢的歌，或扫描设备里的音乐文件。',
              action: PrimaryButton(
                label: '去导入音乐',
                icon: Icons.add_rounded,
                height: 40,
                onTap: onExplore,
              ),
            ),
          )
        else
          SizedBox(
            height: 208,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: recent.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final t = recent[index];
                return _RecentCard(track: t);
              },
            ),
          ),
      ],
    );
  }
}

class _RecentCard extends StatelessWidget {
  final Track track;
  const _RecentCard({required this.track});

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    return SizedBox(
      width: 148,
      child: ScaleTap(
        onTap: () => player.playTrackKeepQueue(track),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                CoverArt(track: track, size: 148, radius: 20, shadow: true),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: ScaleTap(
                    onTap: () => player.playTrackKeepQueue(track),
                    pressedScale: 0.9,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Color(0x30000000), blurRadius: 10, offset: Offset(0, 3))],
                      ),
                      child: Icon(Icons.play_arrow_rounded, size: 21, color: AppColors.accent),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 2),
            Text(track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption),
          ],
        ),
      ),
    );
  }
}

class _PlaylistsSection extends StatelessWidget {
  final LibraryController library;
  final ValueChanged<String> onOpenPlaylist;
  final VoidCallback onSeeAll;
  const _PlaylistsSection({required this.library, required this.onOpenPlaylist, required this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: '你的歌单', subtitle: '为不同心情留一个位置', actionLabel: '查看全部', onAction: onSeeAll),
        SizedBox(
          height: 204,
          child: ListView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            children: [
              _PlaylistTile(
                name: '我喜欢的音乐',
                count: library.favoriteTracks.length,
                cover: PlaylistCover(tracks: library.favoriteTracks, size: 150, isFavorites: true),
                onTap: () => onOpenPlaylist('favorites'),
              ),
              ...library.playlists.map((pl) => Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: _PlaylistTile(
                      name: pl.name,
                      count: pl.trackIds.length,
                      cover: PlaylistCover(tracks: library.playlistTracks(pl.id), size: 150, seedName: pl.name),
                      onTap: () => onOpenPlaylist(pl.id),
                    ),
                  )),
              Padding(
                padding: const EdgeInsets.only(left: 14),
                child: SizedBox(
                  width: 150,
                  child: ScaleTap(
                    onTap: () => createPlaylistFlow(context),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 150,
                          height: 150,
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.line),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_rounded, size: 28, color: AppColors.sub),
                              SizedBox(height: 6),
                              Text('新建歌单', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.sub)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  final String name;
  final int count;
  final Widget cover;
  final VoidCallback onTap;
  const _PlaylistTile({required this.name, required this.count, required this.cover, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: ScaleTap(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cover,
            const SizedBox(height: 10),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 2),
            Text('$count 首歌曲', style: AppText.caption),
          ],
        ),
      ),
    );
  }
}
