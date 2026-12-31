import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_info.dart';
import '../models/app_settings.dart';
import '../services/atomic_island_service.dart';
import '../services/cache_manager.dart';
import '../services/download_controller.dart';
import '../services/error_log_service.dart';
import '../services/library_controller.dart';
import '../services/listen_together_controller.dart';
import '../services/media_session_service.dart';
import '../services/online_controller.dart';
import '../services/settings_controller.dart';
import '../services/source_controller.dart';
import '../services/stats_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/lune_logo.dart';
import '../widgets/scan_folders.dart';
import '../widgets/server_config.dart';
import 'about_screen.dart';
import 'widget_settings_screen.dart';
import 'appearance_screen.dart';
import 'blacklist_screen.dart';
import 'desktop_lyric_screen.dart';
import 'download_history_screen.dart';
import 'downloads_screen.dart';
import 'equalizer_screen.dart';
import 'error_log_screen.dart';
import 'listen_together_screen.dart';
import 'mini_player_settings_screen.dart';
import 'lyric_animation_screen.dart';
import 'recent_plays_screen.dart';
import 'share_center_screen.dart';

class SettingsScreen extends StatelessWidget {
  final VoidCallback onOpenSources;
  const SettingsScreen({super.key, required this.onOpenSources});

  @override
  Widget build(BuildContext context) {
    final sources = context.watch<SourceController>();
    final library = context.watch<LibraryController>();
    final stats = context.watch<ListeningStatsController>();
    final settings = context.watch<SettingsController>();
    final download = context.watch<DownloadController>();
    final cache = context.watch<CacheManager>();
    final online = context.watch<OnlineController>();
    final together = context.watch<ListenTogetherController>();
    final padding = pagePadding(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 780,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconCircleButton(icon: Icons.arrow_back_rounded, size: 40, tooltip: '返回', onTap: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 12),
                    Text('设置', style: AppText.h3),
                    const Spacer(),
                    _ThemeQuickToggle(),
                  ],
                ),
                const SizedBox(height: 18),
                _brandCard(context, library, sources, online),
                const SizedBox(height: 24),

                // -------------------------------------------------- Appearance
                _groupTitle('外观'),
                _group([
                  _ActionRow(
                    icon: Icons.palette_outlined,
                    color: AppColors.purple,
                    title: '主题与外观',
                    subtitle: settings.activeCustomTheme != null
                        ? '自定义主题「${settings.activeCustomTheme!.name}」· 点击进入二级页面设置主题与配色'
                        : '${settings.themeMode.label} · ${accentById(settings.accentId).label} · 点击进入二级页面设置主题模式与主题色',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const AppearanceScreen()),
                    ),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.play_circle_outline_rounded,
                    color: AppColors.blue,
                    title: '迷你播放器',
                    subtitle:
                        '${settings.miniPlayerStyle.label} · 控件 ${(settings.miniPlayerControlScale * 100).round()}% · 点击进入二级页面实时预览与调节样式和控件大小',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const MiniPlayerSettingsScreen()),
                    ),
                  ),
                ]),
                const SizedBox(height: 24),

                // ---------------------------------------------------- Playback
                _groupTitle('播放'),
                _group([
                  _ActionRow(
                    icon: Icons.timer_outlined,
                    color: AppColors.accent,
                    title: '等待加载秒数',
                    subtitle: '解析外部音乐源最多等待 ${settings.loadTimeoutSeconds} 秒 · 超时会给出提示并支持重试',
                    onTap: () => _pickLoadTimeout(context, settings),
                  ),
                  _divider(),
                  _SwitchRow(
                    icon: Icons.autorenew_rounded,
                    color: AppColors.blue,
                    title: '加载超时自动重试',
                    subtitle: settings.autoRetryOnTimeout
                        ? '已开启 · 超时后自动重新解析一次，仍失败再提示'
                        : '已关闭 · 超时后直接提示，由你手动点击重试',
                    value: settings.autoRetryOnTimeout,
                    onChanged: (v) async {
                      await settings.setAutoRetryOnTimeout(v);
                      if (context.mounted) showLuneSnack(context, v ? '已开启：加载超时后自动重试一次' : '已关闭：加载超时后直接提示');
                    },
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.compare_arrows_rounded,
                    color: AppColors.blue,
                    title: '与其他音乐同时播放时',
                    subtitle: '${settings.interruptionPolicy.label} · ${settings.interruptionPolicy.description}',
                    onTap: () => _pickInterruptionPolicy(context, settings),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.health_and_safety_outlined,
                    color: AppColors.amber,
                    title: '加载 / 播放失败策略',
                    subtitle: '${settings.failurePolicy.label} · ${settings.failurePolicy.description}',
                    onTap: () => _pickFailurePolicy(context, settings),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.auto_awesome_motion_rounded,
                    color: AppColors.purple,
                    title: '沉浸式播放动画',
                    subtitle: '${settings.immersiveAnimationStyle.label} · ${settings.immersiveAnimationStyle.description}',
                    onTap: () => _pickImmersiveAnimation(context, settings),
                  ),
                  _divider(),
                  _SwitchRow(
                    icon: Icons.play_circle_outline_rounded,
                    color: AppColors.accent,
                    title: '打开音乐 App 时默认播放音乐',
                    subtitle: settings.autoPlayOnLaunch
                        ? '已开启 · 启动时自动从上次的位置继续播放'
                        : '已关闭 · 启动后保持暂停，等你手动播放（默认）',
                    value: settings.autoPlayOnLaunch,
                    onChanged: (v) async {
                      await settings.setAutoPlayOnLaunch(v);
                      if (context.mounted) showLuneSnack(context, v ? '已开启：下次打开 App 将自动播放' : '已关闭：打开 App 时不再自动播放', success: true);
                    },
                  ),
                  _divider(),
                  _SwitchRow(
                    icon: Icons.merge_type_rounded,
                    color: AppColors.purple,
                    title: '检测播放队列重复歌曲',
                    subtitle: settings.queueDuplicateCheck
                        ? '已开启 · 按「歌曲名称 + 歌手名称」避免同名同歌手重复入队'
                        : '已关闭 · 允许同名同歌手歌曲重复加入队列',
                    value: settings.queueDuplicateCheck,
                    onChanged: (v) async {
                      await settings.setQueueDuplicateCheck(v);
                      if (context.mounted) showLuneSnack(context, v ? '已开启队列重复检测' : '已关闭队列重复检测', success: true);
                    },
                  ),
                  if (settings.queueDuplicateCheck) ...[
                    _divider(),
                    _ActionRow(
                      icon: Icons.rule_rounded,
                      color: AppColors.accent,
                      title: '重复歌曲处理方式',
                      subtitle: '${settings.queueDuplicatePolicy.label} · ${settings.queueDuplicatePolicy.description}',
                      onTap: () => _pickQueueDuplicatePolicy(context, settings),
                    ),
                  ],
                  _divider(),
                  _ChoiceRow(
                    icon: Icons.high_quality_rounded,
                    color: AppColors.purple,
                    title: 'MusicFree 默认音质',
                    subtitle: '解析播放地址时优先请求的音质',
                    value: sources.defaultMfQuality,
                    options: const [
                      ('low', '低 · low'),
                      ('standard', '标准 · standard'),
                      ('high', '高 · high'),
                      ('super', '极高 · super'),
                    ],
                    onChanged: (v) => sources.updatePreferences(defaultMfQuality: v),
                  ),
                  _divider(),
                  _ChoiceRow(
                    icon: Icons.bolt_rounded,
                    color: const Color(0xFF0E9F8A),
                    title: 'LXMUSIC 播放音质',
                    subtitle: '请求播放地址时优先使用的音质',
                    value: sources.defaultLxQuality,
                    options: const [
                      ('128k', '128k'),
                      ('320k', '320k'),
                      ('flac', 'FLAC 无损'),
                      ('flac24bit', 'FLAC 24bit'),
                    ],
                    onChanged: (v) => sources.updatePreferences(defaultLxQuality: v),
                  ),
                ]),
                const SizedBox(height: 24),

                // ------------------------------------------------- Lyrics & EQ
                _groupTitle('歌词与音效'),
                _group([
                  _NavSwitchRow(
                    icon: Icons.lyrics_rounded,
                    color: AppColors.purple,
                    title: '歌词动画',
                    subtitle: settings.lyricAnimationEnabled
                        ? '已开启 · 当前「${settings.lyricStyle.label}」· 点按查看实时预览'
                        : '已关闭 · 静态歌词 · 点按进入预览与开关',
                    value: settings.lyricAnimationEnabled,
                    onChanged: (v) async {
                      await settings.setLyricAnimationEnabled(v);
                      if (context.mounted) showLuneSnack(context, v ? '已开启歌词动画' : '已关闭歌词动画，播放页改为静态歌词');
                    },
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LyricAnimationScreen())),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.subtitles_rounded,
                    color: AppColors.blue,
                    title: '桌面歌词',
                    subtitle: settings.desktopLyricEnabled
                        ? '已开启 · 最多 ${settings.desktopLyricMaxLines} 行 · 在桌面歌词上拖动可移动、双指捏合可调整大小'
                        : '已关闭 · 可通过状态栏播放卡片的「词」或此处开启，位置与大小在悬浮歌词上直接调整',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DesktopLyricScreen())),
                  ),
                  _divider(),
                  _SwitchRow(
                    icon: Icons.graphic_eq_rounded,
                    color: AppColors.accent,
                    title: '歌曲情绪波动可视化',
                    subtitle: settings.emotionVisualizerEnabled
                        ? '已开启 · 播放页底部显示随旋律跳动的横线波形'
                        : '已关闭 · 开启后在播放页底部显示跳动的横线波形（默认关闭）',
                    value: settings.emotionVisualizerEnabled,
                    onChanged: (v) async {
                      await settings.setEmotionVisualizerEnabled(v);
                      if (context.mounted) showLuneSnack(context, v ? '已开启歌曲情绪波动可视化' : '已关闭歌曲情绪波动可视化');
                    },
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.tune_rounded,
                    color: AppColors.accent,
                    title: '均衡器',
                    subtitle: settings.eqEnabled ? '已开启 · 预设「${settings.eqPresetLabel}」' : '已关闭 · 预设「${settings.eqPresetLabel}」',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EqualizerScreen())),
                  ),
                ]),
                const SizedBox(height: 24),

                // --------------------------------------------- Notification & widget
                _groupTitle('通知与桌面'),
                _group([
                  _SwitchRow(
                    icon: Icons.notifications_active_rounded,
                    color: AppColors.accent,
                    title: '状态栏播放信息',
                    subtitle: settings.mediaNotificationEnabled
                        ? '在通知栏与锁屏显示当前歌曲、封面和播放控制'
                        : '已关闭 · 开启后可在通知栏与锁屏控制播放',
                    value: settings.mediaNotificationEnabled,
                    onChanged: (v) async {
                      final service = MediaSessionService.instance;
                      if (v) {
                        final granted = await service.requestPermission();
                        await settings.setMediaNotificationEnabled(v);
                        if (!granted && context.mounted) {
                          showLuneSnack(context, '未获得通知权限，请在系统设置中允许 Lune 发送通知', error: true);
                        }
                      } else {
                        await settings.setMediaNotificationEnabled(v);
                        await service.clear();
                      }
                    },
                  ),
                  _divider(),
                  _SwitchRow(
                    icon: Icons.bubble_chart_rounded,
                    color: AppColors.blue,
                    title: '原子岛',
                    subtitle: settings.atomicIslandEnabled
                        ? '已开启 · 播放时向系统原子岛 / 实况窗提供歌曲与播放进度（由系统显示）'
                        : '已关闭（默认）· 开启后由系统自带的原子岛 / 实况窗显示播放信息，应用不自行绘制悬浮窗',
                    value: settings.atomicIslandEnabled,
                    onChanged: (v) async {
                      await settings.setAtomicIslandEnabled(v);
                      if (!context.mounted) return;
                      if (v) {
                        final supported = await AtomicIslandService.isSupported();
                        if (!context.mounted) return;
                        showLuneSnack(
                          context,
                          supported
                              ? '已开启原子岛：播放时由系统原子岛 / 实况窗显示'
                              : '已开启原子岛同步：播放信息会发布到系统媒体面板，支持的机型将自动显示',
                          success: true,
                        );
                      } else {
                        showLuneSnack(context, '已关闭原子岛');
                      }
                    },
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.widgets_rounded,
                    color: AppColors.purple,
                    title: '桌面主控件',
                    subtitle:
                        '${settings.widgetStyle.label} · ${settings.widgetCells.$1}×${settings.widgetCells.$2} · 控件 ${(settings.widgetControlScale * 100).round()}%',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const WidgetSettingsScreen()),
                    ),
                  ),
                ]),
                const SizedBox(height: 24),

                // ------------------------------------------------- Online
                _groupTitle('在线服务 · 可选'),
                _group([
                  _ActionRow(
                    icon: Icons.dns_rounded,
                    color: online.isConnected ? AppColors.green : (online.state == ServerConnection.failed ? AppColors.danger : AppColors.sub),
                    title: '服务器地址',
                    subtitle: online.isConfigured
                        ? '${online.statusLabel} · ${online.baseUrl}${online.info != null ? ' · 服务 ${online.info!.version}' : ''}'
                        : '未配置 · 本地功能照常使用，连接后启用歌单分享与一起听',
                    onTap: () => showServerConfigDialog(context),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.link_rounded,
                    color: AppColors.blue,
                    title: '歌单分享与导入',
                    subtitle: '通过服务器链接分享，或导出歌单文件发给好友',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ShareCenterScreen())),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.podcasts_rounded,
                    color: AppColors.accent,
                    title: '一起听',
                    subtitle: together.isActive
                        ? '房间 ${together.code} · ${together.isHost ? '我是房主' : '跟随 ${together.hostName}'}'
                        : (online.isConfigured
                            ? '用当前播放队列创建房间，或输入房间号跟随好友同步播放'
                            : '需先设置服务器地址后启用 · 点按前往配置'),
                    onTap: () => openListenTogether(context),
                  ),
                ]),
                const SizedBox(height: 24),

                // ------------------------------------------------- Storage
                _groupTitle('存储与本地音乐'),
                _group([
                  _ActionRow(
                    icon: Icons.download_rounded,
                    color: AppColors.blue,
                    title: '下载与保存目录',
                    subtitle: download.effectiveDir,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadsScreen())),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.history_rounded,
                    color: AppColors.green,
                    title: '下载记录',
                    subtitle: download.tasks.isEmpty
                        ? '查看已下载歌曲与歌词保存情况'
                        : '共 ${download.tasks.length} 条记录 · ${download.tasks.where((t) => t.hasLyric).length} 首含歌词',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadHistoryScreen())),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.history_rounded,
                    color: AppColors.accent,
                    title: '最近播放',
                    subtitle: stats.recentPlays.isEmpty
                        ? '查看最近听过的歌曲与播放时间'
                        : '共 ${stats.recentPlays.length} 条记录 · 查看最近听过的歌曲与播放时间',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecentPlaysScreen())),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.date_range_rounded,
                    color: AppColors.blue,
                    title: '最近播放保留天数',
                    subtitle: settings.recentPlaysRetentionDays <= 1
                        ? '默认只保留最近 1 天（今天）的记录'
                        : '保留最近 ${settings.recentPlaysRetentionDays} 天的记录',
                    onTap: () => _pickRecentRetention(context, settings, stats),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.sd_storage_rounded,
                    color: const Color(0xFF7C5CFC),
                    title: '歌曲缓存',
                    subtitle: _cacheSubtitle(settings, cache),
                    onTap: () => _showCacheSizeDialog(context, settings, cache),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.folder_open_rounded,
                    color: const Color(0xFF0E9F8A),
                    title: '本地扫描目录',
                    subtitle: '${library.extraFolders.length} 个自定义目录 · 应用音乐库 ${library.countTracksInFolder(library.storage.musicDir.path)} 首',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ScanFoldersScreen())),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.block_rounded,
                    color: AppColors.danger,
                    title: '黑名单',
                    subtitle: library.blacklistCount == 0 ? '还没有拉黑的歌曲' : '${library.blacklistCount} 首已拉黑歌曲 · 不再加入曲库与播放队列',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BlacklistScreen())),
                  ),
                  _divider(),
                  _InfoRow(
                    icon: Icons.library_music_rounded,
                    color: AppColors.accent,
                    title: '本地曲库',
                    trailing: '${library.localCount} 首 · ${formatDurationLong(library.totalDuration)}',
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.refresh_rounded,
                    color: AppColors.green,
                    title: '刷新曲库',
                    subtitle: '重新扫描应用音乐库与 ${library.extraFolders.length} 个自定义扫描目录，自动跳过黑名单',
                    onTap: () => rescanAllFolders(context),
                  ),
                ]),
                const SizedBox(height: 24),

                // ------------------------------------------------- Sources
                _groupTitle('数据源管理'),
                _group([
                  _ActionRow(
                    icon: Icons.hub_rounded,
                    color: AppColors.purple,
                    title: '管理音乐源',
                    subtitle: 'MusicFree ${sources.musicFreeCount} 个 · LXMUSIC ${sources.lxCount} 个 · 已启用 ${sources.enabledCount} 个${sources.sources.where((s) => s.hasError).isNotEmpty ? ' · ${sources.sources.where((s) => s.hasError).length} 个异常' : ''}',
                    onTap: onOpenSources,
                  ),
                  _divider(),
                  _SourcesStatusPanel(sources: sources, onManage: onOpenSources),
                ]),
                const SizedBox(height: 24),

                // ------------------------------------------------- About
                _groupTitle('关于'),
                _group([
                  _ActionRow(
                    icon: Icons.info_outline_rounded,
                    color: AppColors.accent,
                    title: '关于 LuneMusic',
                    subtitle: '版本 ${AppInfo.version} · 代码仓库、系统版本与开源许可',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
                  ),
                  _divider(),
                  _ActionRow(
                    icon: Icons.receipt_long_rounded,
                    color: AppColors.amber,
                    title: '系统日志',
                    subtitle: settings.errorLogEnabled
                        ? '已开启 · 已记录 ${ErrorLogService.instance?.entries.length ?? 0} 条（使用 / 数据源 / 崩溃 / 同步）'
                        : '已关闭（默认）· 可记录系统使用、数据源加载、系统崩溃与同步日志',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ErrorLogScreen())),
                  ),
                  _divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 18, color: AppColors.sub),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '隐私与数据：曲库、歌单、脚本、配置和听歌统计只保存在这台设备上。只有在你配置并连接了伴生服务器后，歌单分享与一起听才会把歌单信息 / 房间播放状态发送到该服务器；未连接时所有本地功能照常可用。',
                            style: TextStyle(fontSize: 12.5, height: 1.55, color: AppColors.sub, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
                const SizedBox(height: 26),
                Center(
                  child: Column(
                    children: [
                      const LuneLogo(size: 38, radius: 12),
                      const SizedBox(height: 8),
                      Text('Lune Music · 本地优先，安静地播放', style: AppText.caption.copyWith(color: AppColors.faint, fontSize: 11.5)),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _brandCard(BuildContext context, LibraryController library, SourceController sources, OnlineController online) {
    final isDark = AppColors.isDark;
    final titleColor = isDark ? Colors.white : AppColors.ink;
    final subColor = isDark ? Colors.white.withOpacity(0.68) : AppColors.sub;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [Color.lerp(AppColors.accentDeep, const Color(0xFF17161F), 0.72)!, const Color(0xFF101118)]
              : const [Color(0xFFFFFFFF), Color(0xFFF3F0FB)],
        ),
        border: Border.all(color: isDark ? AppColors.accent.withOpacity(0.22) : AppColors.line),
        boxShadow: AppShadows.floating,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -46,
            top: -70,
            child: Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [AppColors.accent.withOpacity(isDark ? 0.22 : 0.14), AppColors.accent.withOpacity(0.0)],
                ),
              ),
            ),
          ),
          Row(
            children: [
              LuneLogo(size: 62, radius: 18, shadow: true),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Lune', style: AppText.h2.copyWith(color: titleColor, fontSize: 22, letterSpacing: 0.2)),
                    const SizedBox(height: 4),
                    Text(
                      '本地优先 · 数据源开放 · ${library.localCount} 首歌曲 · ${sources.enabledCount} 个数据源',
                      style: TextStyle(fontSize: 12.5, color: subColor, fontWeight: FontWeight.w500, height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _groupTitle(String text) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Text(text, style: AppText.label.copyWith(fontSize: 12)),
      );

  Widget _group(List<Widget> children) => SoftCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        radius: 20,
        child: Column(children: children),
      );

  Widget _divider() => Padding(
        padding: const EdgeInsets.only(left: 56),
        child: Divider(height: 1, color: AppColors.lineSoft),
      );
}

/// One-tap appearance flip in the settings header: light <-> dark.
class _ThemeQuickToggle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final dark = AppColors.isDark;
    return IconCircleButton(
      icon: dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
      size: 40,
      iconSize: 19,
      tooltip: dark ? '切换到浅色' : '切换到深色',
      onTap: () async {
        final next = dark ? AppThemeMode.light : AppThemeMode.dark;
        await settings.setThemeMode(next);
        if (context.mounted) showLuneSnack(context, '已切换为${next.label}外观');
      },
    );
  }
}

/// Row with a navigation tap and an inline switch (title area opens the page).
class _NavSwitchRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback onTap;

  const _NavSwitchRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 0),
              child: Row(
                children: [
                  _iconBox(icon, color),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppText.caption.copyWith(height: 1.4)),
                  ],
                ),
              ),
            ),
          ),
          Transform.scale(scale: 0.86, child: Switch.adaptive(value: value, onChanged: onChanged)),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
              child: Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String trailing;
  const _InfoRow({required this.icon, required this.color, required this.title, required this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          _iconBox(icon, color),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600))),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              trailing,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: AppText.caption.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _ActionRow({required this.icon, required this.color, required this.title, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            _iconBox(icon, color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppText.caption.copyWith(height: 1.4)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchRow({required this.icon, required this.color, required this.title, required this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          _iconBox(icon, color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle, style: AppText.caption.copyWith(height: 1.4)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Transform.scale(scale: 0.88, child: Switch.adaptive(value: value, onChanged: onChanged)),
        ],
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String value;
  final List<(String, String)> options;
  final ValueChanged<String> onChanged;
  const _ChoiceRow({required this.icon, required this.color, required this.title, required this.subtitle, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final current = options.firstWhere((e) => e.$1 == value, orElse: () => options.first);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          _iconBox(icon, color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle, style: AppText.caption.copyWith(height: 1.4)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            initialValue: value,
            tooltip: '选择$title',
            color: AppColors.surface,
            elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            onSelected: onChanged,
            itemBuilder: (_) => options
                .map((o) => PopupMenuItem<String>(
                      value: o.$1,
                      height: 40,
                      child: Row(
                        children: [
                          Icon(o.$1 == value ? Icons.check_circle_rounded : Icons.circle_outlined, size: 17, color: o.$1 == value ? AppColors.accent : AppColors.faint),
                          const SizedBox(width: 8),
                          Text(o.$2, style: AppText.body.copyWith(fontSize: 14, fontWeight: o.$1 == value ? FontWeight.w700 : FontWeight.w500)),
                        ],
                      ),
                    ))
                .toList(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(10)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(current.$2, style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
                  const SizedBox(width: 2),
                  Icon(Icons.expand_more_rounded, size: 16, color: AppColors.sub),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _iconBox(IconData icon, Color color) {
  return Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(color: color.withOpacity(0.11), borderRadius: BorderRadius.circular(10)),
    child: Icon(icon, size: 18, color: color),
  );
}


Future<void> _pickRecentRetention(BuildContext context, SettingsController settings, ListeningStatsController stats) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) => _OptionSheet<int>(
      title: '最近播放保留天数',
      subtitle: '更早的记录会被自动清理，不在最近播放中显示',
      selected: settings.recentPlaysRetentionDays,
      options: const [1, 2, 3, 5, 7, 14, 30]
          .map((d) => (
                value: d,
                title: d == 1 ? '1 天（默认）' : '$d 天',
                subtitle: d == 1 ? '只显示今天的播放记录' : '显示最近 $d 天内的播放记录',
                icon: d == 1 ? Icons.today_rounded : Icons.date_range_rounded,
              ))
          .toList(),
      onSelected: (v) async {
        await settings.setRecentPlaysRetentionDays(v);
        stats.setRecentRetentionDays(v);
        if (context.mounted) {
          showLuneSnack(context, v == 1 ? '最近播放只保留今天的记录' : '最近播放将保留最近 $v 天的记录', success: true);
        }
      },
    ),
  );
}

Future<void> _pickImmersiveAnimation(BuildContext context, SettingsController settings) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) => _OptionSheet<ImmersiveAnimationStyle>(
      title: '沉浸式播放动画',
      subtitle: '仅作用于沉浸式播放页；默认关闭，界面保持静止',
      selected: settings.immersiveAnimationStyle,
      options: ImmersiveAnimationStyle.values
          .map((s) => (
                value: s,
                title: s.label,
                subtitle: s.description,
                icon: switch (s) {
                  ImmersiveAnimationStyle.off => Icons.block_rounded,
                  ImmersiveAnimationStyle.fade => Icons.gradient_rounded,
                  ImmersiveAnimationStyle.slide => Icons.swipe_rounded,
                  ImmersiveAnimationStyle.zoom => Icons.zoom_in_map_rounded,
                },
              ))
          .toList(),
      onSelected: (v) async {
        await settings.setImmersiveAnimationStyle(v);
        if (context.mounted) showLuneSnack(context, '沉浸式播放动画：${v.label}', success: true);
      },
    ),
  );
}

Future<void> _pickFailurePolicy(BuildContext context, SettingsController settings) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) => _OptionSheet<FailurePolicy>(
      title: '加载 / 播放失败策略',
      subtitle: '任何策略都不会在后台无限重试同一音源',
      selected: settings.failurePolicy,
      options: FailurePolicy.values
          .map((p) => (
                value: p,
                title: p.label,
                subtitle: p.description,
                icon: switch (p) {
                  FailurePolicy.autoSkip => Icons.skip_next_rounded,
                  FailurePolicy.pauseAndPrompt => Icons.pause_circle_outline_rounded,
                  FailurePolicy.stopPlayback => Icons.stop_circle_outlined,
                },
              ))
          .toList(),
      onSelected: (v) async {
        await settings.setFailurePolicy(v);
        if (context.mounted) showLuneSnack(context, '失败策略已设为「${v.label}」', success: true);
      },
    ),
  );
}

Future<void> _pickLoadTimeout(BuildContext context, SettingsController settings) async {
  const presets = [10, 15, 20, 30, 45, 60, 90, 120];
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) => SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(26), boxShadow: AppShadows.floating),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Text('等待加载秒数', style: AppText.h3.copyWith(fontSize: 17)),
            const SizedBox(height: 3),
            Text(
              '解析外部音乐源时最多等待的时间，超时会明确提示并支持重试（$kMinLoadTimeoutSeconds–$kMaxLoadTimeoutSeconds 秒）',
              style: AppText.caption.copyWith(height: 1.4),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final sec in presets)
                  FilterPill(
                    label: '$sec 秒',
                    selected: settings.loadTimeoutSeconds == sec,
                    onTap: () async {
                      await settings.setLoadTimeoutSeconds(sec);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (context.mounted) showLuneSnack(context, '等待加载时间已设为 $sec 秒', success: true);
                    },
                  ),
                FilterPill(
                  label: '自定义…',
                  icon: Icons.edit_outlined,
                  selected: !presets.contains(settings.loadTimeoutSeconds),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    final input = await showTextInputDialog(
                      context,
                      title: '自定义等待加载秒数',
                      message: '可设置 $kMinLoadTimeoutSeconds – $kMaxLoadTimeoutSeconds 秒之间的整数',
                      hint: '例如 30',
                      initialValue: '${settings.loadTimeoutSeconds}',
                      confirmLabel: '保存',
                    );
                    if (input == null) return;
                    final parsed = int.tryParse(input.trim());
                    if (parsed == null || parsed < kMinLoadTimeoutSeconds || parsed > kMaxLoadTimeoutSeconds) {
                      if (context.mounted) {
                        showLuneSnack(context, '请输入 $kMinLoadTimeoutSeconds – $kMaxLoadTimeoutSeconds 之间的整数秒数', error: true);
                      }
                      return;
                    }
                    await settings.setLoadTimeoutSeconds(parsed);
                    if (context.mounted) showLuneSnack(context, '等待加载时间已设为 $parsed 秒', success: true);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _pickInterruptionPolicy(BuildContext context, SettingsController settings) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) => _OptionSheet<InterruptionPolicy>(
      title: '与其他音乐同时播放时',
      subtitle: '当电话、视频或其他音乐 App 开始发声时，Lune 的处理方式',
      selected: settings.interruptionPolicy,
      options: InterruptionPolicy.values
          .map((p) => (
                value: p,
                title: p.label,
                subtitle: p.description,
                icon: switch (p) {
                  InterruptionPolicy.pauseAndResume => Icons.play_circle_outline_rounded,
                  InterruptionPolicy.pauseOnly => Icons.pause_circle_outline_rounded,
                  InterruptionPolicy.duck => Icons.volume_down_rounded,
                },
              ))
          .toList(),
      onSelected: (v) async {
        await settings.setInterruptionPolicy(v);
        if (context.mounted) showLuneSnack(context, '音频冲突策略已设为「${v.label}」', success: true);
      },
    ),
  );
}

Future<void> _pickQueueDuplicatePolicy(BuildContext context, SettingsController settings) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (_) => _OptionSheet<QueueDuplicatePolicy>(
      title: '队列重复歌曲处理',
      subtitle: '检测到「歌曲名称 + 歌手名称」相同时的处理方式',
      selected: settings.queueDuplicatePolicy,
      options: QueueDuplicatePolicy.values
          .map((p) => (
                value: p,
                title: p.label,
                subtitle: p.description,
                icon: switch (p) {
                  QueueDuplicatePolicy.keepNewest => Icons.update_rounded,
                  QueueDuplicatePolicy.keepOldest => Icons.history_rounded,
                  QueueDuplicatePolicy.preferLocal => Icons.library_music_rounded,
                  QueueDuplicatePolicy.ask => Icons.help_outline_rounded,
                },
              ))
          .toList(),
      onSelected: (v) async {
        await settings.setQueueDuplicatePolicy(v);
        if (context.mounted) showLuneSnack(context, '重复歌曲处理已设为「${v.label}」', success: true);
      },
    ),
  );
}

class _OptionSheet<T> extends StatelessWidget {
  final String title;
  final String subtitle;
  final T selected;
  final List<({T value, String title, String subtitle, IconData icon})> options;
  final ValueChanged<T> onSelected;
  const _OptionSheet({required this.title, required this.subtitle, required this.selected, required this.options, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(26), boxShadow: AppShadows.floating),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)))),
            Padding(padding: const EdgeInsets.fromLTRB(8, 14, 8, 2), child: Text(title, style: AppText.h3)),
            Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 6), child: Text(subtitle, style: AppText.caption)),
            ...options.map((o) {
              final active = o.value == selected;
              return InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  Navigator.of(context).pop();
                  onSelected(o.value);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(color: active ? AppColors.accentSoft : AppColors.fill, borderRadius: BorderRadius.circular(12)),
                        child: Icon(o.icon, size: 19, color: active ? AppColors.accent : AppColors.sub),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(o.title, style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(o.subtitle, style: AppText.caption.copyWith(height: 1.4)),
                          ],
                        ),
                      ),
                      Icon(active ? Icons.check_circle_rounded : Icons.circle_outlined, size: 20, color: active ? AppColors.accent : AppColors.faint),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}


/// Runtime status of every data source, shown under Settings → 数据源管理
/// (the home page no longer shows source runtime state).
class _SourcesStatusPanel extends StatelessWidget {
  final SourceController sources;
  final VoidCallback onManage;
  const _SourcesStatusPanel({required this.sources, required this.onManage});

  @override
  Widget build(BuildContext context) {
    final all = sources.sources;
    final enabled = all.where((s) => s.enabled).toList();
    final errors = all.where((s) => s.enabled && s.hasError).toList();
    final mf = all.where((s) => s.format.name == 'musicfree').length;
    final lx = all.where((s) => s.format.name == 'lx').length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconBox(Icons.monitor_heart_outlined, errors.isEmpty ? AppColors.green : AppColors.amber),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('数据源运行状态', style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      '共 ${all.length} 个（MusicFree $mf · LXMUSIC $lx）· 已启用 ${enabled.length} 个${errors.isEmpty ? ' · 全部正常' : ' · ${errors.length} 个异常'}',
                      style: AppText.caption.copyWith(height: 1.4),
                    ),
                  ],
                ),
              ),
              IconCircleButton(
                icon: Icons.tune_rounded,
                size: 32,
                iconSize: 16,
                background: AppColors.fill,
                foreground: AppColors.inkSoft,
                tooltip: '管理数据源',
                onTap: onManage,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (all.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12)),
              child: Text('还没有数据源，点击右上角进入管理页导入 MusicFree 插件或 LXMUSIC 自定义源。', style: AppText.caption.copyWith(height: 1.45)),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: all.map((s) {
                final color = !s.enabled ? AppColors.sub : (s.hasError ? AppColors.amber : AppColors.green);
                final status = !s.enabled ? '已停用' : (s.hasError ? '异常' : '就绪');
                return TagBadge(
                  label: '${s.name} · $status',
                  color: color,
                  icon: s.format.name == 'musicfree' ? Icons.extension_rounded : Icons.bolt_rounded,
                );
              }).toList(),
            ),
          if (errors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '异常：${errors.map((e) => '${e.name}（${e.lastError}）').join('；')}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.amber, fontWeight: FontWeight.w600, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}


String _cacheSubtitle(SettingsController settings, CacheManager cache) {
  final cap = settings.cacheSizeBytes;
  final used = cache.cacheSizeBytes;
  if (cap <= 0) return '已关闭缓存 · 已用 ${formatBytes(used)}';
  return '上限 ${formatBytes(cap)} · 已用 ${formatBytes(used)}';
}

Future<void> _showCacheSizeDialog(BuildContext context, SettingsController settings, CacheManager cache) async {
  final options = <String, int>{
    '关闭缓存': 0,
    '512 MB': 512 * 1024 * 1024,
    '1 GB（默认）': 1024 * 1024 * 1024,
    '2 GB': 2 * 1024 * 1024 * 1024,
    '5 GB': 5 * 1024 * 1024 * 1024,
    '10 GB': 10 * 1024 * 1024 * 1024,
  };
  final current = settings.cacheSizeBytes;
  final selected = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Text('歌曲缓存大小', style: AppText.h3.copyWith(fontSize: 17)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text('缓存在线播放的歌曲，重复播放无需重新下载。超出上限自动清理最早的缓存。', style: AppText.caption.copyWith(height: 1.45)),
          ),
          for (final e in options.entries)
            ListTile(
              dense: true,
              title: Text(e.key),
              trailing: current == e.value ? Icon(Icons.check_rounded, color: AppColors.accent, size: 20) : null,
              onTap: () => Navigator.of(context).pop(e.key),
            ),
          const SizedBox(height: 4),
          ListTile(
            dense: true,
            leading: Icon(Icons.delete_sweep_rounded, color: AppColors.danger, size: 20),
            title: Text('立即清空缓存', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
            subtitle: Text('已缓存 ${formatBytes(cache.cacheSizeBytes)}', style: AppText.caption),
            onTap: () => Navigator.of(context).pop('__clear__'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (selected == null || !context.mounted) return;
  if (selected == '__clear__') {
    await cache.clear();
    if (context.mounted) showLuneSnack(context, '缓存已清空', success: true);
    return;
  }
  final bytes = options[selected];
  if (bytes == null) return;
  await settings.setCacheSizeBytes(bytes);
  if (context.mounted) {
    showLuneSnack(
      context,
      bytes <= 0 ? '已关闭歌曲缓存' : '歌曲缓存上限已设为 ${formatBytes(bytes)}',
      success: true,
    );
  }
}
