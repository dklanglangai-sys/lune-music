import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/player_controller.dart';
import '../services/share_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/share_codec.dart';
import 'common.dart';
import 'cover_art.dart';

/// 单曲分享功能已暂停：所有入口受该开关控制并默认隐藏，代码先保留不删除；
/// 以后需要恢复单曲分享时把它改为 true 即可（导出的歌单文件/导入链接逻辑不受影响）。
const bool kTrackShareEnabled = false;

/// Single-song share sheet: sends a playable `lune://track/...` share link or
/// the actual audio file straight to WeChat / QQ through the system share sheet.
Future<void> showShareTrackSheet(BuildContext context, Track track) async {
  // Enrich with the freshly resolved playable URL when sharing the song that is
  // currently loaded, so the recipient can play it even without the same source.
  var shareTrack = track;
  try {
    final player = context.read<PlayerController>();
    final resolvedUrl = player.resolved?.url;
    if ((shareTrack.url ?? '').trim().isEmpty &&
        resolvedUrl != null &&
        resolvedUrl.trim().isNotEmpty &&
        player.current?.id == track.id) {
      shareTrack = shareTrack.copyWith(url: resolvedUrl);
    }
  } catch (_) {}
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (_) => _ShareTrackSheet(track: shareTrack),
  );
}

String trackShareText(Track track) {
  final album = track.displayAlbum == '未知专辑' ? '' : ' · 专辑《${track.displayAlbum}》';
  final duration = track.duration != null ? ' · ${formatDuration(track.duration!)}' : '';
  final url = (track.url ?? '').trim();
  final link = encodeTrackShareLink(track);
  return '分享一首歌：${track.title} - ${track.displayArtist}$album$duration'
      '${url.isEmpty ? '' : '\n$url'}'
      '\n$link'
      '\n打开 LuneMusic → 我的 → 分享中心 → 导入分享，粘贴本消息即可直接播放并定位这首歌。';
}

String audioMimeType(String path) {
  return switch (p.extension(path).toLowerCase()) {
    '.mp3' => 'audio/mpeg',
    '.flac' => 'audio/flac',
    '.m4a' || '.mp4' => 'audio/mp4',
    '.wav' => 'audio/wav',
    '.ogg' => 'audio/ogg',
    '.opus' => 'audio/opus',
    '.aac' => 'audio/aac',
    '.ape' => 'audio/x-ape',
    _ => 'audio/*',
  };
}

class _ShareTrackSheet extends StatelessWidget {
  final Track track;
  const _ShareTrackSheet({required this.track});

  String? get _localAudioPath {
    if (!track.isLocal) return null;
    final path = track.filePath;
    if (path == null || path.isEmpty) return null;
    try {
      return File(path).existsSync() ? path : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _share(BuildContext context, {String? filePath, String? mimeType}) async {
    final ok = await LuneShareService.share(
      subject: '${track.title} - ${track.displayArtist}',
      text: trackShareText(track),
      filePath: filePath,
      mimeType: mimeType,
    );
    if (!context.mounted) return;
    if (!ok) {
      showLuneSnack(context, '无法调起系统分享，请复制分享内容后发送', error: true);
      return;
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final audioPath = _localAudioPath;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(13)),
                    child: Icon(Icons.share_rounded, size: 21, color: AppColors.accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('分享单曲', style: AppText.h3),
                        const SizedBox(height: 2),
                        Text('直接发送到微信、QQ 等应用，好友打开即可收听', style: AppText.caption.copyWith(fontSize: 11.5)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.lineSoft)),
                child: Row(
                  children: [
                    CoverArt(track: track, size: 52, radius: 12),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(
                            '${track.displayArtist} · ${track.displayAlbum}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (audioPath != null) ...[
                PrimaryButton(
                  label: '发送音频文件（好友可直接收听）',
                  icon: Icons.audiotrack_rounded,
                  expanded: true,
                  height: 46,
                  onTap: () => _share(context, filePath: audioPath, mimeType: audioMimeType(audioPath)),
                ),
                const SizedBox(height: 10),
                SecondaryButton(
                  label: '发送可播放分享链接',
                  icon: Icons.link_rounded,
                  expanded: true,
                  height: 44,
                  onTap: () => _share(context),
                ),
              ] else ...[
                PrimaryButton(
                  label: '生成可播放链接并发送',
                  icon: Icons.send_rounded,
                  expanded: true,
                  height: 46,
                  onTap: () => _share(context),
                ),
              ],
              const SizedBox(height: 10),
              SecondaryButton(
                label: '复制分享内容',
                icon: Icons.copy_rounded,
                expanded: true,
                height: 44,
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: trackShareText(track)));
                  if (context.mounted) showLuneSnack(context, '分享内容已复制', success: true, icon: Icons.copy_rounded);
                },
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, size: 15, color: AppColors.sub),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '好友收到后打开 LuneMusic → 我的 → 分享中心 → 导入分享，粘贴分享内容即可直接播放并快速定位这首歌。',
                        style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(foregroundColor: AppColors.sub),
                  child: const Text('取消', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
