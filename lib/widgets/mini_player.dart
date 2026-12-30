import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/listen_together_controller.dart';
import '../services/player_controller.dart';
import '../services/settings_controller.dart';
import '../screens/listen_together_screen.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'cover_art.dart';
import 'queue_drawer.dart';

/// Reusable bottom mini player shared by the main shell and the local music
/// page. Every style exposes the exact same controls (queue, previous,
/// play/pause, next) and progress bar; the user picks the visual style in
/// Settings → 外观 → 迷你播放器样式.
class MiniPlayer extends StatelessWidget {
  final VoidCallback onOpen;
  final bool wide;

  /// Forces the fixed dark immersive palette (used by the dark local music
  /// page regardless of the app theme).
  final bool forceDark;

  /// Preview overrides used by the mini player settings page: when
  /// [previewTrack] is set the widget renders that track with static
  /// progress/play state instead of the live player, so the preview always
  /// shows even when nothing is playing.
  final Track? previewTrack;
  final double? previewProgress;
  final bool previewPlaying;

  const MiniPlayer({
    super.key,
    required this.onOpen,
    this.wide = false,
    this.forceDark = false,
    this.previewTrack,
    this.previewProgress,
    this.previewPlaying = true,
  });

  bool get _isPreview => previewTrack != null;
  double _progressOf(PlayerController player) => _isPreview ? (previewProgress ?? 0.36) : player.progress;
  bool _loadingOf(PlayerController player) => _isPreview ? false : player.isLoading;
  String? _errorOf(PlayerController player) => _isPreview ? null : player.error;

  static const _darkText = Color(0xFFF5F4FA);
  static const _darkSub = Color(0xFFA0A1B0);
  static const _darkLine = Color(0x1FFFFFFF);
  static const _darkCard = Color(0xEE11131C);
  static const _blue = Color(0xFF9278E8);
  static const _purple = Color(0xFF7A5DD6);
  static const _cyan = Color(0xFF91B4E9);

  LinearGradient get _brandGradient =>
      forceDark ? const LinearGradient(colors: [_blue, _purple]) : AppColors.brandGradient;

  LinearGradient get _progressGradient =>
      forceDark ? const LinearGradient(colors: [_cyan, _blue, _purple]) : AppColors.brandGradient;

  Color get _titleColor => forceDark ? _darkText : AppColors.ink;
  Color get _subColor => forceDark ? _darkSub : AppColors.sub;
  Color get _iconColor => forceDark ? _darkText : AppColors.ink;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final track = previewTrack ?? player.current;
    if (track == null) return const SizedBox.shrink();
    if (wide) return _buildWide(context, player, track);

    final style = context.select<SettingsController, MiniPlayerStyle>((s) => s.miniPlayerStyle);
    final scale = context.select<SettingsController, double>((s) => s.miniPlayerControlScale);
    final together = context.watch<ListenTogetherController>();
    final Widget body;
    switch (style) {
      case MiniPlayerStyle.classic:
        body = _buildClassic(context, player, track, scale);
      case MiniPlayerStyle.glass:
        body = _buildGlass(context, player, track, scale);
      case MiniPlayerStyle.neon:
        body = _buildNeon(context, player, track, scale);
      case MiniPlayerStyle.minimal:
        body = _buildMinimal(context, player, track, scale);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (together.isActive)
          _TogetherBanner(
            together: together,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ListenTogetherScreen())),
          ),
        body,
      ],
    );
  }

  /// Shared transport controls: 队列 · 上一首 · 播放/暂停 · 下一首.
  List<Widget> _controls(
    BuildContext context,
    PlayerController player, {
    double iconSize = 24,
    double playSize = 36,
    double queueSize = 21,
    bool darkNeon = false,
    double scale = 1,
  }) {
    final iconColor = darkNeon ? Colors.white : _iconColor;
    final queueColor = darkNeon ? const Color(0xFFC4B4FF) : AppColors.accent;
    final icon = iconSize * scale;
    final play = playSize * scale;
    final queue = queueSize * scale;
    final pad = play < 34 ? 4.5 : 5.5;
    return [
      _QueueSwipeButton(
        onTap: () => openQueueDrawer(context),
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: Icon(Icons.queue_music_rounded, size: queue, color: queueColor),
        ),
      ),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => player.previous(),
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: Icon(Icons.skip_previous_rounded, size: icon, color: iconColor),
        ),
      ),
      _PlayButton(
        player: player,
        size: play,
        iconSize: play * 0.62,
        loading: _isPreview ? false : null,
        playing: _isPreview ? previewPlaying : null,
        gradient: _brandGradient,
        glowColor: forceDark ? const Color(0x4D9278E8) : null,
      ),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => player.next(),
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: Icon(Icons.skip_next_rounded, size: icon, color: iconColor),
        ),
      ),
    ];
  }

  Widget _titleBlock(PlayerController player, Track track, {Color? titleColor, Color? subColor, double fontSize = 14.5}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700, color: titleColor ?? _titleColor, height: 1.22),
        ),
        const SizedBox(height: 2),
        Text(
          _errorOf(player) != null
              ? '播放失败，点击查看'
              : (_loadingOf(player) ? '正在加载音源…' : track.displayArtist),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: _errorOf(player) != null ? const Color(0xFFE5484D) : (subColor ?? _subColor),
            height: 1.22,
          ),
        ),
      ],
    );
  }

  Widget _progressTrack({required double progress, double height = 2.5, Color? trackColor, double radius = 3, EdgeInsetsGeometry? margin}) {
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: trackColor ?? (forceDark ? const Color(0x24FFFFFF) : AppColors.fill)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress.clamp(0.0, 1.0),
              child: DecoratedBox(decoration: BoxDecoration(gradient: _progressGradient)),
            ),
          ],
        ),
      ),
    );
    return margin == null ? bar : Padding(padding: margin, child: bar);
  }

  // 1. Classic compact bottom bar (light pearl surface, thin bottom progress).
  Widget _buildClassic(BuildContext context, PlayerController player, Track track, double scale) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onOpen,
      child: Container(
        decoration: BoxDecoration(
          color: forceDark ? const Color(0xF211131C) : AppColors.navBar,
          border: Border(top: BorderSide(color: forceDark ? _darkLine : AppColors.line)),
          boxShadow: forceDark
              ? const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, -4))]
              : const [BoxShadow(color: Color(0x0F171923), blurRadius: 16, offset: Offset(0, -4))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
              child: Row(
                children: [
                  CoverArt(track: track, size: 46, radius: 13, shadow: !forceDark),
                  const SizedBox(width: 11),
                  Expanded(child: _titleBlock(player, track)),
                  ..._controls(context, player, scale: scale),
                ],
              ),
            ),
            _progressTrack(progress: _progressOf(player), height: 2, radius: 0),
          ],
        ),
      ),
    );
  }

  // 2. Floating glass card (white / soft lavender surface, gentle shadow).
  Widget _buildGlass(BuildContext context, PlayerController player, Track track, double scale) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: Container(
          decoration: BoxDecoration(
            color: forceDark ? _darkCard : AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: forceDark ? _darkLine : AppColors.line),
            boxShadow: forceDark
                ? const [
                    BoxShadow(color: Color(0x339278E8), blurRadius: 20, spreadRadius: -5, offset: Offset(0, 8)),
                    BoxShadow(color: Color(0x1F7A5DD6), blurRadius: 16, spreadRadius: -6, offset: Offset(0, 5)),
                  ]
                : const [
                    BoxShadow(color: Color(0x14171923), blurRadius: 20, spreadRadius: -4, offset: Offset(0, 7)),
                    BoxShadow(color: Color(0x0D9278E8), blurRadius: 18, spreadRadius: -6, offset: Offset(0, 5)),
                  ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                child: Row(
                  children: [
                    CoverArt(track: track, size: 46, radius: 14, shadow: !forceDark),
                    const SizedBox(width: 11),
                    Expanded(child: _titleBlock(player, track)),
                    ..._controls(context, player, scale: scale),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
                child: _progressTrack(progress: _progressOf(player), height: 2.5, radius: 2),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 3. Neon immersive night card (soft moon-purple gradient, restrained glow).
  Widget _buildNeon(BuildContext context, PlayerController player, Track track, double scale) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF221C3F), Color(0xFF171628), Color(0xFF131420)],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0x3D9278E8)),
            boxShadow: const [
              BoxShadow(color: Color(0x2E9278E8), blurRadius: 20, spreadRadius: -5, offset: Offset(0, 8)),
              BoxShadow(color: Color(0x1F7A5DD6), blurRadius: 16, spreadRadius: -6, offset: Offset(0, 6)),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: const Color(0x669278E8), width: 1.2),
                        boxShadow: const [BoxShadow(color: Color(0x339278E8), blurRadius: 12)],
                      ),
                      padding: const EdgeInsets.all(1.5),
                      child: CoverArt(track: track, size: 43, radius: 13),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: _titleBlock(
                        player,
                        track,
                        titleColor: const Color(0xFFE4DDFF),
                        subColor: const Color(0xFFA7A9BE),
                        fontSize: 14.5,
                      ),
                    ),
                    ..._controls(context, player, darkNeon: true, scale: scale),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 2.5,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: Color(0x1FFFFFFF)),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: _progressOf(player).clamp(0.0, 1.0),
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(colors: [_cyan, _blue, _purple]),
                            ),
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
      ),
    );
  }

  // 4. Minimal compact capsule.
  Widget _buildMinimal(BuildContext context, PlayerController player, Track track, double scale) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 5, 18, 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: Container(
          decoration: BoxDecoration(
            color: forceDark ? _darkCard : AppColors.surface,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: forceDark ? _darkLine : AppColors.line),
            boxShadow: const [BoxShadow(color: Color(0x12171923), blurRadius: 16, spreadRadius: -4, offset: Offset(0, 6))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(7, 6, 4, 6),
                child: Row(
                  children: [
                    CoverArt(track: track, size: 38, radius: 19, shadow: !forceDark),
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
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _titleColor, height: 1.2),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            _loadingOf(player) ? '加载中…' : track.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: _subColor, height: 1.2),
                          ),
                        ],
                      ),
                    ),
                    ..._controls(context, player, iconSize: 21, playSize: 32, queueSize: 19, scale: scale),
                  ],
                ),
              ),
              _progressTrack(progress: _progressOf(player), height: 2, radius: 0),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWide(BuildContext context, PlayerController player, Track track) {
    final isFav = context.select<LibraryController, bool>((l) => l.isFavorite(track.id));
    final library = context.read<LibraryController>();
    final scale = context.select<SettingsController, double>((s) => s.miniPlayerControlScale);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: SoftCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        radius: 24,
        shadow: AppShadows.floating,
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 4,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onOpen,
                    child: Row(
                      children: [
                        CoverArt(track: track, size: 50, radius: 13, shadow: true),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text(
                                player.error != null
                                    ? '播放失败：${player.error}'
                                    : (player.isLoading ? '正在解析音源…' : '${track.displayArtist} · ${track.sourceLabel}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.copyWith(color: player.error != null ? Color(0xFFE5484D) : AppColors.sub),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconCircleButton(
                          icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          size: 34,
                          iconSize: 17,
                          background: isFav ? AppColors.accentSoft : AppColors.fill,
                          foreground: isFav ? AppColors.accent : AppColors.sub,
                          onTap: () => library.toggleFavorite(track),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Four controls: 列表 · 上一首 · 暂停/播放 · 下一首
                      _QueueSwipeButton(
                        onTap: () => openQueueDrawer(context),
                        child: IconCircleButton(
                          icon: Icons.queue_music_rounded,
                          size: 34,
                          iconSize: 18,
                          background: AppColors.fill,
                          foreground: AppColors.inkSoft,
                          tooltip: '播放队列',
                          onTap: () {},
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconCircleButton(
                        icon: Icons.skip_previous_rounded,
                        size: 36 * scale,
                        iconSize: 23 * scale,
                        background: Colors.transparent,
                        onTap: () => player.previous(),
                      ),
                      const SizedBox(width: 6),
                      _PlayButton(player: player, size: 46 * scale, iconSize: 28 * scale),
                      const SizedBox(width: 6),
                      IconCircleButton(
                        icon: Icons.skip_next_rounded,
                        size: 36 * scale,
                        iconSize: 23 * scale,
                        background: Colors.transparent,
                        onTap: () => player.next(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        '${formatDuration(player.position)} / ${formatDuration(player.duration)}',
                        style: AppText.caption.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _MiniProgress(player: player),
                      ),
                      const SizedBox(width: 10),
                      if (context.watch<ListenTogetherController>().isActive) ...[
                        Builder(builder: (ctx) {
                          final together = ctx.watch<ListenTogetherController>();
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => const ListenTogetherScreen())),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.accent.withOpacity(0.25))),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.podcasts_rounded, size: 15, color: AppColors.accentDeep),
                                  const SizedBox(width: 5),
                                  Text('一起听 ${together.code}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
                                ],
                              ),
                            ),
                          );
                        }),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniProgress extends StatelessWidget {
  final PlayerController player;
  const _MiniProgress({required this.player});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      void seek(Offset local) {
        if (constraints.maxWidth <= 0) return;
        player.seekFraction(local.dx / constraints.maxWidth);
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => seek(d.localPosition),
        onHorizontalDragUpdate: (d) => seek(d.localPosition),
        child: SizedBox(
          height: 18,
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 4,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(color: AppColors.fill),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: player.progress,
                      child: Container(decoration: BoxDecoration(gradient: AppColors.brandGradient)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _PlayButton extends StatelessWidget {
  final PlayerController player;
  final double size;
  final double iconSize;
  final Gradient? gradient;
  final Color? glowColor;
  final bool? loading;
  final bool? playing;
  const _PlayButton({required this.player, this.size = 42, this.iconSize = 26, this.gradient, this.glowColor, this.loading, this.playing});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: player.togglePlayPause,
      pressedScale: 0.9,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: gradient ?? AppColors.brandGradient,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: glowColor ?? const Color(0x339278E8), blurRadius: 12, offset: const Offset(0, 4))],
        ),
        child: (loading ?? player.isLoading)
            ? Padding(
                padding: EdgeInsets.all(size * 0.28),
                child: const CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : Icon(
                (playing ?? player.isPlaying) ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
                size: iconSize,
              ),
      ),
    );
  }
}

class _TogetherBanner extends StatelessWidget {
  final ListenTogetherController together;
  final VoidCallback onTap;
  const _TogetherBanner({required this.together, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [AppColors.accent.withOpacity(0.16), AppColors.accentWarm.withOpacity(0.10)]),
        ),
        child: Row(
          children: [
            Icon(Icons.podcasts_rounded, size: 13, color: AppColors.accentDeep),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                together.bannerText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.accentDeep),
              ),
            ),
            Text('进入房间', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.accentDeep)),
            Icon(Icons.chevron_right_rounded, size: 15, color: AppColors.accentDeep),
          ],
        ),
      ),
    );
  }
}

/// Leftmost queue entry: tap or left-swipe opens the playback queue drawer.
class _QueueSwipeButton extends StatefulWidget {
  final VoidCallback onTap;
  final Widget child;
  const _QueueSwipeButton({required this.onTap, required this.child});

  @override
  State<_QueueSwipeButton> createState() => _QueueSwipeButtonState();
}

class _QueueSwipeButtonState extends State<_QueueSwipeButton> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onHorizontalDragStart: (_) => _dx = 0,
      onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
      onHorizontalDragEnd: (d) {
        final shouldOpen = _dx < -24 || d.velocity.pixelsPerSecond.dx < -220;
        _dx = 0;
        if (shouldOpen) widget.onTap();
      },
      onHorizontalDragCancel: () => _dx = 0,
      child: widget.child,
    );
  }
}
