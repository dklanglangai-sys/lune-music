import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../models/track.dart';
import '../services/download_controller.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../services/settings_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/lyric_parser.dart';
import '../widgets/animated_lyrics.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/download_actions.dart';
import '../widgets/emotion_visualizer.dart';
import '../widgets/queue_drawer.dart';
import '../widgets/track_actions.dart';
import '../widgets/track_share.dart';

const List<List<Color>> _backdropPalettes = [
  [Color(0xFF9B83F5), Color(0xFF7858D8), Color(0xFF3A2F5E)],
  [Color(0xFFA9C9F5), Color(0xFF78DDF3), Color(0xFF2E3E52)],
  [Color(0xFF8FA8E8), Color(0xFF9B83F5), Color(0xFF232A45)],
  [Color(0xFFC9B8FF), Color(0xFFA9C9F5), Color(0xFF2A2440)],
  [Color(0xFF78DDF3), Color(0xFF9B83F5), Color(0xFF1C2B3A)],
];

Future<void> openNowPlaying(BuildContext context) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 420),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, __, ___) => const NowPlayingScreen(),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(curved),
          child: FadeTransition(opacity: curved, child: child),
        );
      },
    ),
  );
}

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  // Page 0 is the cover page (shown by default); page 1 is the lyrics page to
  // the RIGHT, reached by swiping LEFT on the cover (natural page order).
  final PageController _pageController = PageController(initialPage: 0);
  int _page = 0;
  bool _immersiveApplied = false;
  Timer? _orientationRestore;

  bool get _isPhone => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final immersive = Provider.of<SettingsController>(context).immersivePlayback;
    if (immersive != _immersiveApplied) {
      _immersiveApplied = immersive;
      _applyImmersive(immersive);
    }
  }

  /// Immersive playback: on phones switch to landscape fullscreen; leaving it
  /// restores the system UI and lets the app rotate back to portrait.
  Future<void> _applyImmersive(bool enabled) async {
    _orientationRestore?.cancel();
    if (enabled) {
      if (_isPhone) {
        await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      }
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      if (_isPhone) {
        await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
        _orientationRestore = Timer(const Duration(milliseconds: 650), () {
          if (!mounted || _immersiveApplied) return;
          SystemChrome.setPreferredOrientations(const []);
        });
      }
    }
  }

  Future<void> _toggleImmersive(SettingsController settings) async {
    final next = !settings.immersivePlayback;
    await settings.setImmersivePlayback(next);
    if (!mounted) return;
    showLuneSnack(context, next ? '已开启沉浸式播放：手机上横屏全屏，左侧封面、右侧歌词' : '已退出沉浸式播放');
  }

  @override
  void dispose() {
    _orientationRestore?.cancel();
    if (_immersiveApplied) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      if (_isPhone) SystemChrome.setPreferredOrientations(const []);
    }
    _pageController.dispose();
    super.dispose();
  }

  void _openLyrics() {
    if (_page == 1) return;
    _pageController.animateToPage(1, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  void _backToCover() {
    if (_page == 0) return;
    _pageController.animateToPage(0, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  Future<void> _openQueueSheet(BuildContext context, PlayerController player) {
    return openQueueDrawer(context);
  }

  @override
  Widget build(BuildContext context) {
    // Only rebuild the whole screen when the current track actually changes.
    // Position ticks, play/pause and progress are subscribed independently by
    // the scrubber and control widgets, so the expensive gradient + blur
    // backdrop no longer repaints ~5x/second.
    final track = context.select<PlayerController, Track?>((p) => p.current);
    // 订阅失败与加载状态：点击「重试一次」成功或点击「知道了」后错误卡片立即收起，
    // 不再依赖切换歌曲才重建页面（修复提示框不消失的问题）。
    context.select<PlayerController, String?>((p) => p.error);
    context.select<PlayerController, bool>((p) => p.isLoading);
    final player = context.read<PlayerController>();
    if (track == null) {
      return Scaffold(backgroundColor: AppColors.bg, body: SizedBox.shrink());
    }
    final basePalette = _backdropPalettes[(int.tryParse(md5Hex(track.paletteKey).substring(0, 4), radix: 16) ?? 0) % _backdropPalettes.length];
    // Blend the track palette with the active theme colour so switching the
    // accent visibly re-tints the player backdrop as well.
    final palette = [
      Color.lerp(basePalette[0], AppColors.accent, 0.42)!,
      Color.lerp(basePalette[1], AppColors.accentWarm, 0.34)!,
      Color.lerp(basePalette[2], AppColors.accentSoft, 0.35)!,
    ];
    final dark = AppColors.isDark;
    final tintA = Color.lerp(palette[0], dark ? const Color(0xFF14141B) : const Color(0xFFF7F5F4), dark ? 0.82 : 0.70)!;
    final tintB = Color.lerp(palette[1], dark ? const Color(0xFF0E0E14) : const Color(0xFFF4F4F7), dark ? 0.86 : 0.76)!;

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [tintA, tintB, AppColors.isDark ? const Color(0xFF0B0B10) : const Color(0xFFF7F7F9)],
                  stops: const [0.0, 0.52, 1.0],
                ),
              ),
            ),
          ),
          Positioned(top: -140, right: -110, child: _Glow(color: palette[0].withOpacity(0.34), size: 380)),
          Positioned(bottom: -160, left: -120, child: _Glow(color: palette[1].withOpacity(0.28), size: 420)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: SizedBox(
                height: 150,
                width: double.infinity,
                child: CustomPaint(painter: _WaveBackdropPainter()),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(builder: (context, constraints) {
              final immersive = context.select<SettingsController, bool>((s) => s.immersivePlayback);
              final wide = constraints.maxWidth >= 920 && constraints.maxHeight >= 520;
              if (immersive && _isPhone && constraints.maxWidth > constraints.maxHeight) {
                return _buildImmersive(context, player, track, constraints);
              }
              return wide ? _buildWide(context, player, track, constraints) : _buildCompact(context, player, track, constraints);
            }),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Chrome

  Widget _topBar(BuildContext context, PlayerController player, Track track) {
    final settings = context.watch<SettingsController>();
    final immersive = settings.immersivePlayback;
    return Row(
      children: [
        FrostedIconButton(icon: Icons.arrow_back_rounded, size: 42, onTap: () => Navigator.of(context).maybePop()),
        Expanded(
          child: Column(
            children: [
              Text(immersive ? '沉浸式播放' : '正在播放', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft, letterSpacing: 0.4)),
              const SizedBox(height: 1),
              if (player.isLoading)
                _LoadingStatusText(player: player, local: track.isLocal)
              else
                Text(
                  player.error != null ? '播放遇到问题' : (track.isLocal ? '本地音乐 · Lune' : track.sourceLabel),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(fontSize: 11, color: player.error != null ? Color(0xFFD93A3F) : AppColors.sub),
                ),
            ],
          ),
        ),
        // Lyrics shortcut: a "词" text button that jumps straight to the
        // lyrics page on the right (replaces the left-swipe gesture as a
        // discoverable entry). On the lyrics page it toggles back to the cover.
        GestureDetector(
          onTap: _page == 0 ? _openLyrics : _backToCover,
          child: Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _page == 0 ? AppColors.glass(0.4) : AppColors.accent,
              shape: BoxShape.circle,
            ),
            child: Text(
              '词',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _page == 0 ? AppColors.inkSoft : Colors.white),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: immersive ? '退出沉浸式播放' : '沉浸式播放（手机横屏全屏）',
          child: FrostedIconButton(
            icon: immersive ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
            size: 42,
            onTap: () => _toggleImmersive(settings),
          ),
        ),
      ],
    );
  }

  Widget _artwork(Track track, PlayerController player, double size) {
    final art = track.artworkUrl ?? player.resolved?.artworkUrl;
    return _BreathingCover(track: track, artworkUrl: art, size: size);
  }

  Widget _trackInfo(BuildContext context, PlayerController player, Track track) {
    final library = context.read<LibraryController>();
    final isFav = context.select<LibraryController, bool>((l) => l.isFavorite(track.id));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.h1.copyWith(fontSize: 25, letterSpacing: -0.5)),
              const SizedBox(height: 4),
              Text('${track.displayArtist}  ·  ${track.displayAlbum}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.bodyMuted.copyWith(color: AppColors.inkSoft)),
            ],
          ),
        ),
        const SizedBox(width: 6),
        IconCircleButton(
          icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          size: 38,
          iconSize: 19,
          background: AppColors.glass(0.7),
          foreground: isFav ? AppColors.accent : AppColors.inkSoft,
          tooltip: isFav ? '取消收藏' : '收藏',
          onTap: () => library.toggleFavorite(track),
        ),
        const SizedBox(width: 6),
        IconCircleButton(
          icon: Icons.download_rounded,
          size: 38,
          iconSize: 19,
          background: AppColors.glass(0.7),
          tooltip: track.isLocal ? '导出到文件夹' : '下载到本地',
          onTap: () => showDownloadDialog(context, track),
        ),
        const SizedBox(width: 6),
        IconCircleButton(
          icon: Icons.queue_music_rounded,
          size: 38,
          iconSize: 19,
          background: AppColors.glass(0.7),
          tooltip: '播放队列',
          onTap: () => _openQueueSheet(context, player),
        ),
        if (kTrackShareEnabled) ...[
          const SizedBox(width: 6),
          IconCircleButton(
            icon: Icons.ios_share_rounded,
            size: 38,
            iconSize: 19,
            background: AppColors.glass(0.7),
            tooltip: '分享这首歌',
            onTap: () => showShareTrackSheet(context, track),
          ),
        ],
        const SizedBox(width: 6),
        IconCircleButton(
          icon: Icons.more_horiz_rounded,
          size: 38,
          iconSize: 19,
          background: AppColors.glass(0.7),
          tooltip: '更多',
          onTap: () => showTrackActions(context, track),
        ),
      ],
    );
  }

  Widget _errorCard(PlayerController player) {
    if (player.error == null) return const SizedBox.shrink();
    final policy = player.failurePolicy;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFD0CD)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.error_outline_rounded, size: 18, color: Color(0xFFD93A3F))),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(player.error!, maxLines: 3, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(color: const Color(0xFFB3261E), fontWeight: FontWeight.w700, height: 1.45)),
                    const SizedBox(height: 3),
                    Text('失败策略：${policy.label} · 不会在后台无限重试', style: AppText.caption.copyWith(fontSize: 11, color: const Color(0xFFB3261E).withOpacity(0.72))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _ErrorAction(label: '重试一次', icon: Icons.refresh_rounded, primary: true, onTap: player.retryCurrent),
              if (player.queue.length > 1) ...[
                const SizedBox(width: 8),
                _ErrorAction(label: '下一首', icon: Icons.skip_next_rounded, onTap: player.skipAfterError),
              ],
              const Spacer(),
              GestureDetector(
                onTap: player.dismissError,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Text('知道了', style: AppText.caption.copyWith(color: AppColors.sub, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, PlayerController player, {bool large = true}) {
    final playSize = large ? 70.0 : 58.0;
    // Shuffle / repeat / loop live in the play queue drawer — keep the player
    // controls clean with just previous / play-pause / next.
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Spacer(),
        _CtrlIcon(icon: Icons.skip_previous_rounded, size: large ? 32 : 28, onTap: () => player.previous()),
        const SizedBox(width: 28),
        _PlayPauseButton(player: player, size: playSize),
        const SizedBox(width: 28),
        _CtrlIcon(icon: Icons.skip_next_rounded, size: large ? 32 : 28, onTap: () => player.next()),
        const Spacer(),
      ],
    );
  }

  Widget _frostedPanel({required Widget child, double radius = 28, double opacity = 0.58}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.glass(opacity),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: AppColors.glassBorder),
          ),
          child: child,
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ Compact

  Widget _buildCompact(BuildContext context, PlayerController player, Track track, BoxConstraints constraints) {
    final horizontal = constraints.maxWidth >= 600 ? 34.0 : 20.0;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 0),
          child: KeyedSubtree(key: const ValueKey('np-topbar'), child: _compactTopBar(context, player, track)),
        ),
        Expanded(
          child: PageView(
            controller: _pageController,
            onPageChanged: (i) => setState(() => _page = i),
            // Swiping is opt-in: only the cover artwork accepts a right swipe
            // (and the lyrics page accepts a left swipe back).
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _buildCompactPlayerPage(context, player, track, constraints, horizontal),
              _buildCompactLyricsPage(context, player, track, constraints, horizontal),
            ],
          ),
        ),
      ],
    );
  }

  /// 新版紧凑播放页顶栏：返回按钮 + 居中「歌曲 / 歌词」切换标签 + 沉浸式播放 + 队列按钮。
  Widget _compactTopBar(BuildContext context, PlayerController player, Track track) {
    final immersive = context.select<SettingsController, bool>((s) => s.immersivePlayback);
    return SizedBox(
      height: 46,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconCircleButton(
              icon: Icons.arrow_back_rounded,
              size: 42,
              background: AppColors.glass(0.72),
              tooltip: '返回',
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PlayerTab(label: '歌曲', active: _page == 0, onTap: _backToCover),
              const SizedBox(width: 28),
              _PlayerTab(label: '歌词', active: _page == 1, onTap: _openLyrics),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconCircleButton(
                  icon: immersive ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                  size: 42,
                  background: AppColors.glass(0.72),
                  tooltip: immersive ? '退出沉浸式播放' : '沉浸式播放',
                  onTap: () => _toggleImmersive(context.read<SettingsController>()),
                ),
                const SizedBox(width: 8),
                IconCircleButton(
                  icon: Icons.queue_music_rounded,
                  size: 42,
                  background: AppColors.glass(0.72),
                  tooltip: '播放队列',
                  onTap: () => _openQueueSheet(context, player),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactPlayerPage(BuildContext context, PlayerController player, Track track, BoxConstraints constraints, double horizontal) {
    // 参考图（360×780）比例：顶栏 → 封面 → 歌名/歌手/歌词 → 操作按钮 → 进度条 → 播放控制。
    // 以可用高度为基准等比计算封面大小与各段间距，剩余空间按 3:2:4 分给
    // 「操作按钮→进度条」「进度条→播放控制」「播放控制→底部」三段。
    // 这样封面不会顶在顶栏下方（偏高），底部控制也不会被 Spacer 推到底部（整体下垂），
    // 各段间距在任何屏幕高度下都保持与参考图一致的比例。
    return LayoutBuilder(builder: (context, box) {
      final emotionOn = context.select<SettingsController, bool>((s) => s.emotionVisualizerEnabled);
      final h = box.maxHeight;
      final widthLimit = constraints.maxWidth - horizontal * 2 - 48;
      final extras = (player.error != null ? 138.0 : 0.0) + (emotionOn ? 44.0 : 0.0) + (player.isLoading ? 22.0 : 0.0);
      final s = (h / 660.0).clamp(0.78, 1.12);
      final gapTop = 24.0 * s;
      final gapCoverInfo = 12.0 * s;
      final gapInfoActions = 22.0 * s;
      final minGapActionsScrubber = 14.0 * s;
      final gapScrubberControls = 8.0 * s;
      final bottomMin = 10.0 * s;
      // 固定部分高度估算（不含封面本体）：光环上下各 22、信息区 88、操作按钮 74、
      // 进度条 62、播放控制 58，加上各段最小间距与上下内边距。
      const infoH = 94.0;
      const actionsH = 74.0;
      const scrubberH = 62.0;
      const controlsH = 58.0;
      const verticalPad = 10.0;
      const ringH = 44.0;
      final fixedWithoutArt = verticalPad + gapTop + ringH + gapCoverInfo + infoH + extras + gapInfoActions + actionsH + minGapActionsScrubber + scrubberH + gapScrubberControls + controlsH + bottomMin;
      final ideal = math.min(widthLimit, h * 0.31);
      final maxByHeight = h - fixedWithoutArt;
      final artSize = math.max(92.0, math.min(ideal, maxByHeight)).clamp(92.0, widthLimit.clamp(140.0, 292.0)).toDouble();
      return Padding(
        padding: EdgeInsets.fromLTRB(horizontal, 2, horizontal, 8),
        child: Column(
          children: [
            SizedBox(height: gapTop),
            KeyedSubtree(key: const ValueKey('np-cover'), child: _coverShowcase(track, player, artSize)),
            SizedBox(height: gapCoverInfo),
            _coverInfo(context, player, track),
            SizedBox(height: gapInfoActions),
            KeyedSubtree(key: const ValueKey('np-actions'), child: _playerActionRow(context, player, track)),
            SizedBox(height: minGapActionsScrubber),
            const Spacer(flex: 2),
            KeyedSubtree(key: const ValueKey('np-scrubber'), child: _Scrubber(player: player)),
            SizedBox(height: gapScrubberControls),
            const Spacer(flex: 2),
            KeyedSubtree(key: const ValueKey('np-controls'), child: _controls(context, player, large: false)),
            if (emotionOn) ...[
              const SizedBox(height: 8),
              EmotionVisualizer(playing: player.isPlaying, height: 26),
            ],
            SizedBox(height: bottomMin),
            const Spacer(flex: 5),
          ],
        ),
      );
    });
  }

  /// 封面展示：外圈光环 + 轻微光点，中间为可左滑进入歌词的封面。
  Widget _coverShowcase(Track track, PlayerController player, double artSize) {
    final accent = AppColors.accent;
    return SizedBox(
      width: artSize + 64,
      height: artSize + 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: artSize + 44,
            height: artSize + 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: accent.withOpacity(0.18), width: 1.4),
            ),
          ),
          Container(
            width: artSize + 22,
            height: artSize + 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withOpacity(0.07),
            ),
          ),
          Positioned(
            top: 2,
            right: 4,
            child: _sparkleDot(7, accent.withOpacity(0.35)),
          ),
          Positioned(
            bottom: 6,
            left: 2,
            child: _sparkleDot(5, AppColors.accentWarm.withOpacity(0.45)),
          ),
          _CoverSwipeArea(
            onSwipeLeft: _openLyrics,
            child: _artwork(track, player, artSize),
          ),
        ],
      ),
    );
  }

  Widget _sparkleDot(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );

  /// 歌名、歌手（含 HQ 标识）、当前歌词预览、加载状态与错误卡片。
  Widget _coverInfo(BuildContext context, PlayerController player, Track track) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppText.h1.copyWith(fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -0.5),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                track.displayArtist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.body.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
              ),
            ),
            if (!track.isLocal) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.accent.withOpacity(0.35)),
                ),
                child: Text('HQ', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.accentDeep, letterSpacing: 0.4)),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        _CurrentLyricPreview(player: player, fallback: track.displayAlbum),
        if (player.isLoading) ...[
          const SizedBox(height: 4),
          _LoadingStatusText(player: player, local: track.isLocal),
        ],
        _errorCard(player),
      ],
    );
  }

  /// 四个圆形操作按钮：喜欢 / 下载 / 队列 / 更多（单曲分享已取消，不再显示）。
  Widget _playerActionRow(BuildContext context, PlayerController player, Track track) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _FavoriteActionCircle(track: track),
        _DownloadActionCircle(track: track),
        _ActionCircle(
          icon: Icons.queue_music_rounded,
          label: '队列',
          onTap: () => _openQueueSheet(context, player),
        ),
        _ActionCircle(
          icon: Icons.more_horiz_rounded,
          label: '更多',
          onTap: () => showTrackActions(context, track),
        ),
      ],
    );
  }

  Widget _buildCompactLyricsPage(BuildContext context, PlayerController player, Track track, BoxConstraints constraints, double horizontal) {
    final lyricOn = context.select<SettingsController, bool>((s) => s.lyricAnimationEnabled);
    final style = context.select<SettingsController, LyricAnimationStyle>((s) => s.lyricStyle);
    return _BackSwipeArea(
      onSwipeRight: _backToCover,
      child: Padding(
      padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 8),
      child: Column(
        children: [
          Row(
            children: [
              CoverArt(track: track, artworkUrl: track.artworkUrl ?? player.resolved?.artworkUrl, size: 38, radius: 10),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14)),
                    Text(
                      lyricOn
                          ? '歌词 · ${style.label} · ${style.supportsTapSeek ? '点击定位' : '纯展示'}'
                          : '歌词 · 静态显示（动画已关闭）',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.swipe_right_rounded, size: 15, color: AppColors.faint),
                  const SizedBox(width: 4),
                  Text('右滑返回封面', style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(child: _frostedPanel(child: AnimatedLyricsView(player: player))),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: _Scrubber(player: player, compact: true),
          ),
          _controls(context, player, large: false),
        ],
      ),
      ),
    );
  }

  // ---------------------------------------------------------------- Immersive

  /// Phone landscape fullscreen layout: cover + controls on the left, lyrics
  /// on the right.
  Widget _buildImmersive(BuildContext context, PlayerController player, Track track, BoxConstraints constraints) {
    final lyricOn = context.select<SettingsController, bool>((s) => s.lyricAnimationEnabled);
    final style = context.select<SettingsController, LyricAnimationStyle>((s) => s.lyricStyle);
    final emotionOn = context.select<SettingsController, bool>((s) => s.emotionVisualizerEnabled);
    final artSize = (constraints.maxHeight * 0.52).clamp(108.0, 220.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(
        children: [
          _topBar(context, player, track),
          const SizedBox(height: 4),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 5,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _artwork(track, player, artSize),
                        const SizedBox(height: 10),
                        _trackInfo(context, player, track),
                        const SizedBox(height: 2),
                        _Scrubber(player: player, compact: true),
                        _controls(context, player, large: false),
                        _errorCard(player),
                        if (emotionOn) ...[
                          const SizedBox(height: 8),
                          EmotionVisualizer(playing: player.isPlaying, height: 24),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            Icon(Icons.lyrics_rounded, size: 17, color: AppColors.inkSoft),
                            const SizedBox(width: 7),
                            Text('歌词 · ${lyricOn ? style.label : '静态歌词'}', style: AppText.h3.copyWith(fontSize: 14.5)),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: () => _openQueueSheet(context, player),
                              icon: const Icon(Icons.queue_music_rounded, size: 15),
                              label: Text('队列 ${player.queue.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.inkSoft,
                                backgroundColor: Colors.white.withOpacity(0.65),
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Expanded(child: _frostedPanel(child: AnimatedLyricsView(player: player))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------------- Wide

  Widget _buildWide(BuildContext context, PlayerController player, Track track, BoxConstraints constraints) {
    final lyricOn = context.select<SettingsController, bool>((s) => s.lyricAnimationEnabled);
    final style = context.select<SettingsController, LyricAnimationStyle>((s) => s.lyricStyle);
    final lyricLabel = lyricOn ? style.label : '静态歌词';
    final artSize = (constraints.maxHeight * 0.44).clamp(210.0, 360.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 18, 40, 26),
      child: Column(
        children: [
          _topBar(context, player, track),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 5,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Column(
                      children: [
                        _artwork(track, player, artSize),
                        const SizedBox(height: 24),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: Column(
                            children: [
                              _trackInfo(context, player, track),
                              const SizedBox(height: 12),
                              _Scrubber(player: player),
                              const SizedBox(height: 4),
                              _controls(context, player),
                              _errorCard(player),
                              if (context.select<SettingsController, bool>((s) => s.emotionVisualizerEnabled)) ...[
                                const SizedBox(height: 14),
                                EmotionVisualizer(playing: player.isPlaying, height: 30),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 28),
                Expanded(
                  flex: 5,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            children: [
                              Icon(Icons.lyrics_rounded, size: 19, color: AppColors.inkSoft),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('歌词 · $lyricLabel', style: AppText.h3.copyWith(fontSize: 16)),
                                    const SizedBox(height: 1),
                                    Text(lyricOn ? style.description : '歌词动画已关闭，仅保留静态高亮', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5)),
                                  ],
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _openQueueSheet(context, player),
                                icon: const Icon(Icons.queue_music_rounded, size: 16),
                                label: Text('队列 ${player.queue.length}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.inkSoft,
                                  backgroundColor: Colors.white.withOpacity(0.65),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Expanded(child: _frostedPanel(child: AnimatedLyricsView(player: player))),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Scales the artwork down slightly while paused. Self-subscribes to playback
/// state so the breathing animation runs without rebuilding the whole screen.
class _BreathingCover extends StatelessWidget {
  final Track track;
  final String? artworkUrl;
  final double size;
  const _BreathingCover({required this.track, this.artworkUrl, required this.size});

  @override
  Widget build(BuildContext context) {
    final isPlaying = context.select<PlayerController, bool>((p) => p.isPlaying);
    return AnimatedScale(
      scale: isPlaying ? 1.0 : 0.965,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      child: CoverArt(track: track, artworkUrl: artworkUrl, size: size, radius: size * 0.075, shadow: true),
    );
  }
}

/// Detects a left swipe starting on the album artwork only, opening the lyrics.
class _CoverSwipeArea extends StatefulWidget {
  final VoidCallback onSwipeLeft;
  final Widget child;
  const _CoverSwipeArea({required this.onSwipeLeft, required this.child});

  @override
  State<_CoverSwipeArea> createState() => _CoverSwipeAreaState();
}

class _CoverSwipeAreaState extends State<_CoverSwipeArea> {
  double _dx = 0;
  double _pull = 0;

  void _reset() {
    if (_dx != 0 || _pull != 0) {
      setState(() {
        _dx = 0;
        _pull = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        _dx = 0;
        _pull = 0;
      },
      onHorizontalDragUpdate: (d) {
        // Use delta.dx directly: primaryDelta can be null while the vertical
        // scroll view competes for the gesture, which silently disabled the
        // swipe entirely.
        _dx += d.delta.dx;
        // Follow a leftward (open-lyrics) drag with a gentle rubber band so
        // the user sees the artwork respond immediately.
        final nextPull = _dx < 0 ? (_dx * 0.18).clamp(-26.0, 0.0) : 0.0;
        if ((nextPull - _pull).abs() > 0.4) setState(() => _pull = nextPull);
      },
      onHorizontalDragEnd: (d) {
        final velocity = d.velocity.pixelsPerSecond.dx;
        final shouldOpen = _dx < -48 || velocity < -220;
        _reset();
        if (shouldOpen) widget.onSwipeLeft();
      },
      onHorizontalDragCancel: _reset,
      child: Transform.translate(
        offset: Offset(_pull, 0),
        child: widget.child,
      ),
    );
  }
}

/// Detects a right swipe on the lyrics page to return to the cover page.
class _BackSwipeArea extends StatefulWidget {
  final VoidCallback onSwipeRight;
  final Widget child;
  const _BackSwipeArea({required this.onSwipeRight, required this.child});

  @override
  State<_BackSwipeArea> createState() => _BackSwipeAreaState();
}

class _BackSwipeAreaState extends State<_BackSwipeArea> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _dx = 0,
      onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
      onHorizontalDragEnd: (d) {
        final velocity = d.velocity.pixelsPerSecond.dx;
        final shouldBack = _dx > 48 || velocity > 220;
        _dx = 0;
        if (shouldBack) widget.onSwipeRight();
      },
      onHorizontalDragCancel: () => _dx = 0,
      child: widget.child,
    );
  }
}

class _Glow extends StatelessWidget {
  final Color color;
  final double size;
  const _Glow({required this.color, required this.size});
  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [color, color.withOpacity(0.0)])),
      ),
    );
  }
}

class _CtrlIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final VoidCallback? onTap;
  const _CtrlIcon({required this.icon, this.size = 22, this.onTap});
  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.88,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        child: Icon(icon, size: size, color: AppColors.inkSoft),
      ),
    );
  }
}

/// The central play/pause button. Self-subscribes to playback state so its
/// icon flips without rebuilding the rest of the player screen.
class _PlayPauseButton extends StatelessWidget {
  final PlayerController player;
  final double size;
  const _PlayPauseButton({required this.player, required this.size});

  @override
  Widget build(BuildContext context) {
    final isPlaying = context.select<PlayerController, bool>((p) => p.isPlaying);
    final isLoading = context.select<PlayerController, bool>((p) => p.isLoading);
    return ScaleTap(
      onTap: player.togglePlayPause,
      pressedScale: 0.92,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: AppColors.brandGradient,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: AppColors.accent.withOpacity(0.38), blurRadius: 22, offset: const Offset(0, 9))],
        ),
        child: isLoading
            ? Padding(padding: EdgeInsets.all(size * 0.3), child: const CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white))
            : Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: size * 0.56),
      ),
    );
  }
}

/// Live waiting indicator shown while a track is loading: elapsed seconds
/// against the configured timeout budget, and an explicit hint while the
/// automatic retry after a timeout is running.
class _LoadingStatusText extends StatefulWidget {
  final PlayerController player;
  final bool local;
  const _LoadingStatusText({required this.player, required this.local});

  @override
  State<_LoadingStatusText> createState() => _LoadingStatusTextState();
}

class _LoadingStatusTextState extends State<_LoadingStatusText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final budget = p.loadTimeout.inSeconds;
    final started = p.loadingStartedAt;
    final elapsed = started == null ? 0 : DateTime.now().difference(started).inSeconds;
    final String text;
    if (p.loadRetrying) {
      text = '加载超时，正在自动重试… ${elapsed.clamp(0, 99)}s';
    } else if (widget.local) {
      text = '正在加载本地音乐…';
    } else {
      text = '正在加载音源… ${elapsed.clamp(0, budget)}s / 最多等待 $budget 秒';
    }
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.caption.copyWith(fontSize: 11, color: AppColors.accentDeep, fontWeight: FontWeight.w600),
    );
  }
}

class _ErrorAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;
  const _ErrorAction({required this.label, required this.icon, required this.onTap, this.primary = false});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: primary ? const Color(0xFFD93A3F) : Colors.white.withOpacity(0.8),
          borderRadius: BorderRadius.circular(11),
          border: primary ? null : Border.all(color: const Color(0xFFFFD0CD)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: primary ? Colors.white : const Color(0xFFB3261E)),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primary ? Colors.white : const Color(0xFFB3261E))),
          ],
        ),
      ),
    );
  }
}

class _Scrubber extends StatefulWidget {
  final PlayerController player;
  final bool compact;
  const _Scrubber({required this.player, this.compact = false});

  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    // Self-subscribe so position ticks rebuild only the scrubber, not the
    // whole player screen.
    final player = context.watch<PlayerController>();
    final totalMs = player.duration.inMilliseconds;
    final value = _dragValue ?? player.progress;
    final shownPosition = _dragValue != null && totalMs > 0 ? Duration(milliseconds: (totalMs * _dragValue!).round()) : player.position;
    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.5,
            activeTrackColor: AppColors.accent,
            inactiveTrackColor: AppColors.fillStrong,
            thumbColor: AppColors.accent,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: widget.compact ? 5.5 : 6.5, elevation: 2),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            overlayColor: AppColors.accent.withOpacity(0.14),
            trackShape: const RoundedRectSliderTrackShape(),
          ),
          child: Slider(
            value: value.clamp(0.0, 1.0),
            onChanged: totalMs <= 0 ? null : (v) => setState(() => _dragValue = v),
            onChangeEnd: (v) async {
              await player.seekFraction(v);
              if (mounted) setState(() => _dragValue = null);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatDuration(shownPosition),
                style: AppText.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: _dragValue != null ? AppColors.accent : AppColors.sub,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(formatDuration(player.duration), style: AppText.caption.copyWith(fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
        ),
      ],
    );
  }
}

/// 「歌曲 / 歌词」顶部切换标签（当前项加粗并带渐变下划线）。
class _PlayerTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _PlayerTab({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              style: TextStyle(
                fontSize: 16,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? AppColors.ink : AppColors.sub,
              ),
              child: Text(label),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: active ? 24 : 0,
              height: 3,
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 播放页圆形操作按钮：图标 + 下方文字标签。
class _ActionCircle extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;
  const _ActionCircle({required this.icon, required this.label, required this.onTap, this.active = false, this.activeColor});

  @override
  Widget build(BuildContext context) {
    final tint = activeColor ?? AppColors.accent;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: active ? tint.withOpacity(0.14) : AppColors.glass(0.72),
              shape: BoxShape.circle,
              border: Border.all(color: active ? tint.withOpacity(0.45) : AppColors.glassBorder),
              boxShadow: AppShadows.soft,
            ),
            child: Icon(icon, size: 23, color: active ? tint : AppColors.inkSoft),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: active ? tint : AppColors.sub,
            ),
          ),
        ],
      ),
    );
  }
}

/// 自订阅收藏状态的「已喜欢 / 喜欢」按钮，单独重建不影响整页。
class _FavoriteActionCircle extends StatelessWidget {
  final Track track;
  const _FavoriteActionCircle({required this.track});

  @override
  Widget build(BuildContext context) {
    final isFav = context.select<LibraryController, bool>((l) => l.isFavorite(track.id));
    final library = context.read<LibraryController>();
    return _ActionCircle(
      icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      label: isFav ? '已喜欢' : '喜欢',
      active: isFav,
      activeColor: const Color(0xFFE5487A),
      onTap: () => library.toggleFavorite(track),
    );
  }
}

/// 封面下方的一行当前歌词预览：跟随播放进度切换，只重建自身。
class _CurrentLyricPreview extends StatefulWidget {
  final PlayerController player;
  final String fallback;
  const _CurrentLyricPreview({required this.player, required this.fallback});

  @override
  State<_CurrentLyricPreview> createState() => _CurrentLyricPreviewState();
}

class _CurrentLyricPreviewState extends State<_CurrentLyricPreview> {
  String? _raw;
  String? _trans;
  List<LyricLine> _lines = const [];

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    if (player.lyric != _raw || player.translation != _trans) {
      _raw = player.lyric;
      _trans = player.translation;
      _lines = parseLyric(_raw, translation: _trans);
    }
    String text;
    if (_lines.isEmpty) {
      text = widget.fallback.trim().isEmpty ? '暂无歌词' : widget.fallback;
    } else {
      final idx = activeLyricIndex(_lines, player.position).clamp(0, _lines.length - 1);
      text = _lines[idx].text.trim().isEmpty ? widget.fallback : _lines[idx].text.trim();
    }
    return SizedBox(
      height: 22,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: Text(
          text,
          key: ValueKey(text),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppText.caption.copyWith(fontSize: 13, color: AppColors.sub, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }
}

/// 播放页底部的柔和波浪装饰背景。
class _WaveBackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final accent = AppColors.accent;
    final warm = AppColors.accentWarm;

    final p1 = Path()
      ..moveTo(0, h * 0.55)
      ..quadraticBezierTo(w * 0.28, h * 0.25, w * 0.55, h * 0.52)
      ..quadraticBezierTo(w * 0.82, h * 0.78, w, h * 0.42)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      p1,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent.withOpacity(AppColors.isDark ? 0.16 : 0.10), warm.withOpacity(AppColors.isDark ? 0.10 : 0.06)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    final p2 = Path()
      ..moveTo(0, h * 0.78)
      ..quadraticBezierTo(w * 0.35, h * 0.58, w * 0.62, h * 0.80)
      ..quadraticBezierTo(w * 0.85, h * 0.96, w, h * 0.72)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      p2,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [warm.withOpacity(AppColors.isDark ? 0.12 : 0.08), accent.withOpacity(AppColors.isDark ? 0.08 : 0.05)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
  }

  @override
  bool shouldRepaint(covariant _WaveBackdropPainter oldDelegate) => false;
}

/// 自订阅下载状态的下载按钮：下载完成后切换为「已下载」图标与文案，
/// 下载进行中显示进度样式，点击仍会先经过去重提示。
class _DownloadActionCircle extends StatelessWidget {
  final Track track;
  const _DownloadActionCircle({required this.track});

  @override
  Widget build(BuildContext context) {
    final download = context.watch<DownloadController>();
    final library = context.watch<LibraryController>();
    if (track.isLocal) {
      return _ActionCircle(
        icon: Icons.file_copy_rounded,
        label: '导出',
        onTap: () => showDownloadDialog(context, track),
      );
    }
    final downloaded = download.isDownloaded(track, library);
    if (downloaded) {
      return _ActionCircle(
        icon: Icons.check_circle_rounded,
        label: '已下载',
        active: true,
        activeColor: AppColors.green,
        onTap: () => showLuneSnack(
          context,
          '「${track.title}」已下载到本地，播放时会优先使用本地文件',
          success: true,
          icon: Icons.download_done_rounded,
        ),
      );
    }
    final active = download.tasks.any((t) => t.isUnfinished && DownloadController.sameSong(t.track, track));
    if (active) {
      return _ActionCircle(
        icon: Icons.downloading_rounded,
        label: '下载中',
        active: true,
        activeColor: AppColors.accent,
        onTap: () => showDownloadDialog(context, track),
      );
    }
    return _ActionCircle(
      icon: Icons.download_rounded,
      label: '下载',
      onTap: () => showDownloadDialog(context, track),
    );
  }
}
