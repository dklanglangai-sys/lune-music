import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../services/settings_controller.dart';
import '../utils/formatters.dart';
import '../widgets/batch_favorite.dart';
import '../widgets/collection_sheets.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/mini_player.dart';
import '../widgets/scan_folders.dart';
import '../widgets/sort_selector.dart';
import '../widgets/track_actions.dart';
import '../widgets/track_row.dart' show EqBars;
import 'now_playing_screen.dart';

// ---------------------------------------------------------------- Palette
// The local music page intentionally keeps a fixed dark, immersive look
// (#080A12 / electric blue / neon purple / cyan) regardless of the app theme.
class _Lib {
  // Lune 2.0 moonlight tokens (kept as a fixed immersive dark page).
  static const bg = Color(0xFF090A10);
  static const surface = Color(0xFF11131C);
  static const blue = Color(0xFF9B83F5);
  static const purple = Color(0xFF7858D8);
  static const cyan = Color(0xFFA9C9F5);
  static const text = Color(0xFFF5F4FA);
  static const sub = Color(0xFFA0A1B0);
  static const faint = Color(0xFF686B7B);
  static const glass = Color(0x10FFFFFF);
  static const stroke = Color(0x1CFFFFFF);
  static const strokeStrong = Color(0x2EFFFFFF);
  static const brandGradient = LinearGradient(colors: [Color(0xFF9B83F5), Color(0xFF7858D8)]);
  static const playGradient = LinearGradient(colors: [Color(0xFF9B83F5), Color(0xFFA9C9F5)]);
  static const currentGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0x269B83F5), Color(0x1F7858D8)],
  );
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> with SingleTickerProviderStateMixin {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _searchFocused = false;
  int _tab = 0;
  String _query = '';
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  // Memoised sort/group results so scroll rebuilds and unrelated notifications
  // never re-sort the whole library.
  int _cacheKey = -1;
  List<Track> _cachedSongs = const [];
  List<AlbumGroup> _cachedAlbums = const [];
  List<ArtistGroup> _cachedArtists = const [];

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (_searchFocused != _searchFocus.hasFocus) {
      setState(() => _searchFocused = _searchFocus.hasFocus);
    }
  }

  @override
  void dispose() {
    _searchFocus.removeListener(_onFocusChanged);
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _importFiles() async {
    final library = context.read<LibraryController>();
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.audio,
        withData: false,
      );
      if (result == null) return;
      final paths = result.files.map((f) => f.path).whereType<String>().toList();
      if (paths.isEmpty) {
        if (mounted) showLuneSnack(context, '没有选择可读取的音频文件', error: true);
        return;
      }
      final added = await library.importFiles(paths);
      if (mounted) {
        showLuneSnack(context, added > 0 ? '已导入 $added 首歌曲到曲库' : '这些歌曲已经在曲库里了', success: added > 0);
      }
    } catch (e) {
      if (mounted) showLuneSnack(context, '导入失败：$e', error: true);
    }
  }

  Future<void> _rescan() async {
    final library = context.read<LibraryController>();
    await library.rescanAll();
    if (mounted) showLuneSnack(context, '曲库已刷新', success: true, icon: Icons.refresh_rounded);
  }

  void _updateCache(LibraryController library, SettingsController settings) {
    final key = Object.hash(
      library.tracksRevision,
      settings.localSongSort,
      settings.albumSort,
      settings.artistSort,
      _query,
    );
    if (key == _cacheKey) return;
    _cacheKey = key;

    final sorted = library.sortedSongs(settings.localSongSort);
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) {
      _cachedSongs = sorted;
    } else {
      _cachedSongs = sorted.where((t) {
        return t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q) ||
            t.album.toLowerCase().contains(q) ||
            t.fileName.toLowerCase().contains(q);
      }).toList(growable: false);
    }

    final albumGroups = library.sortedAlbums(settings.albumSort);
    _cachedAlbums = q.isEmpty
        ? albumGroups
        : albumGroups.where((a) => a.title.toLowerCase().contains(q) || a.artist.toLowerCase().contains(q)).toList(growable: false);

    final artistGroups = library.sortedArtists(settings.artistSort);
    _cachedArtists = q.isEmpty
        ? artistGroups
        : artistGroups.where((a) => a.name.toLowerCase().contains(q)).toList(growable: false);
  }

  double _sidePadding(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    const maxContent = 860.0;
    if (w > maxContent) return (w - maxContent) / 2 + 8;
    return w >= 700 ? 28 : 16;
  }

  void _enterSelection() {
    setState(() {
      _selectionMode = true;
      _selectedIds.clear();
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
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
    final settings = context.watch<SettingsController>();
    final player = context.read<PlayerController>();
    _updateCache(library, settings);
    final side = _sidePadding(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: _Lib.bg,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: _Lib.bg,
        body: Stack(
          children: [
            const Positioned.fill(child: _BackdropGlow()),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _rescan,
                      color: _Lib.cyan,
                      backgroundColor: _Lib.surface,
                      child: CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildTopBar(context, library, settings),
                                  if (library.isScanning) ...[
                                    const SizedBox(height: 12),
                                    _ScanningBanner(message: library.scanMessage),
                                  ],
                                  const SizedBox(height: 16),
                                  _buildSearchBar(),
                                  const SizedBox(height: 16),
                                  if (_selectionMode)
                                    _SelectionBar(
                                      selectedCount: _selectedIds.length,
                                      allSelected: _cachedSongs.isNotEmpty && _cachedSongs.every((t) => _selectedIds.contains(t.id)),
                                      onToggleAll: () => _toggleAll(_cachedSongs),
                                      onCancel: _exitSelection,
                                      onConfirm: () async {
                                        await addSelectedToFavorites(context, _cachedSongs, _selectedIds);
                                        if (!mounted) return;
                                        _exitSelection();
                                      },
                                    )
                                  else
                                    _PlayAllButton(
                                      onTap: _cachedSongs.isEmpty ? null : () => player.playQueue(_cachedSongs, startIndex: 0),
                                    ),
                                  const SizedBox(height: 16),
                                  _CategoryTabs(
                                    tab: _tab,
                                    onChanged: (v) {
                                      if (_tab == v) return;
                                      setState(() {
                                        _tab = v;
                                        if (_selectionMode) {
                                          _selectionMode = false;
                                          _selectedIds.clear();
                                        }
                                      });
                                    },
                                  ),
                                  const SizedBox(height: 14),
                                  _buildSortRow(context, settings, library),
                                  const SizedBox(height: 10),
                                ],
                              ),
                            ),
                          ),
                          if (library.localCount == 0)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(side, 18, side, 0),
                                child: _EmptyLibrary(
                                  onImport: _importFiles,
                                  onScan: () => showScanFoldersSheet(context),
                                ),
                              ),
                            )
                          else
                            _TabFadeSliver(
                              tabKey: _tab,
                              slivers: _tab == 0
                                  ? _songSlivers(context, _cachedSongs, side)
                                  : (_tab == 1
                                      ? _albumSlivers(context, _cachedAlbums, side)
                                      : _artistSlivers(context, _cachedArtists, side)),
                            ),
                          const SliverToBoxAdapter(child: SizedBox(height: 28)),
                        ],
                      ),
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: MiniPlayer(onOpen: () => openNowPlaying(context), forceDark: true),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------- Top bar
  Widget _buildTopBar(BuildContext context, LibraryController library, SettingsController settings) {
    return Row(
      children: [
        if (Navigator.of(context).canPop())
          _GlassIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: '返回',
            onTap: () => Navigator.of(context).maybePop(),
          )
        else
          const SizedBox(width: 44),
        const SizedBox(width: 10),
        const _WaveformBadge(),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '本地音乐',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: _Lib.text, letterSpacing: 0.2, height: 1.15),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: const BoxDecoration(color: _Lib.cyan, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x8CA9C9F5), blurRadius: 6)]),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      library.localCount == 0
                          ? '把喜欢的音乐带在身边'
                          : '${library.localCount} 首歌曲 · ${formatDurationLong(library.totalDuration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _Lib.sub, height: 1.3),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (_selectionMode)
          _BrandPillButton(
            label: '完成',
            icon: Icons.check_rounded,
            onTap: _exitSelection,
          )
        else ...[
          if (_tab == 0 && _cachedSongs.isNotEmpty)
            _GlassIconButton(
              icon: Icons.checklist_rounded,
              tooltip: '管理 / 批量选择',
              onTap: _enterSelection,
            ),
          const SizedBox(width: 8),
          _BrandPillButton(
            label: '导入',
            icon: Icons.add_rounded,
            onTap: _importFiles,
          ),
        ],
      ],
    );
  }

  // --------------------------------------------------------------- Search
  Widget _buildSearchBar() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      height: 50,
      decoration: BoxDecoration(
        color: _searchFocused ? const Color(0x1A168BFF) : _Lib.glass,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _searchFocused ? _Lib.blue : _Lib.stroke, width: _searchFocused ? 1.4 : 1),
        boxShadow: _searchFocused
            ? const [BoxShadow(color: Color(0x409B83F5), blurRadius: 20, spreadRadius: -2, offset: Offset(0, 4))]
            : const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: TextField(
        controller: _search,
        focusNode: _searchFocus,
        onChanged: (v) => setState(() => _query = v),
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: _Lib.text),
        cursorColor: _Lib.cyan,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: '在本地曲库中搜索歌曲、歌手或专辑',
          hintStyle: const TextStyle(fontSize: 13.5, color: _Lib.faint, fontWeight: FontWeight.w500),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 14, right: 8),
            child: Icon(Icons.search_rounded, size: 21, color: _Lib.cyan),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 42),
          suffixIcon: _query.isEmpty
              ? null
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _search.clear();
                    setState(() => _query = '');
                  },
                  child: const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: Icon(Icons.cancel_rounded, size: 18, color: _Lib.faint),
                  ),
                ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }

  // ----------------------------------------------------------- Sort row
  Widget _buildSortRow(BuildContext context, SettingsController settings, LibraryController library) {
    final (String countLabel, Widget sortButton) = switch (_tab) {
      0 => (
          '${_cachedSongs.length} 首歌曲',
          SortMenuButton<LocalSongSort>(
            dark: true,
            tooltip: '歌曲排序',
            selected: settings.localSongSort,
            options: LocalSongSort.values.map((s) => (s, s.label)).toList(),
            onChanged: settings.setLocalSongSort,
          ),
        ),
      1 => (
          '${_cachedAlbums.length} 张专辑',
          SortMenuButton<AlbumSort>(
            dark: true,
            tooltip: '专辑排序',
            selected: settings.albumSort,
            options: AlbumSort.values.map((s) => (s, s.label)).toList(),
            onChanged: settings.setAlbumSort,
          ),
        ),
      _ => (
          '${_cachedArtists.length} 位歌手',
          SortMenuButton<ArtistSort>(
            dark: true,
            tooltip: '歌手排序',
            selected: settings.artistSort,
            options: ArtistSort.values.map((s) => (s, s.label)).toList(),
            onChanged: settings.setArtistSort,
          ),
        ),
    };

    final canSelectAll = _tab == 0 && _cachedSongs.isNotEmpty;
    final allSelected = canSelectAll && _cachedSongs.every((t) => _selectedIds.contains(t.id));
    return Row(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: canSelectAll
              ? () {
                  if (!_selectionMode) {
                    setState(() {
                      _selectionMode = true;
                      _selectedIds
                        ..clear()
                        ..addAll(_cachedSongs.map((t) => t.id));
                    });
                  } else {
                    _toggleAll(_cachedSongs);
                  }
                }
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canSelectAll) ...[
                Icon(
                  _selectionMode && allSelected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                  size: 20,
                  color: _selectionMode && allSelected ? _Lib.cyan : _Lib.faint,
                ),
                const SizedBox(width: 7),
              ],
              Text(
                countLabel,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _Lib.sub, letterSpacing: 0.1),
              ),
            ],
          ),
        ),
        const Spacer(),
        sortButton,
      ],
    );
  }

  // ------------------------------------------------------------ Song list
  List<Widget> _songSlivers(BuildContext context, List<Track> tracks, double side) {
    if (tracks.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 26, side, 0),
            child: _DarkEmptyState(
              icon: Icons.search_off_rounded,
              title: '没有找到匹配的歌曲',
              message: '换一个关键词，或者清空搜索条件看看全部曲库。',
            ),
          ),
        ),
      ];
    }
    final player = context.read<PlayerController>();
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: side - (side > 30 ? 8 : 2)),
        sliver: SliverList.separated(
          itemCount: tracks.length,
          itemBuilder: (context, i) {
            final t = tracks[i];
            return _LibrarySongRow(
              track: t,
              index: i,
              selectionMode: _selectionMode,
              selected: _selectedIds.contains(t.id),
              onTap: _selectionMode ? () => _toggleSelection(t.id) : () => unawaited(player.playTrackKeepQueue(t)),
              onToggle: () => _toggleSelection(t.id),
              onMore: () => showTrackActions(context, t),
            );
          },
          separatorBuilder: (context, _) => const SizedBox(height: 4),
        ),
      ),
    ];
  }

  // --------------------------------------------------------- Album grid
  List<Widget> _albumSlivers(BuildContext context, List<AlbumGroup> albums, double side) {
    if (albums.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 26, side, 0),
            child: _DarkEmptyState(
              icon: Icons.album_outlined,
              title: '没有找到匹配的专辑',
              message: '试试搜索其他关键词。',
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: side),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.crossAxisExtent;
            final cols = w >= 820 ? 4 : (w >= 560 ? 3 : 2);
            const spacing = 16.0;
            final cardWidth = (w - spacing * (cols - 1)) / cols;
            final cardHeight = cardWidth + 52;
            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 18,
                crossAxisSpacing: spacing,
                childAspectRatio: cardWidth / cardHeight,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _AlbumCard(album: albums[i], size: cardWidth),
                childCount: albums.length,
                addAutomaticKeepAlives: false,
              ),
            );
          },
        ),
      ),
    ];
  }

  // -------------------------------------------------------- Artist grid
  List<Widget> _artistSlivers(BuildContext context, List<ArtistGroup> artists, double side) {
    if (artists.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 26, side, 0),
            child: _DarkEmptyState(
              icon: Icons.person_search_outlined,
              title: '没有找到匹配的歌手',
              message: '试试搜索其他关键词。',
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: side),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.crossAxisExtent;
            final cols = w >= 780 ? 4 : (w >= 520 ? 3 : 2);
            const spacing = 12.0;
            final cardWidth = (w - spacing * (cols - 1)) / cols;
            const cardHeight = 78.0;
            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                childAspectRatio: cardWidth / cardHeight,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _ArtistCard(artist: artists[i]),
                childCount: artists.length,
                addAutomaticKeepAlives: false,
              ),
            );
          },
        ),
      ),
    ];
  }
}


// ---------------------------------------------------------------- Backdrop
class _BackdropGlow extends StatelessWidget {
  const _BackdropGlow();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          const DecoratedBox(decoration: BoxDecoration(color: _Lib.bg), child: SizedBox.expand()),
          Positioned(
            top: -120,
            right: -110,
            child: Container(
              width: 320,
              height: 320,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [Color(0x407858D8), Color(0x1F168BFF), Color(0x00080A12)], stops: [0, 0.55, 1]),
              ),
            ),
          ),
          Positioned(
            top: 60,
            left: -140,
            child: Container(
              width: 280,
              height: 280,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [Color(0x2E9B83F5), Color(0x00080A12)], stops: [0, 1]),
              ),
            ),
          ),
          Positioned(
            bottom: -160,
            left: -80,
            child: Container(
              width: 360,
              height: 360,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [Color(0x2E00D5FF), Color(0x00080A12)], stops: [0, 1]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ Header bits
class _GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  const _GlassIconButton({required this.icon, this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final button = ScaleTap(
      onTap: onTap,
      pressedScale: 0.9,
      child: Container(
        width: 42,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _Lib.glass,
          shape: BoxShape.circle,
          border: Border.all(color: _Lib.stroke),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 4))],
        ),
        child: Icon(icon, size: 21, color: _Lib.text),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class _WaveformBadge extends StatelessWidget {
  const _WaveformBadge();

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (rect) => _Lib.brandGradient.createShader(rect),
      child: const Icon(Icons.graphic_eq_rounded, size: 30, color: Colors.white),
    );
  }
}

class _BrandPillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  const _BrandPillButton({required this.label, required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.94,
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          gradient: _Lib.brandGradient,
          borderRadius: BorderRadius.circular(21),
          boxShadow: const [BoxShadow(color: Color(0x529B83F5), blurRadius: 18, spreadRadius: -2, offset: Offset(0, 6))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: Colors.white),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.2)),
          ],
        ),
      ),
    );
  }
}

class _ScanningBanner extends StatelessWidget {
  final String message;
  const _ScanningBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0x1F168BFF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x409B83F5)),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(strokeWidth: 2, color: _Lib.cyan),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message.isEmpty ? '正在扫描曲库…' : message,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _Lib.text),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ Play all CTA
class _PlayAllButton extends StatefulWidget {
  final VoidCallback? onTap;
  const _PlayAllButton({this.onTap});

  @override
  State<_PlayAllButton> createState() => _PlayAllButtonState();
}

class _PlayAllButtonState extends State<_PlayAllButton> with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800))..repeat();
  bool _pressed = false;

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: AnimatedScale(
            scale: _pressed ? 0.97 : 1,
            duration: const Duration(milliseconds: 110),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
              onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
              onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
              onTap: widget.onTap,
              child: Opacity(
                opacity: enabled ? 1 : 0.45,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [BoxShadow(color: Color(0x4D9B83F5), blurRadius: 24, spreadRadius: -3, offset: Offset(0, 8))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const DecoratedBox(
                        decoration: BoxDecoration(gradient: _Lib.playGradient),
                      ),
                      // Subtle moving light sweep.
                      AnimatedBuilder(
                        animation: _shimmer,
                        builder: (context, _) {
                          final t = _shimmer.value;
                          return FractionalTranslation(
                            translation: Offset(-0.9 + t * 2.2, 0),
                            child: Transform.rotate(
                              angle: -0.35,
                              child: Container(
                                width: 46,
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(colors: [Color(0x00FFFFFF), Color(0x40FFFFFF), Color(0x00FFFFFF)]),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.play_arrow_rounded, size: 24, color: Colors.white),
                            SizedBox(width: 6),
                            Text('播放全部', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.4)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- Selection
class _SelectionBar extends StatelessWidget {
  final int selectedCount;
  final bool allSelected;
  final VoidCallback onToggleAll;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  const _SelectionBar({
    required this.selectedCount,
    required this.allSelected,
    required this.onToggleAll,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _Lib.glass,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x389B83F5)),
        boxShadow: const [BoxShadow(color: Color(0x1F9B83F5), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggleAll,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(allSelected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: _Lib.cyan),
                const SizedBox(width: 7),
                Text('已选 $selectedCount 首', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _Lib.text)),
              ],
            ),
          ),
          const Spacer(),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onCancel,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text('取消', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _Lib.sub)),
            ),
          ),
          const SizedBox(width: 4),
          ScaleTap(
            onTap: selectedCount == 0 ? null : onConfirm,
            pressedScale: 0.94,
            child: Opacity(
              opacity: selectedCount == 0 ? 0.45 : 1,
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(gradient: _Lib.brandGradient, borderRadius: BorderRadius.circular(18)),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.favorite_rounded, size: 15, color: Colors.white),
                    SizedBox(width: 5),
                    Text('加入我喜欢', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white)),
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

// ----------------------------------------------------------- Category Tabs
class _CategoryTabs extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onChanged;
  const _CategoryTabs({required this.tab, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    const items = [
      (0, '歌曲', Icons.music_note_rounded),
      (1, '专辑', Icons.album_rounded),
      (2, '歌手', Icons.mic_none_rounded),
    ];
    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _Lib.glass,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: _Lib.stroke),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(item.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: tab == item.$1 ? _Lib.brandGradient : null,
                    borderRadius: BorderRadius.circular(19),
                    boxShadow: tab == item.$1
                        ? const [
                            BoxShadow(color: Color(0x3D9B83F5), blurRadius: 16, spreadRadius: -3, offset: Offset(0, 4)),
                            BoxShadow(color: Color(0x2E7858D8), blurRadius: 14, spreadRadius: -4, offset: Offset(0, 2)),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(item.$3, size: 17, color: tab == item.$1 ? Colors.white : _Lib.sub),
                      const SizedBox(width: 5),
                      Text(
                        item.$2,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: tab == item.$1 ? FontWeight.w800 : FontWeight.w600,
                          color: tab == item.$1 ? Colors.white : _Lib.sub,
                        ),
                      ),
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

// ------------------------------------------------------- Tab fade wrapper
class _TabFadeSliver extends StatefulWidget {
  final Object tabKey;
  final List<Widget> slivers;
  const _TabFadeSliver({required this.tabKey, required this.slivers});

  @override
  State<_TabFadeSliver> createState() => _TabFadeSliverState();
}

class _TabFadeSliverState extends State<_TabFadeSliver> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );

  @override
  void didUpdateWidget(covariant _TabFadeSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabKey != widget.tabKey) {
      _controller.forward(from: 0.25);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => SliverOpacity(
        opacity: _controller.value.clamp(0.0, 1.0),
        sliver: SliverMainAxisGroup(slivers: widget.slivers),
      ),
    );
  }
}

// ------------------------------------------------------------- Song row
class _LibrarySongRow extends StatelessWidget {
  final Track track;
  final int index;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggle;
  final VoidCallback onMore;

  const _LibrarySongRow({
    required this.track,
    required this.index,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onToggle,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final isFav = context.select<LibraryController, bool>((l) => l.isFavorite(track.id));
    final playback = context.select<PlayerController, ({String? id, bool playing, bool loading})>(
      (p) => (
        id: p.current?.id,
        playing: p.isPlaying,
        loading: p.isLoading && p.current?.id == track.id,
      ),
    );
    final isCurrent = playback.id == track.id;

    return ScaleTap(
      onTap: onTap,
      onLongPress: selectionMode ? null : () => showTrackActions(context, track),
      pressedScale: 0.985,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          gradient: isCurrent ? _Lib.currentGradient : null,
          color: isCurrent ? null : (selected ? const Color(0x1F9B83F5) : Colors.transparent),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: isCurrent
                ? const Color(0x529B83F5)
                : (selected ? const Color(0x8C9B83F5) : Colors.transparent),
          ),
          boxShadow: isCurrent
              ? const [
                  BoxShadow(color: Color(0x2E9B83F5), blurRadius: 20, spreadRadius: -4, offset: Offset(0, 6)),
                  BoxShadow(color: Color(0x1F7858D8), blurRadius: 18, spreadRadius: -6, offset: Offset(0, 4)),
                ]
              : null,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Center(
                child: selectionMode
                    ? Icon(
                        selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        size: 21,
                        color: selected ? _Lib.cyan : _Lib.faint,
                      )
                    : (isCurrent
                        ? EqBars(color: playback.playing ? _Lib.cyan : _Lib.blue, size: 18)
                        : Text(
                            '${index + 1}'.padLeft(2, '0'),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _Lib.faint),
                          )),
              ),
            ),
            const SizedBox(width: 6),
            _SongCover(track: track, isCurrent: isCurrent, loading: playback.loading, playing: playback.playing),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: isCurrent ? _Lib.cyan : _Lib.text,
                            height: 1.25,
                          ),
                        ),
                      ),
                      if (isFav) ...[
                        const SizedBox(width: 5),
                        const Icon(Icons.favorite_rounded, size: 12, color: _Lib.purple),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    track.displayArtist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: _Lib.sub, height: 1.25),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatDuration(track.duration),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: _Lib.faint,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 2),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onMore,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.more_horiz_rounded, size: 21, color: _Lib.sub),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SongCover extends StatelessWidget {
  final Track track;
  final bool isCurrent;
  final bool loading;
  final bool playing;
  const _SongCover({required this.track, required this.isCurrent, required this.loading, required this.playing});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: isCurrent ? const Color(0x40A9C9F5) : const Color(0x40000000),
            blurRadius: isCurrent ? 14 : 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CoverArt(track: track, size: 50, radius: 16),
            if (isCurrent)
              Container(
                color: const Color(0x4D080A12),
                alignment: Alignment.center,
                child: loading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: _Lib.cyan),
                      )
                    : Icon(
                        playing ? Icons.graphic_eq_rounded : Icons.pause_rounded,
                        size: 18,
                        color: _Lib.cyan,
                      ),
              ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isCurrent ? const Color(0x96A9C9F5) : _Lib.stroke,
                    width: isCurrent ? 1.4 : 1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- Album card
class _AlbumCard extends StatelessWidget {
  final AlbumGroup album;
  final double size;
  const _AlbumCard({required this.album, required this.size});

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    return ScaleTap(
      onTap: () => showAlbumDetail(context, album),
      pressedScale: 0.97,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              CoverArt(track: album.representative, size: size, radius: 22, shadow: true),
              Positioned(
                right: 10,
                bottom: 10,
                child: ScaleTap(
                  onTap: () => player.playQueue(album.tracks, startIndex: 0),
                  pressedScale: 0.88,
                  child: Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: _Lib.brandGradient,
                      boxShadow: const [BoxShadow(color: Color(0x529B83F5), blurRadius: 14, offset: Offset(0, 5))],
                    ),
                    child: const Icon(Icons.play_arrow_rounded, size: 22, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _Lib.text, height: 1.25),
          ),
          const SizedBox(height: 3),
          Text(
            '${album.artist} · ${album.tracks.length} 首',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _Lib.sub, height: 1.25),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ Artist card
class _ArtistCard extends StatelessWidget {
  final ArtistGroup artist;
  const _ArtistCard({required this.artist});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: () => showArtistDetail(context, artist),
      pressedScale: 0.97,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
        decoration: BoxDecoration(
          color: _Lib.glass,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _Lib.stroke),
          boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 14, offset: Offset(0, 6))],
        ),
        child: Row(
          children: [
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0x407858D8), width: 1.4),
              ),
              padding: const EdgeInsets.all(2),
              child: ClipOval(child: CoverArt(track: artist.representative, size: 46, radius: 23)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _Lib.text, height: 1.2),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${artist.tracks.length} 首歌曲',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: _Lib.sub, height: 1.2),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, size: 19, color: _Lib.faint),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- Empty states
class _EmptyLibrary extends StatelessWidget {
  final VoidCallback onImport;
  final VoidCallback onScan;
  const _EmptyLibrary({required this.onImport, required this.onScan});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
      decoration: BoxDecoration(
        color: _Lib.glass,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: _Lib.stroke),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0x2E9B83F5), Color(0x2E7858D8)],
              ),
              border: Border.all(color: const Color(0x407858D8)),
            ),
            child: const Icon(Icons.library_music_rounded, size: 34, color: _Lib.cyan),
          ),
          const SizedBox(height: 16),
          const Text('曲库里还没有音乐', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _Lib.text)),
          const SizedBox(height: 8),
          const Text(
            '导入手机或电脑里的 MP3、FLAC、M4A 等音频文件，Lune 会自动读取标题、歌手、专辑与封面。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.55, color: _Lib.sub),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _BrandPillButton(label: '导入音乐', icon: Icons.add_rounded, onTap: onImport),
              const SizedBox(width: 10),
              _OutlineGlassButton(label: '扫描目录', icon: Icons.folder_open_rounded, onTap: onScan),
            ],
          ),
        ],
      ),
    );
  }
}

class _DarkEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  const _DarkEmptyState({required this.icon, required this.title, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      decoration: BoxDecoration(
        color: _Lib.glass,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _Lib.stroke),
      ),
      child: Column(
        children: [
          Icon(icon, size: 38, color: _Lib.faint),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _Lib.text)),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, height: 1.5, color: _Lib.sub)),
        ],
      ),
    );
  }
}

class _OutlineGlassButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  const _OutlineGlassButton({required this.label, required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      onTap: onTap,
      pressedScale: 0.95,
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: _Lib.glass,
          borderRadius: BorderRadius.circular(21),
          border: Border.all(color: _Lib.strokeStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: _Lib.text),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _Lib.text)),
          ],
        ),
      ),
    );
  }
}
