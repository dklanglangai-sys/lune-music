import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_controller.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'cover_art.dart';
import 'track_row.dart';

Future<void> showAlbumDetail(BuildContext context, AlbumGroup album) async {
  final player = context.read<PlayerController>();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (ctx) => _CollectionSheet(
      cover: CoverArt(track: album.representative, size: 112, radius: 20, shadow: true),
      title: album.title,
      subtitle: '专辑 · ${album.artist}',
      meta: '${album.tracks.length} 首歌曲 · ${formatDurationLong(album.totalDuration)}',
      tracks: album.tracks,
      onUse: () {
        Navigator.of(ctx).pop();
        player.playQueue(album.tracks, startIndex: 0);
        showLuneSnack(context, '已将「${album.title}」设为播放队列', success: true);
      },
    ),
  );
}

Future<void> showArtistDetail(BuildContext context, ArtistGroup artist) async {
  final player = context.read<PlayerController>();
  final sorted = List<Track>.from(artist.tracks)..sort((a, b) => a.album.compareTo(b.album));
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (ctx) => _CollectionSheet(
      cover: ClipOval(child: CoverArt(track: sorted.first, size: 104, radius: 52, shadow: true)),
      title: artist.name,
      subtitle: '歌手',
      meta: '${artist.tracks.length} 首歌曲',
      tracks: sorted,
      onUse: () {
        Navigator.of(ctx).pop();
        player.playQueue(sorted, startIndex: 0);
        showLuneSnack(context, '已将「${artist.name}」设为播放队列', success: true);
      },
    ),
  );
}

class _CollectionSheet extends StatelessWidget {
  final Widget cover;
  final String title;
  final String subtitle;
  final String meta;
  final List<Track> tracks;
  final VoidCallback onUse;

  const _CollectionSheet({
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.tracks,
    required this.onUse,
  });

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.86;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        constraints: BoxConstraints(maxHeight: maxH),
        decoration: BoxDecoration(
          color: AppColors.bg,
          borderRadius: BorderRadius.circular(30),
          boxShadow: AppShadows.floating,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: const Color(0xFFD2D2D8), borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
              child: Row(
                children: [
                  cover,
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(subtitle, style: AppText.label.copyWith(color: AppColors.accent)),
                        const SizedBox(height: 5),
                        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.h2),
                        const SizedBox(height: 5),
                        Text(meta, style: AppText.caption),
                        const SizedBox(height: 12),
                        PrimaryButton(label: '使用此列表', icon: Icons.playlist_play_rounded, height: 38, onTap: onUse),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.line),
            Flexible(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 16),
                children: [
                  for (var i = 0; i < tracks.length; i++)
                    TrackRow(
                      track: tracks[i],
                      index: i,
                      showIndex: true,
                      showAlbum: false,
                      dense: true,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared "create playlist" flow. Returns the new playlist when created.
Future<void> createPlaylistFlow(BuildContext context, {Track? addTrack}) async {
  final library = context.read<LibraryController>();
  final name = await showTextInputDialog(
    context,
    title: '新建歌单',
    message: '把喜欢的声音收进同一个地方。',
    hint: '歌单名称',
    confirmLabel: '创建',
  );
  if (name == null || name.trim().isEmpty) return;
  final pl = await library.createPlaylist(name);
  if (addTrack != null) {
    await library.addToPlaylist(pl.id, [addTrack]);
  }
  if (context.mounted) {
    showLuneSnack(context, '歌单「${pl.name}」已创建', success: true);
  }
}

/// Renders a playlist's artwork: first track cover or a branded gradient.
class PlaylistCover extends StatelessWidget {
  final List<Track> tracks;
  final double size;
  final double radius;
  final bool isFavorites;
  final String seedName;

  const PlaylistCover({
    super.key,
    required this.tracks,
    required this.size,
    this.radius = 18,
    this.isFavorites = false,
    this.seedName = 'playlist',
  });

  @override
  Widget build(BuildContext context) {
    if (isFavorites) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.accentWarm, AppColors.accent, AppColors.accentDeep],
          ),
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(color: AppColors.accent.withOpacity(0.28), blurRadius: 16, offset: const Offset(0, 7)),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              right: -size * 0.16,
              top: -size * 0.16,
              child: Container(
                width: size * 0.6,
                height: size * 0.6,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.16)),
              ),
            ),
            Center(child: Icon(Icons.favorite_rounded, size: size * 0.42, color: Colors.white)),
          ],
        ),
      );
    }
    if (tracks.isEmpty) {
      final paletteIdx = (int.tryParse(md5Hex(seedName).substring(0, 4), radix: 16) ?? 0) % 4;
      const gradients = [
        [Color(0xFFFFB199), Color(0xFFFF6F91)],
        [Color(0xFFA18CD1), Color(0xFFFBC2EB)],
        [Color(0xFF84FAB0), Color(0xFF8FD3F4)],
        [Color(0xFFFFD26F), Color(0xFFFF8E53)],
      ];
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: gradients[paletteIdx]),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(Icons.queue_music_rounded, color: Colors.white.withOpacity(0.9), size: size * 0.38),
      );
    }
    return CoverArt(track: tracks.first, size: size, radius: radius, shadow: true);
  }
}
