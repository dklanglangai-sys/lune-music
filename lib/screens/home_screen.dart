import 'dart:async';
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
import '../widgets/collection_sheets.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/lune_logo.dart';
import '../widgets/recommend_cards.dart';
import 'now_playing_screen.dart';
import 'recent_plays_screen.dart';
import 'remote_playlist_screen.dart';

class HomeScreen extends StatelessWidget {
  final ValueChanged<int> onNavigate;
  final ValueChanged<String> onOpenPlaylist;
  final VoidCallback onOpenDiscover;
  final VoidCallback onOpenSources;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenPlaylists;

  const HomeScreen({
    super.key,
    required this.onNavigate,
    required this.onOpenPlaylist,
    required this.onOpenDiscover,
    required this.onOpenSources,
    required this.onOpenLibrary,
    required this.onOpenPlaylists,
  });

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    // Only read the player; the hero carousel subscribes to just the few
    // playback fields it needs so position ticks no longer rebuild the page.
    final player = context.read<PlayerController>();
    final stats = context.watch<ListeningStatsController>();
    final today = stats.summary(StatsPeriod.day);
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
                  const LuneLogo(size: 34, radius: 11, shadow: true),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Lune',
                      style: AppText.h2.copyWith(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                    ),
                  ),
                  IconCircleButton(
                    icon: Icons.search_rounded,
                    size: 40,
                    tooltip: '搜索',
                    onTap: () => onNavigate(1),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                '你好，音乐爱好者 👋',
                style: AppText.h1.copyWith(fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -0.5),
              ),
              const SizedBox(height: 5),
              Text('在音乐中，遇见更好的自己', style: AppText.bodyMuted.copyWith(fontSize: 13)),
              const SizedBox(height: 14),
              _HeroCarousel(
                library: library,
                player: player,
                onOpenPlayer: () => openNowPlaying(context),
                onExplore: onOpenLibrary,
              ),
              const SizedBox(height: 16),
              _StatsRow(
                items: [
                  _StatItem(icon: Icons.music_note_rounded, color: AppColors.accent, value: '${library.localCount}', label: '本地歌曲', onTap: onOpenLibrary),
                  _StatItem(icon: Icons.queue_music_rounded, color: AppColors.accent, value: '${library.playlists.length + 1}', label: '歌单', onTap: onOpenPlaylists),
                  _StatItem(icon: Icons.album_outlined, color: AppColors.accent, value: '${library.albumCount}', label: '专辑', onTap: onOpenLibrary),
                  _StatItem(
                    icon: Icons.schedule_rounded,
                    color: AppColors.accent,
                    value: todayListenLabel(today.totalSeconds),
                    label: '今日播放',
                    onTap: () => onNavigate(2),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              _RecentlyPlayedSection(stats: stats, onNavigate: onNavigate),
              const SizedBox(height: 24),
              _PlaylistsSection(library: library, onOpenPlaylist: onOpenPlaylist, onSeeAll: onOpenPlaylists),
              const SizedBox(height: 24),
              _RecommendPreview(onOpenDiscover: onOpenDiscover, onOpenSources: onOpenSources),
              const SizedBox(height: 24),
              _RecentSection(library: library, onExplore: onOpenLibrary),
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

/// Compact label for today's listening duration, e.g. `128h` / `45m`.
String todayListenLabel(int seconds) {
  if (seconds <= 0) return '0m';
  if (seconds < 3600) return '${(seconds / 60).ceil()}m';
  final hours = seconds / 3600;
  if (hours >= 10) return '${hours.round()}h';
  return '${hours.toStringAsFixed(1)}h';
}

/// Section title with the brand accent bar used across the home page.
class _HomeSection extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _HomeSection({required this.title, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 16,
            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 8),
          Text(title, style: AppText.h2.copyWith(fontSize: 17.5, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
          const Spacer(),
          if (actionLabel != null && onAction != null)
            ScaleTap(
              onTap: onAction,
              pressedScale: 0.96,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      actionLabel!,
                      style: AppText.caption.copyWith(fontSize: 12.5, color: AppColors.sub, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 1),
                    Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.sub),
                  ],
                ),
              ),
            ),
        ],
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
          _HomeSection(title: '热门推荐', actionLabel: '探索更多', onAction: widget.onOpenDiscover),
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
        _HomeSection(title: '热门推荐', actionLabel: '探索更多', onAction: widget.onOpenDiscover),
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

class _HeroCarousel extends StatefulWidget {
  final LibraryController library;
  final PlayerController player;
  final VoidCallback onOpenPlayer;
  final VoidCallback onExplore;
  const _HeroCarousel({required this.library, required this.player, required this.onOpenPlayer, required this.onExplore});

  @override
  State<_HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<_HeroCarousel> {
  final PageController _pageController = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  List<Track> _slides(BuildContext context) {
    final list = <Track>[];
    final current = context.select<PlayerController, Track?>((p) => p.current);
    if (current != null) list.add(current);
    for (final t in widget.library.sortedLocal(LibrarySort.recent)) {
      if (list.length >= 6) break;
      if (list.any((e) => e.id == t.id)) continue;
      list.add(t);
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    // Subscribe to the fields that affect the hero only, so per-second
    // position updates from the player never rebuild the whole carousel.
    final playback = context.select<PlayerController, ({String? id, bool playing, bool loading})>(
      (p) => (id: p.current?.id, playing: p.isPlaying, loading: p.isLoading),
    );
    final slides = _slides(context);
    if (slides.isEmpty) return _EmptyHero(onExplore: widget.onExplore);
    final active = _index.clamp(0, slides.length - 1);
    return Column(
      children: [
        SizedBox(
          height: 168,
          child: PageView.builder(
            controller: _pageController,
            itemCount: slides.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) {
              final track = slides[i];
              final isCurrent = playback.id == track.id;
              return _HeroSlide(
                track: track,
                isCurrent: isCurrent,
                playing: isCurrent && playback.playing,
                loading: isCurrent && playback.loading,
                onPlay: () {
                  if (isCurrent) {
                    widget.onOpenPlayer();
                  } else {
                    widget.player.playTrackKeepQueue(track);
                  }
                },
              );
            },
          ),
        ),
        if (slides.length > 1) ...[
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < slides.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == active ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == active ? AppColors.accent : AppColors.fillStrong,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _HeroSlide extends StatelessWidget {
  final Track track;
  final bool isCurrent;
  final bool playing;
  final bool loading;
  final VoidCallback onPlay;
  const _HeroSlide({
    required this.track,
    required this.isCurrent,
    required this.playing,
    required this.loading,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onPlay,
      pressedScale: 0.992,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FittedBox(
              fit: BoxFit.cover,
              child: CoverArt(track: track, size: 320, radius: 0, showTitle: false),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Color(0xE6080A16), Color(0xA6080A16), Color(0x26080A16)],
                  stops: [0.0, 0.55, 1.0],
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x59080A16), Color(0x00080A16), Color(0x73080A16)],
                  stops: [0.0, 0.42, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.graphic_eq_rounded, size: 20, color: Color(0xFFD6C9FF)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${track.displayArtist} · ${track.displayAlbum}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.76),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              bottom: 14,
              child: Row(
                children: [
                  ScaleTap(
                    onTap: onPlay,
                    pressedScale: 0.9,
                    child: Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.24), blurRadius: 14, offset: const Offset(0, 6))],
                      ),
                      child: Icon(
                        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        size: 26,
                        color: const Color(0xFF6B4FD8),
                      ),
                    ),
                  ),
                  if (loading) ...[
                    const SizedBox(width: 12),
                    const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyHero extends StatelessWidget {
  final VoidCallback onExplore;
  const _EmptyHero({required this.onExplore});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF211C3B), Color(0xFF151426), Color(0xFF0E0F18)],
        ),
        boxShadow: AppShadows.floating,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: -60,
            child: Container(
              width: 210,
              height: 210,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [AppColors.accent.withOpacity(0.30), AppColors.accent.withOpacity(0.0)]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.graphic_eq_rounded, size: 20, color: Color(0xFFD6C9FF)),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Lune · 你的音乐空间',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white.withOpacity(0.9)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('让音乐，回到\n最纯粹的样子', style: AppText.hero.copyWith(color: Colors.white, fontSize: 24, height: 1.2)),
                const SizedBox(height: 8),
                Text(
                  '导入本地曲库或启用数据源，开始你的聆听。',
                  style: TextStyle(fontSize: 12.5, height: 1.5, color: Colors.white.withOpacity(0.66), fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 14),
                PrimaryButton(label: '导入音乐', icon: Icons.add_rounded, height: 42, onTap: onExplore),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentlyPlayedSection extends StatelessWidget {
  final ListeningStatsController stats;
  final ValueChanged<int> onNavigate;
  const _RecentlyPlayedSection({required this.stats, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final plays = stats.recentPlays;
    if (plays.isEmpty) return const SizedBox.shrink();
    final player = context.read<PlayerController>();
    // Recent plays are stored per day; the home strip shows each song once.
    final seen = <String>{};
    final visible = <RecentPlay>[];
    for (final p in plays) {
      if (!seen.add(p.track.id)) continue;
      visible.add(p);
      if (visible.length >= 10) break;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HomeSection(
          title: '最近播放',
          actionLabel: '更多',
          onAction: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecentPlaysScreen())),
        ),
        SizedBox(
          height: 124,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: visible.length,
            separatorBuilder: (_, __) => const SizedBox(width: 13),
            itemBuilder: (context, index) {
              final t = visible[index].track;
              return SizedBox(
                width: 80,
                child: ScaleTap(
                  onTap: () {
                    unawaited(player.playTrackKeepQueue(t, ignoreBlacklist: true));
                    openNowPlaying(context);
                  },
                  pressedScale: 0.96,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CoverArt(track: t, size: 80, radius: 16, shadow: true),
                      const SizedBox(height: 8),
                      Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.2),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        t.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(fontSize: 10.5, height: 1.2),
                      ),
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
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.line.withOpacity(0.8)),
        boxShadow: AppShadows.soft,
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Container(width: 1, height: 38, color: AppColors.line),
            Expanded(
              child: ScaleTap(
                onTap: items[i].onTap,
                pressedScale: 0.96,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(items[i].icon, size: 21, color: items[i].color),
                      const SizedBox(height: 7),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          items[i].value,
                          maxLines: 1,
                          style: AppText.h2.copyWith(fontSize: 20, height: 1.05, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        items[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(fontSize: 10.5, fontWeight: FontWeight.w500, color: AppColors.sub),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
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
        const _HomeSection(title: '最近添加'),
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
    const size = 148.0;
    return SizedBox(
      width: size,
      child: ScaleTap(
        onTap: () => player.playTrackKeepQueue(track),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoverArt(track: track, size: size, radius: 20, shadow: true),
            const SizedBox(height: 10),
            Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5)),
            const SizedBox(height: 2),
            Text(track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5)),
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

  static const _lightGradients = [
    [Color(0xFFFCE0EF), Color(0xFFFDF1F8)],
    [Color(0xFFDCE9FB), Color(0xFFEEF5FE)],
    [Color(0xFFEAE3FF), Color(0xFFF5F1FF)],
    [Color(0xFFD9F3EC), Color(0xFFEFFBF7)],
    [Color(0xFFFFE9D8), Color(0xFFFFF6EE)],
  ];
  static const _darkGradients = [
    [Color(0xFF38202E), Color(0xFF201923)],
    [Color(0xFF1C2B42), Color(0xFF151A26)],
    [Color(0xFF2A2347), Color(0xFF191727)],
    [Color(0xFF173230), Color(0xFF121F20)],
    [Color(0xFF33281C), Color(0xFF211B15)],
  ];
  static const _lightIconColors = [
    Color(0xFFF2558F),
    Color(0xFF3F86EC),
    Color(0xFF8B6CF0),
    Color(0xFF2FA98F),
    Color(0xFFE08A3C),
  ];

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    final gradients = dark ? _darkGradients : _lightGradients;
    final items = <Widget>[
      _PlaylistPillCard(
        name: '我喜欢的音乐',
        count: library.favoriteTracks.length,
        icon: Icons.favorite_rounded,
        colors: gradients[0],
        iconColor: _lightIconColors[0],
        onTap: () => onOpenPlaylist('favorites'),
      ),
      for (var i = 0; i < library.playlists.length; i++)
        _PlaylistPillCard(
          name: library.playlists[i].name,
          count: library.playlists[i].trackIds.length,
          icon: Icons.library_music_rounded,
          colors: gradients[(i + 1) % gradients.length],
          iconColor: _lightIconColors[(i + 1) % _lightIconColors.length],
          onTap: () => onOpenPlaylist(library.playlists[i].id),
        ),
      _PlaylistPillCard(
        name: '新建歌单',
        count: null,
        icon: Icons.add_rounded,
        colors: dark ? const [Color(0xFF1A1D2A), Color(0xFF151822)] : const [Color(0xFFF0F0F6), Color(0xFFF8F8FD)],
        iconColor: AppColors.accent,
        onTap: () => createPlaylistFlow(context),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HomeSection(title: '我的歌单', actionLabel: '更多', onAction: onSeeAll),
        LayoutBuilder(builder: (context, constraints) {
          final cols = constraints.maxWidth >= 720 ? 4 : (constraints.maxWidth >= 520 ? 3 : 2);
          const spacing = 12.0;
          final width = (constraints.maxWidth - spacing * (cols - 1)) / cols;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (final item in items) SizedBox(width: width, child: item),
            ],
          );
        }),
      ],
    );
  }
}

class _PlaylistPillCard extends StatelessWidget {
  final String name;
  final int? count;
  final IconData icon;
  final List<Color> colors;
  final Color iconColor;
  final VoidCallback onTap;

  const _PlaylistPillCard({
    required this.name,
    required this.count,
    required this.icon,
    required this.colors,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    final fg = dark ? AppColors.ink : const Color(0xFF1E2030);
    final muted = dark ? AppColors.sub : const Color(0xFF7A7D90);
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.97,
      child: Container(
        height: 72,
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: dark ? Colors.white.withOpacity(0.06) : Colors.white.withOpacity(0.85)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: dark ? Colors.white.withOpacity(0.08) : Colors.white.withOpacity(0.72),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 22, color: iconColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: fg, height: 1.2)),
                  if (count != null) ...[
                    const SizedBox(height: 3),
                    Text('$count 首', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: muted, height: 1.2)),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: dark ? AppColors.sub : const Color(0xFF8B8FA6)),
          ],
        ),
      ),
    );
  }
}
