import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/app_lifecycle_service.dart';
import '../services/library_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/collection_sheets.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/lune_logo.dart';
import '../widgets/queue_drawer.dart';
import '../widgets/mini_player.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'discover_screen.dart';
import 'now_playing_screen.dart';
import 'playlists_screen.dart';
import 'profile_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'sources_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;
  // Tabs are built lazily: only the pages the user has actually opened are
  // constructed, keeping the first frame light and startup fast.
  final Set<int> _visitedTabs = {0};

  void _go(int index) {
    if (_tab == index) return;
    setState(() {
      _visitedTabs.add(index);
      _tab = index;
    });
  }

  Future<void> _openPlayer() => openNowPlaying(context);

  void _openPlaylist(String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailScreen(playlistId: id, onExplore: () => _go(2)),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          onOpenSources: () {
            Navigator.of(context).maybePop();
            _openSources();
          },
        ),
      ),
    );
  }

  void _openSources() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SourcesScreen()));
  }

  void _openDiscover() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DiscoverScreen(onOpenSources: _openSources)));
  }

  void _openLibrary() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LibraryScreen()));
  }

  void _openPlaylists() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlaylistsScreen(onOpenPlaylist: _openPlaylist)));
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 1000;

    final pages = [
      _visitedTabs.contains(0)
          ? HomeScreen(
              onNavigate: _go,
              onOpenPlaylist: _openPlaylist,
              onOpenDiscover: _openDiscover,
              onOpenSources: _openSources,
              onOpenLibrary: _openLibrary,
              onOpenPlaylists: _openPlaylists,
            )
          : const SizedBox.shrink(),
      _visitedTabs.contains(1)
          ? SearchScreen(onOpenSources: _openSources, onOpenDiscover: _openDiscover)
          : const SizedBox.shrink(),
      _visitedTabs.contains(2)
          ? ProfileScreen(
              onOpenSources: _openSources,
              onOpenSettings: _openSettings,
              onOpenLibrary: _openLibrary,
              onOpenPlaylists: _openPlaylists,
              onOpenFavorites: () => _openPlaylist('favorites'),
            )
          : const SizedBox.shrink(),
    ];
    final content = _GestureNav(
      tab: _tab,
      onNavigate: _go,
      onOpenQueue: () => openQueueDrawer(context),
      child: IndexedStack(index: _tab, children: pages),
    );

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // Back on the main page keeps the app alive in the background so
        // playback and the notification continue until the user swipes it away.
        unawaited(AppBackgroundService.moveToBackground());
      },
      child: wide ? _buildWideShell(content) : _buildCompactShell(content),
    );
  }

  Widget _buildWideShell(Widget content) {
    return Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Row(
            children: [
              _Sidebar(tab: _tab, onSelect: _go, onOpenPlaylist: _openPlaylist, onOpenSettings: _openSettings),
              Expanded(
                child: Column(
                  children: [
                    Expanded(child: content),
                    MiniPlayer(onOpen: _openPlayer, wide: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
  }

  Widget _buildCompactShell(Widget content) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(child: content),
            MiniPlayer(onOpen: _openPlayer),
            _BottomNav(tab: _tab, onSelect: _go),
          ],
        ),
      ),
    );
  }
}

class _NavDestination {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  const _NavDestination(this.icon, this.activeIcon, this.label);
}

const _destinations = [
  _NavDestination(Icons.home_outlined, Icons.home_rounded, '首页'),
  _NavDestination(Icons.search_rounded, Icons.search_rounded, '搜索'),
  _NavDestination(Icons.person_outline_rounded, Icons.person_rounded, '我的'),
];

class _Sidebar extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onSelect;
  final ValueChanged<String> onOpenPlaylist;
  final VoidCallback onOpenSettings;

  const _Sidebar({
    required this.tab,
    required this.onSelect,
    required this.onOpenPlaylist,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    return Container(
      width: 238,
      padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
      decoration: BoxDecoration(
        color: AppColors.bg,
        border: Border(right: BorderSide(color: AppColors.lineSoft)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 22),
            child: Row(
              children: [
                const LuneLogo(size: 40, radius: 12, shadow: true),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Lune', style: AppText.h2.copyWith(fontSize: 21, letterSpacing: -0.4)),
                    Text('LOCAL MUSIC', style: AppText.label.copyWith(fontSize: 9, letterSpacing: 1.2, color: AppColors.faint)),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 10, bottom: 8),
            child: Text('浏览', style: AppText.label.copyWith(fontSize: 11)),
          ),
          ...List.generate(_destinations.length, (i) {
            final d = _destinations[i];
            final active = tab == i;
            const String? badge = null;
            return Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: _SidebarNavItem(
                icon: active ? d.activeIcon : d.icon,
                label: d.label,
                active: active,
                badge: badge,
                onTap: () => onSelect(i),
              ),
            );
          }),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 6, 8),
            child: Row(
              children: [
                Expanded(child: Text('我的歌单', style: AppText.label.copyWith(fontSize: 11))),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => createPlaylistFlow(context),
                  child: Padding(
                    padding: EdgeInsets.all(3),
                    child: Icon(Icons.add_rounded, size: 17, color: AppColors.sub),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _SidebarPlaylistItem(
                  name: '我喜欢的音乐',
                  icon: Icons.favorite_rounded,
                  iconColor: AppColors.accent,
                  iconBg: AppColors.accentSoft,
                  onTap: () => onOpenPlaylist('favorites'),
                ),
                ...library.playlists.map((pl) {
                  final tracks = library.playlistTracks(pl.id);
                  return _SidebarPlaylistItem(
                    name: pl.name,
                    cover: tracks.isNotEmpty ? CoverArt(track: tracks.first, size: 28, radius: 8) : null,
                    icon: Icons.queue_music_rounded,
                    iconColor: AppColors.purple,
                    iconBg: AppColors.purpleSoft,
                    onTap: () => onOpenPlaylist(pl.id),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _SidebarNavItem(icon: Icons.settings_outlined, label: '设置', active: false, onTap: onOpenSettings),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line.withOpacity(0.7)),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(9)),
                  child: Icon(Icons.library_music_rounded, size: 16, color: AppColors.accent),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${library.localCount} 首本地歌曲', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft, fontSize: 12)),
                      const SizedBox(height: 1),
                      Text(formatDurationLong(library.totalDuration), style: AppText.caption.copyWith(fontSize: 11, color: AppColors.sub)),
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
}

class _SidebarNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final String? badge;
  final VoidCallback onTap;
  const _SidebarNavItem({required this.icon, required this.label, required this.active, this.badge, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.98,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? AppColors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          boxShadow: active ? AppShadows.soft : null,
          border: active ? Border.all(color: AppColors.line.withOpacity(0.6)) : null,
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: active ? AppColors.accent : AppColors.sub),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? AppColors.ink : AppColors.inkSoft,
                ),
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(color: active ? AppColors.accentSoft : AppColors.fill, borderRadius: BorderRadius.circular(8)),
                child: Text(badge!, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: active ? AppColors.accent : AppColors.sub)),
              ),
          ],
        ),
      ),
    );
  }
}

class _SidebarPlaylistItem extends StatelessWidget {
  final String name;
  final Widget? cover;
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final VoidCallback onTap;
  const _SidebarPlaylistItem({
    required this.name,
    this.cover,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            cover ??
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(8)),
                  child: Icon(icon, size: 15, color: iconColor),
                ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onSelect;
  const _BottomNav({required this.tab, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.navBar,
        border: Border(top: BorderSide(color: AppColors.lineSoft)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
          child: Row(
            children: List.generate(_destinations.length, (i) {
              final d = _destinations[i];
              final active = tab == i;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(i),
                  child: Tooltip(
                    message: d.label,
                    child: Semantics(
                      label: d.label,
                      selected: active,
                      button: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOut,
                            width: 44,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: active ? AppColors.accentSoft : Colors.transparent,
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: Icon(
                              active ? d.activeIcon : d.icon,
                              size: 23,
                              color: active ? AppColors.accent : AppColors.sub,
                            ),
                          ),
                          const SizedBox(height: 3),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOut,
                            width: active ? 5 : 0,
                            height: 4,
                            decoration: BoxDecoration(
                              color: AppColors.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// Resolved horizontal swipe action for the main shell.
enum ShellGestureAction { none, openQueue, goHome, goSearch, goProfile }

/// Pure gesture decision so the navigation rules are easy to test:
/// - 首页：左滑 → 搜索；右滑 → 打开播放队列（播放列表）
/// - 搜索页：左滑 → 我的；右滑 → 首页
/// - 我的页：左滑 → 无响应；右滑 → 搜索
/// - 最左侧边缘左滑（任意页面）→ 播放队列抽屉
ShellGestureAction resolveShellGesture({
  required int tab,
  required double dragDx,
  required double velocityDx,
  required double startX,
}) {
  final fromLeftEdge = startX <= 28;
  final movedLeft = dragDx < -56 || velocityDx < -350;
  final movedRight = dragDx > 56 || velocityDx > 350;
  if (movedLeft && fromLeftEdge) return ShellGestureAction.openQueue;
  if (movedLeft) {
    if (tab == 0) return ShellGestureAction.goSearch;
    if (tab == 1) return ShellGestureAction.goProfile;
    return ShellGestureAction.none;
  }
  if (movedRight) {
    if (tab == 0) return ShellGestureAction.openQueue;
    if (tab == 1) return ShellGestureAction.goHome;
    if (tab == 2) return ShellGestureAction.goSearch;
  }
  return ShellGestureAction.none;
}

class _GestureNav extends StatefulWidget {
  final int tab;
  final ValueChanged<int> onNavigate;
  final VoidCallback onOpenQueue;
  final Widget child;
  const _GestureNav({
    required this.tab,
    required this.onNavigate,
    required this.onOpenQueue,
    required this.child,
  });

  @override
  State<_GestureNav> createState() => _GestureNavState();
}

class _GestureNavState extends State<_GestureNav> {
  double _dx = 0;
  double _startX = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (d) {
        _dx = 0;
        _startX = d.globalPosition.dx;
      },
      onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
      onHorizontalDragEnd: (d) {
        final action = resolveShellGesture(
          tab: widget.tab,
          dragDx: _dx,
          velocityDx: d.velocity.pixelsPerSecond.dx,
          startX: _startX,
        );
        _dx = 0;
        switch (action) {
          case ShellGestureAction.openQueue:
            widget.onOpenQueue();
          case ShellGestureAction.goHome:
            widget.onNavigate(0);
          case ShellGestureAction.goSearch:
            widget.onNavigate(1);
          case ShellGestureAction.goProfile:
            widget.onNavigate(2);
          case ShellGestureAction.none:
            break;
        }
      },
      onHorizontalDragCancel: () => _dx = 0,
      child: widget.child,
    );
  }
}
