import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import '../services/library_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/collection_sheets.dart';
import '../widgets/common.dart';
import '../widgets/server_config.dart';
import '../widgets/share_actions.dart';

/// Share center: import a playlist from a share link or playlist file, or
/// share one of my playlists through the server or an exported playlist file.
class ShareCenterScreen extends StatelessWidget {
  const ShareCenterScreen({super.key});

  Future<void> _import(BuildContext context) async {
    final result = await showImportShareSheet(context);
    if (result == null || !context.mounted) return;
    if (result.playedTrackTitle != null) {
      showLuneSnack(context, '已定位并开始播放：${result.playedTrackTitle}', success: true, icon: Icons.play_circle_rounded);
    } else if (result.playlistName != null) {
      showLuneSnack(context, '已解析并保存为歌单「${result.playlistName}」，可在歌单页查看', success: true, icon: Icons.playlist_add_check_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final padding = pagePadding(context);
    final favorites = library.favoriteTracks;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: padding,
          child: PageBody(
            maxWidth: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PageHeader(
                  leading: IconCircleButton(
                    icon: Icons.arrow_back_rounded,
                    size: 40,
                    tooltip: '返回',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  title: '歌单分享',
                  subtitle: '通过服务器链接或歌单文件把歌单分享给好友',
                  padding: const EdgeInsets.only(bottom: 16),
                ),
                const ServerStatusCard(),
                const SizedBox(height: 16),
                // --------------------------------------------------- Import
                SoftCard(
                  radius: 22,
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(color: AppColors.purpleSoft, borderRadius: BorderRadius.circular(14)),
                        child: Icon(Icons.link_rounded, size: 22, color: AppColors.purple),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('导入单曲 / 歌单分享', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 3),
                            Text('粘贴好友发来的单曲或歌单分享链接，可直接播放并定位歌曲；也可导入 .lune / .m3u8 / .txt 歌单文件保存为我的歌单。', style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SecondaryButton(label: '导入分享', icon: Icons.content_paste_rounded, height: 38, onTap: () => _import(context)),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Row(
                    children: [
                      Text('分享我的歌单', style: AppText.h3.copyWith(fontSize: 16)),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${library.playlists.length + 1} 个歌单可分享', style: AppText.caption.copyWith(fontSize: 11.5))),
                    ],
                  ),
                ),
                SoftCard(
                  radius: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Column(
                    children: [
                      _ShareRow(
                        name: '我喜欢的音乐',
                        description: '所有让你心动过的旋律',
                        tracks: favorites,
                        cover: PlaylistCover(tracks: favorites, size: 46, radius: 12, isFavorites: true),
                      ),
                      Padding(padding: const EdgeInsets.only(left: 62), child: Divider(height: 1, color: AppColors.lineSoft)),
                      if (library.playlists.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 14, 10, 16),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded, size: 16, color: AppColors.sub),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text('还没有自建歌单。在「歌单」页新建歌单并添加歌曲后，就可以在这里分享给好友。', style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45)),
                              ),
                            ],
                          ),
                        )
                      else
                        for (var i = 0; i < library.playlists.length; i++) ...[
                          _ShareRow(
                            name: library.playlists[i].name,
                            description: library.playlists[i].description,
                            tracks: library.playlistTracks(library.playlists[i].id),
                            playlist: library.playlists[i],
                            cover: PlaylistCover(
                              tracks: library.playlistTracks(library.playlists[i].id),
                              size: 46,
                              radius: 12,
                              seedName: library.playlists[i].name,
                            ),
                          ),
                          if (i < library.playlists.length - 1) Padding(padding: const EdgeInsets.only(left: 62), child: Divider(height: 1, color: AppColors.lineSoft)),
                        ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: AppColors.bgDeep, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.privacy_tip_outlined, size: 16, color: AppColors.sub)),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          '已连接服务器时生成服务器分享链接；未连接服务器时可导出 .lune / .m3u8 / .txt 歌单文件，对方导入后即可还原歌单，离线链接仅在无法导出文件时使用。分享只包含歌单标题、简介与歌曲信息快照，不会包含音频文件，也不会暴露本机路径。',
                          style: AppText.caption.copyWith(fontSize: 12, height: 1.55),
                        ),
                      ),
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
}

class _ShareRow extends StatelessWidget {
  final String name;
  final String description;
  final List<Track> tracks;
  final Playlist? playlist;
  final Widget cover;
  const _ShareRow({required this.name, required this.description, required this.tracks, this.playlist, required this.cover});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
      child: Row(
        children: [
          cover,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5)),
                const SizedBox(height: 2),
                Text(
                  '${tracks.length} 首歌曲${description.trim().isEmpty ? '' : ' · ${description.trim()}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SecondaryButton(
            label: '分享',
            icon: Icons.ios_share_rounded,
            height: 36,
            onTap: tracks.isEmpty
                ? null
                : () => showSharePlaylistSheet(
                      context,
                      title: name,
                      description: description,
                      tracks: tracks,
                    ),
          ),
        ],
      ),
    );
  }
}
