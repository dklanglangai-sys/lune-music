import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/listen_together_controller.dart';
import '../services/online_controller.dart';
import '../services/player_controller.dart';
import '../services/settings_controller.dart';
import '../services/source_controller.dart';
import '../services/stats_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/lune_logo.dart';
import 'equalizer_screen.dart';
import 'listen_together_screen.dart';
import 'share_center_screen.dart';

class ProfileScreen extends StatefulWidget {
  final VoidCallback onOpenSources;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenPlaylists;
  const ProfileScreen({
    super.key,
    required this.onOpenSources,
    required this.onOpenSettings,
    this.onOpenLibrary,
    this.onOpenPlaylists,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  StatsPeriod _period = StatsPeriod.day;
  bool _expandRanking = false;
  bool _expandRecent = false;

  static const List<int> _sleepPresets = [15, 30, 45, 60, 90];

  void _openEqualizer() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EqualizerScreen()));
  }

  void _playTrack(Track track) {
    // Tapping a history / ranking entry plays that song only — never replaces
    // the user's current playback queue.
    context.read<PlayerController>().playTrackKeepQueue(track);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final sources = context.watch<SourceController>();
    final settings = context.watch<SettingsController>();
    final stats = context.watch<ListeningStatsController>();
    final player = context.watch<PlayerController>();
    final online = context.watch<OnlineController>();
    final together = context.watch<ListenTogetherController>();
    final padding = pagePadding(context);
    final summary = stats.summary(_period);

    return SingleChildScrollView(
      padding: padding,
      child: PageBody(
        maxWidth: 1080,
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
                      Text('我的', style: AppText.h1),
                      const SizedBox(height: 5),
                      Text('听歌统计、最近播放、定时关闭与音效设置，都在这里', style: AppText.bodyMuted),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                IconCircleButton(icon: Icons.settings_outlined, size: 42, tooltip: '设置', onTap: widget.onOpenSettings),
              ],
            ),
            const SizedBox(height: 18),
            _overviewCard(context, library, sources, stats),
            const SizedBox(height: 16),
            _statsCard(context, summary, stats, library),
            const SizedBox(height: 16),
            LayoutBuilder(builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 820;
              final recentCard = _recentCard(context, stats, player);
              final sleepCard = _sleepTimerCard(context, player);
              if (twoCol) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: recentCard),
                    const SizedBox(width: 16),
                    Expanded(flex: 5, child: sleepCard),
                  ],
                );
              }
              return Column(children: [sleepCard, const SizedBox(height: 16), recentCard]);
            }),
            const SizedBox(height: 16),
            _equalizerCard(context, settings, player),
            const SizedBox(height: 16),
            _onlineCard(context, online, together),
            const SizedBox(height: 16),
            _moreRow(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------- Overview

  Widget _overviewCard(BuildContext context, LibraryController library, SourceController sources, ListeningStatsController stats) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(AppColors.accentDeep, const Color(0xFF1B1A26), 0.58)!, const Color(0xFF15141C)],
        ),
        boxShadow: AppShadows.floating,
      ),
      child: Stack(
        children: [
          Positioned(
            right: -50,
            top: -70,
            child: Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [AppColors.accent.withOpacity(0.42), AppColors.accent.withOpacity(0.0)])),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const LuneLogo(size: 52, radius: 16, shadow: true),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Lune', style: AppText.h2.copyWith(color: Colors.white, fontSize: 20)),
                        const SizedBox(height: 3),
                        Text('本地优先 · 数据源开放 · 累计聆听 ${formatListeningTime(stats.totalSecondsAll)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.62), fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _overviewStat('${library.localCount}', '本地歌曲', () {
                    if (widget.onOpenLibrary != null) widget.onOpenLibrary!();
                  }),
                  _overviewStat('${library.playlists.length + 1}', '歌单', () {
                    if (widget.onOpenPlaylists != null) widget.onOpenPlaylists!();
                  }),
                  _overviewStat('${sources.enabledCount}', '已启用音源', widget.onOpenSources),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _overviewStat(String value, String label, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(color: Colors.white.withOpacity(0.08), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withOpacity(0.08))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800, height: 1.1)),
              const SizedBox(height: 3),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 11, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- Stats

  Widget _statsCard(BuildContext context, StatsSummary summary, ListeningStatsController stats, LibraryController library) {
    final ranked = summary.topTracks;
    final visible = _expandRanking ? ranked : ranked.take(5).toList();
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: AppColors.successSoft, borderRadius: BorderRadius.circular(11)),
                child: Icon(Icons.insights_rounded, size: 19, color: AppColors.green),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('听歌统计', style: AppText.h3.copyWith(fontSize: 16.5)),
                    const SizedBox(height: 1),
                    Text(summary.rangeLabel, style: AppText.caption.copyWith(fontSize: 11.5)),
                  ],
                ),
              ),
              SegmentedControl<StatsPeriod>(
                selected: _period,
                onChanged: (v) => setState(() {
                  _period = v;
                  _expandRanking = false;
                }),
                items: StatsPeriod.values.map((p) => (value: p, label: p.label, icon: null)).toList(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(formatListeningTime(summary.totalSeconds), style: AppText.h1.copyWith(fontSize: 27, letterSpacing: -0.6)),
                    const SizedBox(height: 3),
                    Text(
                      _period == StatsPeriod.day ? '今日累计聆听' : (_period == StatsPeriod.month ? '本月累计聆听' : '今年累计聆听'),
                      style: AppText.caption,
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _miniStat('${summary.plays}', '播放次数'),
                    const SizedBox(width: 16),
                    _miniStat('${summary.activeDays}', '活跃天数'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(height: 132, child: _StatsChart(bars: summary.chart, period: _period)),
          if (!summary.hasData) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Icon(Icons.auto_graph_rounded, size: 16, color: AppColors.sub),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _period == StatsPeriod.day ? '今天还没有听歌记录，播放一首歌就会开始统计。' : (_period == StatsPeriod.month ? '这个月还没有听歌记录，去播放一首吧。' : '今年还没有听歌记录，从今天开始积累吧。'),
                      style: AppText.caption.copyWith(height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Text('歌曲排行榜', style: AppText.label.copyWith(fontSize: 11.5)),
              const SizedBox(width: 8),
              Expanded(child: Container(height: 1, color: AppColors.lineSoft)),
              const SizedBox(width: 8),
              Text(
                _period == StatsPeriod.day ? '按今日播放次数' : (_period == StatsPeriod.month ? '按本月播放次数' : '按今年播放次数'),
                style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (ranked.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Text('当前周期还没有歌曲播放记录', style: AppText.caption.copyWith(fontSize: 12)),
            )
          else ...[
            ...List.generate(visible.length, (i) {
              final t = visible[i];
              final found = t.trackId.isNotEmpty ? library.trackById(t.trackId) : null;
              final row = Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: i == 0 ? AppColors.accentSoft : (i < 3 ? AppColors.fill : Colors.transparent), borderRadius: BorderRadius.circular(8)),
                      child: Text('${i + 1}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: i == 0 ? AppColors.accent : AppColors.sub)),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w600, fontSize: 13.5)),
                          Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('${t.plays} 次播放', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.accentDeep, fontSize: 12)),
                        const SizedBox(height: 1),
                        Text(formatListeningTime(t.seconds), style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
                      ],
                    ),
                  ],
                ),
              );
              if (found == null) return row;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _playTrack(found),
                child: row,
              );
            }),
            if (ranked.length > 5)
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _expandRanking = !_expandRanking),
                  style: TextButton.styleFrom(foregroundColor: AppColors.accentDeep, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  child: Text(_expandRanking ? '收起排行榜' : '展开全部 ${ranked.length} 首歌曲', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
              ),
            if (summary.topArtists.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('常听歌手', style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.faint, fontWeight: FontWeight.w600)),
                  ...summary.topArtists.take(3).map((a) => TagBadge(label: '${a.name} · ${a.plays} 次', color: AppColors.purple)),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _miniStat(String value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(value, style: AppText.h3.copyWith(fontSize: 18)),
        const SizedBox(height: 1),
        Text(label, style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
      ],
    );
  }

  // ---------------------------------------------------------- Recent plays

  Widget _recentCard(BuildContext context, ListeningStatsController stats, PlayerController player) {
    final recent = stats.recentPlays;
    final visible = _expandRecent ? recent : recent.take(6).toList();
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: AppColors.blueSoft, borderRadius: BorderRadius.circular(11)),
                child: Icon(Icons.history_rounded, size: 19, color: AppColors.blue),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('最近播放', style: AppText.h3.copyWith(fontSize: 16.5)),
                    const SizedBox(height: 1),
                    Text(recent.isEmpty ? '播放过的歌曲会按时间记录在这里' : '最近 ${recent.length} 首 · 记录每首歌的播放足迹', style: AppText.caption.copyWith(fontSize: 11.5)),
                  ],
                ),
              ),
              if (recent.isNotEmpty)
                Text('${recent.length} 首', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.sub)),
            ],
          ),
          const SizedBox(height: 10),
          if (recent.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.queue_music_rounded, size: 18, color: AppColors.faint),
                  const SizedBox(width: 8),
                  Expanded(child: Text('还没有最近播放记录，去首页挑一首歌开始聆听吧。', style: AppText.caption.copyWith(fontSize: 12, height: 1.45))),
                ],
              ),
            )
          else ...[
            ...List.generate(visible.length, (i) {
              final entry = visible[i];
              final track = entry.track;
              final isCurrent = player.current?.id == track.id;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _playTrack(track),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  child: Row(
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          CoverArt(track: track, size: 42, radius: 11),
                          if (isCurrent)
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(color: Colors.black.withOpacity(0.28), borderRadius: BorderRadius.circular(11)),
                              child: Icon(player.isPlaying ? Icons.graphic_eq_rounded : Icons.pause_rounded, size: 18, color: Colors.white),
                            ),
                        ],
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w600, fontSize: 13.5, color: isCurrent ? AppColors.accentDeep : AppColors.ink)),
                            const SizedBox(height: 1),
                            Text(track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(formatDate(entry.playedAt), style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
                    ],
                  ),
                ),
              );
            }),
            if (recent.length > 6)
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _expandRecent = !_expandRecent),
                  style: TextButton.styleFrom(foregroundColor: AppColors.accentDeep, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  child: Text(_expandRecent ? '收起' : '查看全部 ${recent.length} 首', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------ Sleep timer

  Widget _sleepTimerCard(BuildContext context, PlayerController player) {
    final active = player.sleepTimerActive;
    final remaining = player.sleepRemaining;
    final afterCurrent = player.sleepAfterCurrent;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: active ? AppColors.accentSoft : AppColors.fill, borderRadius: BorderRadius.circular(11)),
                child: Icon(Icons.bedtime_rounded, size: 19, color: active ? AppColors.accent : AppColors.sub),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('定时关闭', style: AppText.h3.copyWith(fontSize: 16.5)),
                    const SizedBox(height: 1),
                    Text(
                      active
                          ? (afterCurrent
                              ? '播放完当前歌曲后自动暂停'
                              : '将在 ${formatDuration(remaining ?? Duration.zero)} 后自动暂停播放')
                          : '设置倒计时，到点自动暂停播放',
                      style: AppText.caption.copyWith(fontSize: 11.5, color: active ? AppColors.accentDeep : AppColors.sub, fontWeight: active ? FontWeight.w600 : FontWeight.w500),
                    ),
                  ],
                ),
              ),
              if (active)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    afterCurrent ? '本曲结束' : formatDuration(remaining ?? Duration.zero),
                    style: AppText.body.copyWith(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.accentDeep, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in _sleepPresets)
                FilterPill(
                  label: '$m 分钟',
                  icon: Icons.timer_outlined,
                  selected: active && !afterCurrent && player.sleepMinutes == m,
                  onTap: () {
                    if (active && !afterCurrent && player.sleepMinutes == m) {
                      player.cancelSleepTimer();
                      showLuneSnack(context, '已取消定时关闭');
                    } else {
                      player.startSleepTimer(m);
                      showLuneSnack(context, '已开启定时关闭：$m 分钟后自动暂停', success: true);
                    }
                  },
                ),
              FilterPill(
                label: player.sleepMinutes != null && !_sleepPresets.contains(player.sleepMinutes) ? '自定义 ${player.sleepMinutes} 分钟' : '自定义…',
                icon: Icons.edit_calendar_outlined,
                selected: active && !afterCurrent && player.sleepMinutes != null && !_sleepPresets.contains(player.sleepMinutes),
                onTap: () async {
                  final minutes = await showDialog<int>(
                    context: context,
                    builder: (_) => _SleepCustomDialog(initialMinutes: player.sleepMinutes ?? 25),
                  );
                  if (minutes == null || minutes <= 0) return;
                  player.startSleepTimer(minutes);
                  if (context.mounted) showLuneSnack(context, '已开启定时关闭：$minutes 分钟后自动暂停', success: true);
                },
              ),
              FilterPill(
                label: '播完当前歌曲',
                icon: Icons.music_note_rounded,
                selected: active && afterCurrent,
                onTap: () {
                  if (afterCurrent) {
                    player.cancelSleepTimer();
                    showLuneSnack(context, '已取消定时关闭');
                  } else {
                    player.startSleepAfterCurrent();
                    showLuneSnack(context, '已开启：当前歌曲结束后自动暂停', success: true);
                  }
                },
              ),
              if (active)
                FilterPill(
                  label: '关闭定时',
                  icon: Icons.timer_off_outlined,
                  onTap: () {
                    player.cancelSleepTimer();
                    showLuneSnack(context, '已取消定时关闭');
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '定时关闭只影响播放状态：到点后会暂停当前歌曲，不会清除播放队列，也不会修改任何统计数据。',
            style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- Equalizer

  Widget _equalizerCard(BuildContext context, SettingsController settings, PlayerController player) {
    final enabled = settings.eqEnabled;
    return SoftCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(gradient: enabled ? AppColors.brandGradient : null, color: enabled ? null : AppColors.accentSoft, borderRadius: BorderRadius.circular(11)),
                child: Icon(Icons.tune_rounded, size: 19, color: enabled ? Colors.white : AppColors.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('均衡器', style: AppText.h3.copyWith(fontSize: 16.5)),
                    const SizedBox(height: 1),
                    Text(
                      enabled ? '已开启 · 预设「${settings.eqPresetLabel}」' : '已关闭 · 预设「${settings.eqPresetLabel}」',
                      style: AppText.caption.copyWith(fontSize: 11.5, color: enabled ? AppColors.accentDeep : AppColors.sub, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              Transform.scale(scale: 0.86, child: Switch.adaptive(value: enabled, onChanged: (v) => player.setEqualizerEnabled(v))),
            ],
          ),
          const SizedBox(height: 12),
          _eqCurvePreview(settings.eqCurve, enabled),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  enabled ? '系统音频效果已套用当前曲线，可进入详情调节各频段。' : '开启后可实时调节频段，或从流行、摇滚、低音增强等预设中选择。',
                  style: AppText.caption.copyWith(height: 1.45),
                ),
              ),
              const SizedBox(width: 10),
              SecondaryButton(label: '调节均衡器', icon: Icons.graphic_eq_rounded, height: 36, onTap: _openEqualizer),
            ],
          ),
          if (player.equalizerMessage != null && enabled && !player.equalizerAvailable) ...[
            const SizedBox(height: 8),
            Text(player.equalizerMessage!, style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.amber, fontWeight: FontWeight.w600, height: 1.4)),
          ],
        ],
      ),
    );
  }

  Widget _eqCurvePreview(List<double> curve, bool enabled) {
    return SizedBox(
      height: 42,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(curve.length, (i) {
          final v = curve[i].clamp(-12.0, 12.0);
          final height = 8 + ((v + 12) / 24) * 30;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    height: height,
                    decoration: BoxDecoration(
                      gradient: enabled ? AppColors.brandGradient : null,
                      color: enabled ? null : const Color(0xFFDCDCE3),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  // ------------------------------------------------------------------ Online

  Widget _onlineCard(BuildContext context, OnlineController online, ListenTogetherController together) {
    final connected = online.isConnected;
    return SoftCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: connected ? AppColors.successSoft : AppColors.fill, borderRadius: BorderRadius.circular(11)),
                child: Icon(connected ? Icons.cloud_done_rounded : Icons.cloud_queue_rounded, size: 19, color: connected ? AppColors.green : AppColors.sub),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('在线服务', style: AppText.h3.copyWith(fontSize: 16.5)),
                        const SizedBox(width: 7),
                        TagBadge(label: online.statusLabel, color: connected ? AppColors.green : (online.state == ServerConnection.failed ? AppColors.danger : AppColors.sub)),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      online.isConfigured ? online.baseUrl : '服务器是可选组件：未配置时本地播放、歌单与数据源照常使用',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (together.isActive) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Icon(Icons.podcasts_rounded, size: 17, color: AppColors.accentDeep),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '一起听进行中 · 房间 ${together.code} · ${together.isHost ? '我是房主' : '跟随 ${together.hostName}'} · ${together.members.length} 人在房间',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.accentDeep, height: 1.4),
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => openListenTogether(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Text('进入房间', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _OnlineAction(
                  icon: Icons.podcasts_rounded,
                  label: online.isConfigured ? '一起听' : '一起听 · 需设置服务器',
                  color: AppColors.accent,
                  onTap: () => openListenTogether(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _OnlineAction(
                  icon: Icons.ios_share_rounded,
                  label: '歌单分享',
                  color: AppColors.blue,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ShareCenterScreen())),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _moreRow() {
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      radius: 18,
      onTap: widget.onOpenSettings,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(10)),
              child: Icon(Icons.settings_outlined, size: 17, color: AppColors.sub),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('打开设置中心', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 1),
                  Text('歌词动画、通知栏与桌面小组件、数据源、下载目录与关于', style: AppText.caption.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
          ],
        ),
      ),
    );
  }
}

class _StatsChart extends StatelessWidget {
  final List<StatsBar> bars;
  final StatsPeriod period;
  const _StatsChart({required this.bars, required this.period});

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return const SizedBox.shrink();
    final maxValue = bars.fold<int>(0, (m, b) => b.seconds > m ? b.seconds : m);
    final dense = bars.length > 14;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(bars.length, (i) {
        final bar = bars[i];
        final value = bar.seconds;
        final ratio = maxValue <= 0 ? 0.0 : value / maxValue;
        final height = maxValue <= 0 ? 3.0 : (5 + ratio * 92).clamp(5.0, 97.0);
        final label = bar.label;
        String shownLabel = '';
        if (!dense) {
          shownLabel = label;
        } else if (period == StatsPeriod.month) {
          if (i == 0 || i == bars.length - 1 || (i + 1) % 5 == 0) shownLabel = '$label';
        }
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 360),
                      curve: Curves.easeOutCubic,
                      height: height,
                      decoration: BoxDecoration(
                        gradient: bar.highlight ? AppColors.brandGradient : null,
                        color: bar.highlight ? null : (value > 0 ? const Color(0xFFD9D9E6) : const Color(0xFFECECF1)),
                        borderRadius: BorderRadius.circular(dense ? 3 : 6),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                SizedBox(
                  height: 14,
                  child: Text(
                    shownLabel,
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                    softWrap: false,
                    style: TextStyle(fontSize: dense ? 9 : 10.5, fontWeight: bar.highlight ? FontWeight.w700 : FontWeight.w500, color: bar.highlight ? AppColors.accentDeep : AppColors.faint),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class _OnlineAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _OnlineAction({required this.icon, required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.97,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.lineSoft)),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 17, color: color),
            ),
            const SizedBox(width: 9),
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5))),
            Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.faint),
          ],
        ),
      ),
    );
  }
}


/// Dialog that lets the user type any sleep-timer duration in minutes.
class _SleepCustomDialog extends StatefulWidget {
  final int initialMinutes;
  const _SleepCustomDialog({required this.initialMinutes});

  @override
  State<_SleepCustomDialog> createState() => _SleepCustomDialogState();
}

class _SleepCustomDialogState extends State<_SleepCustomDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.initialMinutes}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text.trim();
    final minutes = int.tryParse(raw);
    if (minutes == null || minutes < 1 || minutes > 720) {
      setState(() => _error = '请输入 1 - 720 之间的整数分钟数');
      return;
    }
    Navigator.of(context).pop(minutes);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 26),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(24), boxShadow: AppShadows.floating),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.bedtime_rounded, size: 19, color: Colors.white),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('自定义定时关闭', style: AppText.h3),
                        const SizedBox(height: 1),
                        Text('到点后自动暂停当前播放，不会清空队列', style: AppText.caption.copyWith(fontSize: 11.5)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('定时时长（分钟）', style: AppText.label.copyWith(fontSize: 11.5, color: AppColors.sub)),
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(Icons.timer_outlined, size: 19, color: AppColors.sub),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        onSubmitted: (_) => _submit(),
                        style: AppText.h3.copyWith(fontSize: 20, fontFeatures: const [FontFeature.tabularFigures()]),
                        decoration: InputDecoration(
                          hintText: '例如 25',
                          hintStyle: AppText.bodyMuted.copyWith(fontSize: 15, color: AppColors.faint),
                          border: InputBorder.none,
                          suffixText: '分钟',
                          suffixStyle: AppText.caption.copyWith(fontWeight: FontWeight.w600, fontSize: 12.5),
                          contentPadding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in const [10, 20, 25, 40, 120])
                    FilterPill(
                      label: '$m 分钟',
                      selected: _controller.text.trim() == '$m',
                      onTap: () => setState(() {
                        _controller.text = '$m';
                        _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
                        _error = null;
                      }),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 9),
                Text(_error!, style: AppText.caption.copyWith(color: AppColors.dangerDeep, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: SecondaryButton(label: '取消', expanded: true, height: 44, onTap: () => Navigator.of(context).pop()),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: PrimaryButton(label: '开始定时', icon: Icons.timer_rounded, expanded: true, height: 44, onTap: _submit),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
