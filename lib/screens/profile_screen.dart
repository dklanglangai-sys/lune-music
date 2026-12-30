import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/listen_together_controller.dart';
import '../services/online_controller.dart';
import '../services/player_controller.dart';
import '../services/settings_controller.dart';
import '../services/stats_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/lune_logo.dart';
import 'downloads_screen.dart';
import 'equalizer_screen.dart';
import 'listen_together_screen.dart';
import 'share_center_screen.dart';

class ProfileScreen extends StatefulWidget {
  final VoidCallback onOpenSources;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenPlaylists;
  final VoidCallback? onOpenFavorites;
  const ProfileScreen({
    super.key,
    required this.onOpenSources,
    required this.onOpenSettings,
    this.onOpenLibrary,
    this.onOpenPlaylists,
    this.onOpenFavorites,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  StatsPeriod _period = StatsPeriod.day;
  bool _expandRanking = false;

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
                      Text('我的', style: AppText.h1.copyWith(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                      const SizedBox(height: 4),
                      Text('听见更好的自己', style: AppText.bodyMuted.copyWith(fontSize: 13)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Tooltip(
                  message: '设置',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onOpenSettings,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(Icons.settings_outlined, size: 26, color: AppColors.inkSoft),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _brandCard(context, stats),
            const SizedBox(height: 14),
            _statsCard(context, summary, stats, library),
            const SizedBox(height: 20),
            _rankingSection(context, summary, library),
            const SizedBox(height: 18),
            _quickActionsCard(context, settings, player, online, together),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- Brand card
  Widget _brandCard(BuildContext context, ListeningStatsController stats) {
    final dark = AppColors.isDark;
    final titleColor = dark ? Colors.white : const Color(0xFF1B1733);
    final subColor = dark ? Colors.white.withOpacity(0.72) : const Color(0xFF50477A);
    return ScaleTap(
      onTap: widget.onOpenSettings,
      pressedScale: 0.99,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [const Color(0xFF2C2350), const Color(0xFF1A1730)]
                : [const Color(0xFFE6DCFF), const Color(0xFFD2C2FF)],
          ),
          border: Border.all(color: dark ? AppColors.accent.withOpacity(0.22) : Colors.white.withOpacity(0.55)),
          boxShadow: [
            BoxShadow(
              color: AppColors.accent.withOpacity(dark ? 0.20 : 0.18),
              blurRadius: 20,
              spreadRadius: -6,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            LuneLogo(size: 58, radius: 29, shadow: true),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text('LuneMusic', style: AppText.h2.copyWith(color: titleColor, fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: dark ? Colors.white.withOpacity(0.14) : Colors.white.withOpacity(0.62),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Lv.1',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: dark ? const Color(0xFFDCD2FF) : AppColors.accentDeep),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '热爱音乐 · 享受生活 ~',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: subColor, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 22, color: subColor),
          ],
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- Stats
  ({String value, String unit}) _listenParts(int seconds) {
    if (seconds <= 0) return (value: '0', unit: 'min');
    final minutes = seconds ~/ 60;
    if (minutes < 60) return (value: '$minutes', unit: 'min');
    final hours = minutes / 60;
    return (value: hours >= 100 ? hours.round().toString() : hours.toStringAsFixed(1), unit: 'h');
  }

  Widget _statsCard(BuildContext context, StatsSummary summary, ListeningStatsController stats, LibraryController library) {
    final periodLabel = _period == StatsPeriod.day ? '今日聆听' : (_period == StatsPeriod.month ? '本月聆听' : '今年聆听');
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedControl<StatsPeriod>(
            expand: true,
            selected: _period,
            onChanged: (v) => setState(() {
              _period = v;
              _expandRanking = false;
            }),
            items: StatsPeriod.values.map((p) => (value: p, label: p.label, icon: null)).toList(),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                flex: 7,
                child: Row(
                  children: [
                    Expanded(child: _metric(_listenParts(summary.totalSeconds), periodLabel)),
                    Expanded(child: _metric((value: '${summary.plays}', unit: ''), '播放次数')),
                    Expanded(child: _metric(_listenParts(stats.totalSecondsAll), '累计时长')),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(width: 76, height: 48, child: _MiniTrendChart(bars: summary.chart, period: _period)),
            ],
          ),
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
        ],
      ),
    );
  }

  Widget _metric(({String value, String unit}) v, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                v.value,
                style: AppText.h2.copyWith(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3, height: 1.1),
              ),
              if (v.unit.isNotEmpty) ...[
                const SizedBox(width: 2),
                Text(
                  v.unit,
                  style: AppText.caption.copyWith(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.inkSoft),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 3),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 10.5, color: AppColors.sub)),
      ],
    );
  }

  // -------------------------------------------------------------- Ranking
  Widget _rankingSection(BuildContext context, StatsSummary summary, LibraryController library) {
    final ranked = summary.topTracks;
    final top = ranked.take(3).toList();
    final canExpand = ranked.length > 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.local_fire_department_rounded, size: 19, color: AppColors.accent),
            const SizedBox(width: 5),
            Text('听歌排行榜', style: AppText.h2.copyWith(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
            const Spacer(),
            if (canExpand)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _expandRanking = !_expandRanking),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _expandRanking ? '收起' : '更多',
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
        const SizedBox(height: 12),
        if (ranked.isEmpty)
          SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            radius: 18,
            child: Row(
              children: [
                Icon(Icons.bar_chart_rounded, size: 20, color: AppColors.faint),
                const SizedBox(width: 10),
                Expanded(child: Text('当前周期还没有歌曲播放记录，播放几首歌就会出现在这里。', style: AppText.caption.copyWith(fontSize: 12, height: 1.45))),
              ],
            ),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < top.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: _rankCoverCard(context, i, top[i], library)),
              ],
              for (var i = top.length; i < 3; i++) ...[
                const SizedBox(width: 12),
                const Expanded(child: SizedBox.shrink()),
              ],
            ],
          ),
        if (canExpand && _expandRanking) ...[
          const SizedBox(height: 12),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 8),
            radius: 20,
            child: Column(
              children: [
                for (var i = 3; i < ranked.length; i++) _rankListRow(context, i, ranked[i], library),
              ],
            ),
          ),
        ],
        if (summary.topArtists.isNotEmpty) ...[
          const SizedBox(height: 12),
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
    );
  }

  Track _rankTrack(String trackId, String title, String artist) {
    return Track(
      id: trackId.isEmpty ? 'rank_$title' : trackId,
      title: title,
      artist: artist,
      album: '',
      origin: TrackOrigin.local,
    );
  }

  Widget _rankCoverCard(BuildContext context, int i, StatsTrack t, LibraryController library) {
    final found = t.trackId.isNotEmpty ? library.trackById(t.trackId) : null;
    final coverTrack = found ?? _rankTrack(t.trackId, t.title, t.artist);
    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: CoverArt(track: coverTrack, size: 120, radius: 18, shadow: false, showTitle: false),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            SizedBox(
              width: 20,
              child: i == 0
                  ? const Icon(Icons.workspace_premium_rounded, size: 18, color: Color(0xFFF0B33C))
                  : Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: i == 1 ? const Color(0xFF7C8AA5) : const Color(0xFFC08356),
                        height: 1.1,
                      ),
                    ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11)),
      ],
    );
    if (found == null) return card;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _playTrack(found), child: card);
  }

  Widget _rankListRow(BuildContext context, int i, StatsTrack t, LibraryController library) {
    final found = t.trackId.isNotEmpty ? library.trackById(t.trackId) : null;
    final coverTrack = found ?? _rankTrack(t.trackId, t.title, t.artist);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text('${i + 1}', style: AppText.caption.copyWith(fontWeight: FontWeight.w800, color: AppColors.sub)),
          ),
          CoverArt(track: coverTrack, size: 40, radius: 11),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w600, fontSize: 13.5)),
                const SizedBox(height: 1),
                Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${t.plays} 次', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.accentDeep, fontSize: 12)),
              const SizedBox(height: 1),
              Text(formatListeningTime(t.seconds), style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
            ],
          ),
        ],
      ),
    );
    if (found == null) return row;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _playTrack(found), child: row);
  }

  // ------------------------------------------------------------ Quick actions
  Widget _quickActionsCard(
    BuildContext context,
    SettingsController settings,
    PlayerController player,
    OnlineController online,
    ListenTogetherController together,
  ) {
    final sleepActive = player.sleepTimerActive;
    return SoftCard(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      radius: 24,
      child: Column(
        children: [
          _quickRow(
            icon: Icons.tune_rounded,
            label: '均衡器',
            subtitle: settings.eqEnabled ? '已开启 · ${settings.eqPresetLabel}' : null,
            onTap: () => _openPanel(context, () => _equalizerCard(context, settings, player)),
          ),
          _quickDivider(),
          _quickRow(
            icon: Icons.access_time_rounded,
            label: '定时关闭',
            subtitle: sleepActive ? '已开启' : null,
            onTap: () => _openPanel(context, () => _sleepTimerCard(context, player)),
          ),
          _quickDivider(),
          _quickRow(
            icon: Icons.cloud_outlined,
            label: '在线服务',
            subtitle: online.isConnected ? online.statusLabel : null,
            onTap: () => _openPanel(context, () => _onlineCard(context, online, together)),
          ),
          _quickDivider(),
          _quickRow(
            icon: Icons.download_outlined,
            label: '下载管理',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadsScreen())),
          ),
          _quickDivider(),
          _quickRow(
            icon: Icons.star_border_rounded,
            label: '我喜欢的音乐',
            onTap: () {
              if (widget.onOpenFavorites != null) {
                widget.onOpenFavorites!();
              } else {
                widget.onOpenPlaylists?.call();
              }
            },
          ),
          _quickDivider(),
          _quickRow(
            icon: Icons.bar_chart_rounded,
            label: '最近播放',
            onTap: () => _openPanel(context, () => const _RecentPlaysPanel()),
          ),
          _quickDivider(),
          _quickRow(
            icon: Icons.settings_outlined,
            label: '设置中心',
            onTap: widget.onOpenSettings,
          ),
        ],
      ),
    );
  }

  Widget _quickRow({required IconData icon, required String label, String? subtitle, required VoidCallback onTap}) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.inkSoft),
            const SizedBox(width: 13),
            Expanded(
              child: Text(label, style: AppText.body.copyWith(fontWeight: FontWeight.w600, fontSize: 14)),
            ),
            if (subtitle != null) ...[
              Text(subtitle, style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.accentDeep, fontWeight: FontWeight.w600)),
              const SizedBox(width: 6),
            ],
            Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
          ],
        ),
      ),
    );
  }

  Widget _quickDivider() => Padding(
        padding: const EdgeInsets.only(left: 45),
        child: Divider(height: 1, color: AppColors.lineSoft),
      );

  void _openPanel(BuildContext context, Widget Function() builder) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.32),
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 38, height: 4, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2))),
                _PanelWatch(builder: builder),
              ],
            ),
          ),
        ),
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


}

/// Rebuilds a modal panel's content whenever playback / settings / online
/// state changes, so switches inside the sheet (equalizer, sleep timer,
/// online service…) update immediately without closing and reopening it.
class _PanelWatch extends StatelessWidget {
  final Widget Function() builder;
  const _PanelWatch({required this.builder});

  @override
  Widget build(BuildContext context) {
    context.watch<SettingsController>();
    context.watch<PlayerController>();
    context.watch<OnlineController>();
    context.watch<ListenTogetherController>();
    return builder();
  }
}

/// Recent plays panel shown in the bottom sheet from「我的 → 最近播放」.
/// Keeps its own expand state so 展开 / 收起 works instantly inside the sheet,
/// and groups entries by day (今天 / 昨天 / 日期).
class _RecentPlaysPanel extends StatefulWidget {
  const _RecentPlaysPanel();

  @override
  State<_RecentPlaysPanel> createState() => _RecentPlaysPanelState();
}

class _RecentPlaysPanelState extends State<_RecentPlaysPanel> {
  static const int _collapsedCount = 6;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final stats = context.watch<ListeningStatsController>();
    final player = context.watch<PlayerController>();
    final recent = stats.recentPlays;
    final now = DateTime.now();
    final visible = _expanded ? recent : recent.take(_collapsedCount).toList();

    final dayCounts = <String, int>{};
    for (final e in recent) {
      final label = recentDayLabel(e.playedAt, now);
      dayCounts[label] = (dayCounts[label] ?? 0) + 1;
    }

    final rows = <Widget>[];
    String? lastDay;
    for (final entry in visible) {
      final dayLabel = recentDayLabel(entry.playedAt, now);
      if (dayLabel != lastDay) {
        lastDay = dayLabel;
        rows.add(_RecentDayHeader(label: dayLabel, count: dayCounts[dayLabel] ?? 0));
      }
      rows.add(_recentRow(context, entry, player));
    }

    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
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
                    Text(
                      recent.isEmpty ? '播放过的歌曲会按天记录在这里' : '按天记录 · 共 ${recent.length} 条播放足迹',
                      style: AppText.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (recent.isNotEmpty)
                Text('${recent.length} 条', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.sub)),
            ],
          ),
          const SizedBox(height: 8),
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
            ...rows,
            if (recent.length > _collapsedCount)
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accentDeep,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(_expanded ? '收起' : '查看全部 ${recent.length} 条', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _recentRow(BuildContext context, RecentPlay entry, PlayerController player) {
    final track = entry.track;
    final isCurrent = player.current?.id == track.id;
    final t = entry.playedAt;
    final clock = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.read<PlayerController>().playTrackKeepQueue(track),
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
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.copyWith(fontWeight: FontWeight.w600, fontSize: 13.5, color: isCurrent ? AppColors.accentDeep : AppColors.ink),
                  ),
                  const SizedBox(height: 1),
                  Text(track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(clock, style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      ),
    );
  }
}

class _RecentDayHeader extends StatelessWidget {
  final String label;
  final int count;
  const _RecentDayHeader({required this.label, required this.count});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Row(
        children: [
          Container(width: 3, height: 12, decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 6),
          Text(label, style: AppText.caption.copyWith(fontWeight: FontWeight.w800, color: AppColors.inkSoft, fontSize: 12)),
          const SizedBox(width: 6),
          Text('$count 首', style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
        ],
      ),
    );
  }
}

class _MiniTrendChart extends StatelessWidget {
  final List<StatsBar> bars;
  final StatsPeriod period;
  const _MiniTrendChart({required this.bars, required this.period});

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return const SizedBox.shrink();
    final tail = bars.length > 12 ? bars.sublist(bars.length - 12) : bars;
    final maxV = tail.fold<int>(0, (m, b) => b.seconds > m ? b.seconds : m);
    return LayoutBuilder(builder: (context, constraints) {
      final maxH = constraints.maxHeight.isFinite ? constraints.maxHeight : 46.0;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final b in tail)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.2),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  height: maxV <= 0 ? 4 : 4 + (b.seconds / maxV) * (maxH - 4),
                  decoration: BoxDecoration(
                    gradient: (b.highlight || (maxV > 0 && b.seconds == maxV)) ? AppColors.brandGradient : null,
                    color: (b.highlight || (maxV > 0 && b.seconds == maxV))
                        ? null
                        : (b.seconds > 0 ? AppColors.accent.withOpacity(AppColors.isDark ? 0.40 : 0.28) : AppColors.fill),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
        ],
      );
    });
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
