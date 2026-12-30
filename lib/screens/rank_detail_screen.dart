import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../services/stats_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/track_actions.dart';

/// 听歌排行榜详情页：歌曲排行 / 歌手排行 / 专辑排行。
/// 展示基于本地播放数据生成的全时段排行，点击条目可播放，右侧菜单可操作歌曲。
class RankDetailScreen extends StatefulWidget {
  const RankDetailScreen({super.key});

  @override
  State<RankDetailScreen> createState() => _RankDetailScreenState();
}

class _RankDetailScreenState extends State<RankDetailScreen> {
  int _tab = 0;

  static const _tabs = ['歌曲排行', '歌手排行', '专辑排行'];

  @override
  Widget build(BuildContext context) {
    final stats = context.watch<ListeningStatsController>();
    final library = context.watch<LibraryController>();
    final player = context.read<PlayerController>();
    final data = stats.leaderboardAllTime();
    final padding = pagePadding(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconCircleButton(
                      icon: Icons.arrow_back_rounded,
                      size: 42,
                      tooltip: '返回',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('听歌排行榜', style: AppText.h2.copyWith(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                          const SizedBox(height: 2),
                          Text('基于本地播放数据生成', style: AppText.caption.copyWith(fontSize: 12)),
                        ],
                      ),
                    ),
                    IconCircleButton(
                      icon: Icons.refresh_rounded,
                      size: 42,
                      tooltip: '刷新',
                      onTap: () {
                        setState(() {});
                        showLuneSnack(context, '排行榜数据已刷新', icon: Icons.refresh_rounded);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _SummaryCard(data: data),
                const SizedBox(height: 16),
                _TabBar(
                  tabs: _tabs,
                  selected: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
                const SizedBox(height: 14),
                if (_tab == 0)
                  _buildTrackList(context, data, library, player)
                else if (_tab == 1)
                  _buildArtistList(context, data, library, player)
                else
                  _buildAlbumList(context, data, library, player),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyHint(String text) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      radius: 20,
      child: Row(
        children: [
          Icon(Icons.bar_chart_rounded, size: 22, color: AppColors.faint),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: AppText.caption.copyWith(fontSize: 12.5, height: 1.45))),
        ],
      ),
    );
  }

  Widget _buildTrackList(BuildContext context, LeaderboardData data, LibraryController library, PlayerController player) {
    if (data.tracks.isEmpty) return _emptyHint('还没有歌曲播放记录，播放几首歌后就会出现在这里。');
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      radius: 22,
      child: Column(
        children: [
          for (var i = 0; i < data.tracks.length; i++)
            _RankRow(
              rank: i + 1,
              cover: _coverForTrack(library, data.tracks[i]),
              title: data.tracks[i].title,
              subtitle: data.tracks[i].artist,
              plays: data.tracks[i].plays,
              onTap: () {
                final t = _findTrack(library, data.tracks[i], player);
                if (t != null) {
                  player.playTrackKeepQueue(t);
                } else {
                  showLuneSnack(context, '这首歌曲目前不在本地曲库中', error: true);
                }
              },
              onMore: () {
                final t = _findTrack(library, data.tracks[i], player);
                if (t != null) {
                  showTrackActions(context, t);
                } else {
                  showLuneSnack(context, '这首歌曲目前不在本地曲库中');
                }
              },
            ),
        ],
      ),
    );
  }

  Widget _buildArtistList(BuildContext context, LeaderboardData data, LibraryController library, PlayerController player) {
    if (data.artists.isEmpty) return _emptyHint('还没有歌手排行数据，多听几首歌再来看看吧。');
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      radius: 22,
      child: Column(
        children: [
          for (var i = 0; i < data.artists.length; i++)
            Builder(builder: (context) {
              final a = data.artists[i];
              final matches = _candidates(library, player).where((t) => t.displayArtist == a.name).toList();
              return _RankRow(
                rank: i + 1,
                cover: matches.isNotEmpty ? matches.first : null,
                placeholderIcon: Icons.person_rounded,
                title: a.name,
                subtitle: '${formatListeningTime(a.seconds)} · 共 ${matches.length} 首歌曲',
                plays: a.plays,
                onTap: () {
                  if (matches.isEmpty) {
                    showLuneSnack(context, '曲库里暂时没有「${a.name}」的歌曲', error: true);
                    return;
                  }
                  player.playQueue(matches);
                },
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAlbumList(BuildContext context, LeaderboardData data, LibraryController library, PlayerController player) {
    if (data.albums.isEmpty) return _emptyHint('还没有专辑排行数据，多听几首歌再来看看吧。');
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      radius: 22,
      child: Column(
        children: [
          for (var i = 0; i < data.albums.length; i++)
            Builder(builder: (context) {
              final al = data.albums[i];
              final matches = _candidates(library, player)
                  .where((t) => t.displayAlbum == al.name && t.displayArtist == al.artist)
                  .toList();
              return _RankRow(
                rank: i + 1,
                cover: matches.isNotEmpty ? matches.first : null,
                placeholderIcon: Icons.album_rounded,
                title: al.name,
                subtitle: al.artist.isEmpty ? formatListeningTime(al.seconds) : '${al.artist} · ${formatListeningTime(al.seconds)}',
                plays: al.plays,
                onTap: () {
                  if (matches.isEmpty) {
                    showLuneSnack(context, '曲库里暂时没有「${al.name}」的歌曲', error: true);
                    return;
                  }
                  player.playQueue(matches);
                },
              );
            }),
        ],
      ),
    );
  }

  Track? _findTrack(LibraryController library, StatsTrack t, [PlayerController? player]) {
    if (t.trackId.isNotEmpty) {
      final byId = library.trackById(t.trackId);
      if (byId != null) return byId;
      final inQueue = player?.queue.where((q) => q.id == t.trackId).toList() ?? const <Track>[];
      if (inQueue.isNotEmpty) return inQueue.first;
    }
    for (final track in library.localTracks) {
      if (track.title == t.title && track.displayArtist == t.artist) return track;
    }
    final queued = player?.queue.where((q) => q.title == t.title && q.displayArtist == t.artist).toList() ?? const <Track>[];
    return queued.isEmpty ? null : queued.first;
  }

  List<Track> _candidates(LibraryController library, PlayerController player) {
    final seen = <String>{};
    final list = <Track>[];
    for (final t in [...library.localTracks, ...player.queue]) {
      if (seen.add(t.id)) list.add(t);
    }
    return list;
  }

  Track? _coverForTrack(LibraryController library, StatsTrack t) => _findTrack(library, t);
}

class _SummaryCard extends StatelessWidget {
  final LeaderboardData data;
  const _SummaryCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    final titleColor = dark ? Colors.white : const Color(0xFF221A44);
    final subColor = dark ? Colors.white.withOpacity(0.74) : const Color(0xFF5B4F86);
    final hours = data.totalSeconds <= 0 ? 0 : (data.totalSeconds / 3600).round();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [Color.lerp(AppColors.accentDeep, const Color(0xFF161326), 0.42)!, const Color(0xFF17142A)]
              : [Color.lerp(AppColors.accent, Colors.white, 0.55)!, Color.lerp(AppColors.accentWarm, Colors.white, 0.30)!],
        ),
        border: Border.all(color: dark ? AppColors.accent.withOpacity(0.26) : Colors.white.withOpacity(0.7)),
        boxShadow: [
          BoxShadow(
            color: AppColors.accent.withOpacity(dark ? 0.24 : 0.20),
            blurRadius: 24,
            spreadRadius: -6,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dark ? Colors.white.withOpacity(0.10) : Colors.white.withOpacity(0.55),
              border: Border.all(color: dark ? Colors.white.withOpacity(0.18) : Colors.white.withOpacity(0.8)),
            ),
            child: Icon(Icons.emoji_events_rounded, size: 34, color: dark ? AppColors.accentWarm : const Color(0xFF8A6BE8)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('我的听歌排行', style: AppText.h2.copyWith(fontSize: 19, fontWeight: FontWeight.w800, color: titleColor)),
                const SizedBox(height: 5),
                Text(
                  '总播放 ${data.totalPlays} 次 · 约 $hours 小时',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: subColor),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 24, color: subColor),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  final List<String> tabs;
  final int selected;
  final ValueChanged<int> onChanged;
  const _TabBar({required this.tabs, required this.selected, required this.onChanged});

  static const _icons = [Icons.bar_chart_rounded, Icons.mic_none_rounded, Icons.album_rounded];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
        boxShadow: AppShadows.soft,
      ),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  decoration: BoxDecoration(
                    gradient: i == selected ? AppColors.brandGradient : null,
                    borderRadius: BorderRadius.circular(15),
                    boxShadow: i == selected
                        ? [BoxShadow(color: AppColors.accent.withOpacity(0.28), blurRadius: 12, offset: const Offset(0, 4))]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(_icons[i], size: 15, color: i == selected ? Colors.white : AppColors.sub),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          tabs[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: i == selected ? FontWeight.w800 : FontWeight.w600,
                            color: i == selected ? Colors.white : AppColors.inkSoft,
                          ),
                        ),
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

class _RankRow extends StatelessWidget {
  final int rank;
  final Track? cover;
  final IconData placeholderIcon;
  final String title;
  final String subtitle;
  final int plays;
  final VoidCallback onTap;
  final VoidCallback? onMore;
  const _RankRow({
    required this.rank,
    required this.cover,
    this.placeholderIcon = Icons.music_note_rounded,
    required this.title,
    required this.subtitle,
    required this.plays,
    required this.onTap,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            SizedBox(width: 32, child: _RankBadge(rank: rank)),
            const SizedBox(width: 4),
            if (cover != null)
              CoverArt(track: cover!, size: 48, radius: 13)
            else
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(placeholderIcon, size: 22, color: AppColors.accentDeep),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5)),
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text('$plays 次', style: AppText.caption.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.sub)),
            SizedBox(
              width: 34,
              height: 34,
              child: onMore == null
                  ? null
                  : IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 19,
                      color: AppColors.sub,
                      tooltip: '更多操作',
                      icon: const Icon(Icons.more_vert_rounded),
                      onPressed: onMore,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankBadge extends StatelessWidget {
  final int rank;
  const _RankBadge({required this.rank});

  @override
  Widget build(BuildContext context) {
    if (rank <= 3) {
      final colors = [const Color(0xFFF0B33C), const Color(0xFF9FAABC), const Color(0xFFC9884E)];
      return Icon(
        rank == 1 ? Icons.emoji_events_rounded : Icons.workspace_premium_rounded,
        size: 24,
        color: colors[rank - 1],
      );
    }
    return Center(
      child: Text(
        '$rank',
        style: AppText.caption.copyWith(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.sub),
      ),
    );
  }
}
