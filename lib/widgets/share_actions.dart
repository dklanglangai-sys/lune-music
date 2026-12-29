import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/online.dart';
import '../models/track.dart';
import '../services/api_client.dart';
import '../services/library_controller.dart';
import '../services/online_controller.dart';
import '../services/player_controller.dart';
import '../services/share_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/playlist_file_codec.dart';
import '../utils/share_codec.dart';
import 'common.dart';
import 'cover_art.dart';

/// Bottom sheet for sharing a playlist. Server links are preferred; without a
/// server the playlist is exported as a re-importable file (multiple formats),
/// with the compact offline link kept only as a last-resort fallback.
Future<void> showSharePlaylistSheet(
  BuildContext context, {
  required String title,
  String description = '',
  String coverUrl = '',
  required List<Track> tracks,
}) async {
  if (tracks.isEmpty) {
    showLuneSnack(context, '这个歌单里还没有歌曲，先添加几首再分享吧', error: true);
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 540),
    builder: (_) => _SharePlaylistSheet(title: title, description: description, coverUrl: coverUrl, tracks: tracks),
  );
}

class _SharePlaylistSheet extends StatefulWidget {
  final String title;
  final String description;
  final String coverUrl;
  final List<Track> tracks;
  const _SharePlaylistSheet({required this.title, required this.description, required this.coverUrl, required this.tracks});

  @override
  State<_SharePlaylistSheet> createState() => _SharePlaylistSheetState();
}

class _SharePlaylistSheetState extends State<_SharePlaylistSheet> {
  int _expiryDays = 7;
  bool _busy = false;
  String? _error;
  String? _exportedFile;
  String? _exportFormatLabel;
  ShareCreated? _result;
  bool _serverTried = false;

  String _linkOf(ShareCreated created) {
    if (created.url.trim().isNotEmpty) return created.url.trim();
    final base = context.read<OnlineController>().baseUrl;
    return '$base/s/${created.code}';
  }

  String _inviteText(ShareCreated created) {
    final expiry = created.expiresAtMs == null ? '永久有效' : '$_expiryDays 天内有效';
    return '我在 LuneMusic 分享了歌单《${widget.title}》（${created.trackCount} 首，$expiry）：${_linkOf(created)}';
  }

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showLuneSnack(context, message, success: true, icon: Icons.copy_rounded);
  }

  Future<void> _createServerShare() async {
    final online = context.read<OnlineController>();
    setState(() {
      _busy = true;
      _error = null;
      _exportedFile = null;
    });
    try {
      final created = await online.tryCreateServerShare(
        title: widget.title,
        description: widget.description,
        coverUrl: widget.coverUrl,
        expiresInDays: _expiryDays == 0 ? null : _expiryDays,
        tracks: widget.tracks,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _serverTried = true;
        _result = created;
        if (created == null) _error = '服务器暂时无法连接，已切换为歌单文件导出';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _serverTried = true;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _serverTried = true;
        _error = '服务器分享失败：$e';
      });
    }
  }

  void _buildFallbackLink() {
    final online = context.read<OnlineController>();
    try {
      final created = online.buildFallbackShare(
        title: widget.title,
        description: widget.description,
        coverUrl: widget.coverUrl,
        expiresInDays: _expiryDays == 0 ? null : _expiryDays,
        tracks: widget.tracks,
      );
      setState(() {
        _result = created;
        _error = null;
        _exportedFile = null;
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  /// Generates the playlist file and immediately opens the system share sheet
  /// (WeChat / QQ / etc.) so the user never needs to locate the file manually.
  /// Temporary files are cached under the app's share cache and cleaned up
  /// automatically once the share sheet returns.
  Future<void> _exportFile(PlaylistFileFormat format, {bool saveLocally = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final content = encodePlaylistFile(
      format,
      title: widget.title,
      description: widget.description,
      coverUrl: widget.coverUrl,
      expiresAtMs: expiresAtFromDays(_expiryDays == 0 ? null : _expiryDays),
      tracks: widget.tracks,
    );
    final fileName = safePlaylistFileName(widget.title, format);
    try {
      if (saveLocally) {
        final saved = await FilePicker.platform.saveFile(
          dialogTitle: '保存歌单文件',
          fileName: fileName,
          type: FileType.custom,
          allowedExtensions: [format.extension],
          bytes: Uint8List.fromList(utf8.encode(content)),
        );
        if (!mounted) return;
        if (saved == null) {
          setState(() => _busy = false);
          return;
        }
        setState(() {
          _busy = false;
          _exportedFile = saved;
          _exportFormatLabel = format.label;
        });
        showLuneSnack(context, '已保存歌单文件', success: true, icon: Icons.file_download_done_rounded);
        return;
      }

      final file = await LuneShareService.writeTempShareFile(fileName, content);
      final ok = await LuneShareService.share(
        subject: '${widget.title} · LuneMusic 歌单',
        text: '我在 LuneMusic 分享了歌单《${widget.title}》（${widget.tracks.length} 首），复制到 LuneMusic 即可导入收听',
        filePath: file.path,
        mimeType: playlistFileMime(format),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (ok) {
          _exportedFile = fileName;
          _exportFormatLabel = format.label;
        } else {
          _error = '无法调起系统分享，可尝试「保存到本地」后再发送';
        }
      });
      if (ok) {
        showLuneSnack(context, '已调起系统分享，可直接选择微信 / QQ 发送（临时文件自动清理）', success: true, icon: Icons.share_rounded);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '分享失败：$e';
      });
    }
  }

  Future<void> _shareLinkDirectly(String link, ShareCreated created) async {
    final ok = await LuneShareService.share(
      subject: '${widget.title} · LuneMusic 歌单',
      text: _inviteText(created),
    );
    if (!mounted) return;
    if (!ok) showLuneSnack(context, '无法调起系统分享，请复制链接后发送', error: true);
  }

  @override
  Widget build(BuildContext context) {
    final online = context.watch<OnlineController>();
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 14),
              if (_result != null) ..._successView(_result!, online) else ..._formView(online),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header({required IconData icon, required Color color, required String title, required String subtitle}) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(13)),
          child: Icon(icon, size: 22, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppText.h3),
              const SizedBox(height: 2),
              Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _errorBox() {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(_error!, style: AppText.caption.copyWith(color: AppColors.dangerDeep, fontWeight: FontWeight.w600, height: 1.45)),
    );
  }

  Widget _expirySelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('有效期', style: AppText.label.copyWith(fontSize: 11.5, color: AppColors.sub)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final opt in const [(7, '7 天'), (30, '30 天'), (0, '永久有效')])
              FilterPill(
                label: opt.$2,
                selected: _expiryDays == opt.$1,
                onTap: () => setState(() => _expiryDays = opt.$1),
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _formView(OnlineController online) {
    final showServer = online.isConnected && !_serverTried;
    return [
      _header(
        icon: online.isConnected ? Icons.cloud_upload_rounded : Icons.playlist_play_rounded,
        color: online.isConnected ? AppColors.accent : AppColors.blue,
        title: '分享歌单',
        subtitle: '《${widget.title}》· ${widget.tracks.length} 首歌曲',
      ),
      const SizedBox(height: 16),
      if (showServer) ...[
        _expirySelector(),
        const SizedBox(height: 14),
        PrimaryButton(
          label: '生成服务器分享链接',
          icon: Icons.link_rounded,
          expanded: true,
          loading: _busy,
          height: 46,
          onTap: _busy ? null : _createServerShare,
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(child: Divider(height: 1, color: AppColors.lineSoft)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('或导出歌单文件', style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.faint)),
            ),
            Expanded(child: Divider(height: 1, color: AppColors.lineSoft)),
          ],
        ),
        const SizedBox(height: 12),
      ] else if (online.isConfigured) ...[
        Row(
          children: [
            Expanded(
              child: Text(
                online.isChecking ? '正在连接服务器…' : '服务器未连接',
                style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.amber, fontWeight: FontWeight.w600),
              ),
            ),
            SecondaryButton(
              label: online.isChecking ? '连接中…' : '重试连接',
              icon: Icons.refresh_rounded,
              height: 32,
              onTap: online.isChecking ? null : () => online.checkConnection(),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      ..._fileExportSection(),
      const SizedBox(height: 12),
      Center(
        child: TextButton.icon(
          onPressed: _busy ? null : _buildFallbackLink,
          icon: Icon(Icons.link_rounded, size: 16, color: AppColors.sub),
          label: Text('备用：生成离线分享链接', style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.sub)),
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        ),
      ),
      _errorBox(),
    ];
  }

  List<Widget> _fileExportSection() {
    final exportingAny = _busy && _result == null;
    return [
      Text('生成歌单文件并直接发送（微信 / QQ 等）', style: AppText.label.copyWith(fontSize: 11.5, color: AppColors.sub)),
      const SizedBox(height: 8),
      for (final format in PlaylistFileFormat.values) ...[
        _FormatTile(
          format: format,
          onTap: exportingAny ? null : () => _exportFile(format),
        ),
        if (format != PlaylistFileFormat.values.last) const SizedBox(height: 8),
      ],
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: exportingAny ? null : () => _exportFile(PlaylistFileFormat.lune, saveLocally: true),
          icon: Icon(Icons.save_alt_rounded, size: 15, color: AppColors.sub),
          label: Text('保存到本地文件', style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: AppColors.sub)),
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        ),
      ),
      if (_exportedFile != null) ...[
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: AppColors.successSoft, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Icon(Icons.check_circle_rounded, size: 16, color: AppColors.green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '已生成${_exportFormatLabel != null ? '「$_exportFormatLabel」' : ''}：$_exportedFile · 临时文件会在分享后自动清理',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.inkSoft, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  List<Widget> _successView(ShareCreated created, OnlineController online) {
    final link = _linkOf(created);
    final isFallback = created.url.startsWith('lune://');
    return [
      Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(gradient: AppColors.brandGradient, shape: BoxShape.circle, boxShadow: AppShadows.accent),
            child: Icon(isFallback ? Icons.offline_pin_rounded : Icons.link_rounded, size: 22, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isFallback ? '离线分享链接已生成' : '分享链接已生成', style: AppText.h3),
                const SizedBox(height: 2),
                Text(
                  '《${created.title}》· ${created.trackCount} 首 · ${created.expiresAtMs == null ? '永久有效' : '$_expiryDays 天内有效'}',
                  style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.accentSoft, AppColors.surface]),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.accent.withOpacity(0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(isFallback ? Icons.offline_pin_rounded : Icons.verified_rounded, size: 15, color: AppColors.green),
                const SizedBox(width: 6),
                Text(
                  isFallback ? '备用离线链接' : '服务器分享链接',
                  style: AppText.caption.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.green),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              link,
              maxLines: link.length > 160 ? 4 : null,
              style: AppText.body.copyWith(fontSize: link.length > 160 ? 11.5 : 14, fontWeight: FontWeight.w700, height: 1.5, color: AppColors.ink),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: SecondaryButton(
              label: '复制邀请文案',
              icon: Icons.chat_bubble_outline_rounded,
              expanded: true,
              height: 44,
              onTap: () => _copy(_inviteText(created), '邀请文案已复制'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: PrimaryButton(
              label: '复制链接',
              icon: Icons.copy_rounded,
              expanded: true,
              height: 44,
              onTap: () => _copy(link, '分享链接已复制'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      PrimaryButton(
        label: '直接发送到微信 / QQ',
        icon: Icons.share_rounded,
        expanded: true,
        height: 44,
        onTap: () => _shareLinkDirectly(link, created),
      ),
      if (isFallback) ...[
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: () => setState(() {
              _result = null;
              _exportedFile = null;
            }),
            style: TextButton.styleFrom(foregroundColor: AppColors.accentDeep),
            child: const Text('改为导出歌单文件', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ],
      const SizedBox(height: 8),
      Center(
        child: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: AppColors.sub),
          child: const Text('完成', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ),
    ];
  }
}

class _FormatTile extends StatelessWidget {
  final PlaylistFileFormat format;
  final VoidCallback? onTap;
  const _FormatTile({required this.format, this.onTap});

  IconData get _icon => switch (format) {
        PlaylistFileFormat.lune => Icons.auto_stories_rounded,
        PlaylistFileFormat.m3u => Icons.queue_music_rounded,
        PlaylistFileFormat.txt => Icons.description_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final accent = switch (format) {
      PlaylistFileFormat.lune => AppColors.accent,
      PlaylistFileFormat.m3u => AppColors.blue,
      PlaylistFileFormat.txt => const Color(0xFF0E9F8A),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.lineSoft),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: accent.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
              child: Icon(_icon, size: 19, color: accent),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(format.label, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5))),
                      const SizedBox(width: 6),
                      Text('.${format.extension}', style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(format.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.share_rounded, size: 19, color: AppColors.accent),
          ],
        ),
      ),
    );
  }
}

/// Result of the import sheet: either a playlist was saved or a shared song
/// was located & started playing.
class ImportShareResult {
  final String? playlistName;
  final String? playedTrackTitle;
  const ImportShareResult.playlist(this.playlistName) : playedTrackTitle = null;
  const ImportShareResult.played(this.playedTrackTitle) : playlistName = null;
}

/// Lets the user paste a playlist / single-track share link or pick a playlist
/// file, then either saves the playlist or locates & plays the shared song.
///
/// [initialText] pre-fills the link field and parses it immediately; the search
/// screen uses this when a share link is pasted straight into the search box.
Future<ImportShareResult?> showImportShareSheet(BuildContext context, {String? initialText}) {
  return showModalBottomSheet<ImportShareResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.32),
    constraints: const BoxConstraints(maxWidth: 540),
    builder: (_) => _ImportShareSheet(initialText: initialText),
  );
}

class _ImportShareSheet extends StatefulWidget {
  final String? initialText;
  const _ImportShareSheet({this.initialText});

  @override
  State<_ImportShareSheet> createState() => _ImportShareSheetState();
}

class _ImportShareSheetState extends State<_ImportShareSheet> {
  final TextEditingController _link = TextEditingController();
  bool _loading = false;
  bool _saving = false;
  String? _error;
  SharedPlaylist? _shared;
  Track? _sharedTrack;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialText?.trim() ?? '';
    if (initial.isNotEmpty) {
      _link.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fetch();
      });
    }
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _pasteAndFetch() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (mounted) showLuneSnack(context, '剪贴板里没有文本', error: true);
      return;
    }
    _link.text = text;
    if (mounted) setState(() => _error = null);
    await _fetch();
  }

  Future<void> _fetch() async {
    final raw = _link.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请粘贴好友发来的歌曲 / 歌单分享链接');
      return;
    }
    // Single-song share links: locate the song and play it directly.
    if (containsTrackShareLink(raw) || raw.startsWith(kTrackSharePrefix)) {
      try {
        final track = decodeTrackShareLink(raw);
        if (track == null) throw const FormatException('invalid');
        if (!mounted) return;
        setState(() {
          _sharedTrack = track;
          _shared = null;
          _error = null;
          _loading = false;
        });
      } catch (_) {
        if (mounted) setState(() => _error = '单曲分享链接无效或已损坏');
      }
      return;
    }
    if (parseShareLink(raw) == null) {
      setState(() => _error = '没有识别到有效的分享链接');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shared = await context.read<OnlineController>().fetchShareFromLink(raw);
      if (!mounted) return;
      setState(() {
        _shared = shared;
        _sharedTrack = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '解析链接失败：$e';
      });
    }
  }

  Track? _findMatchingLocal(LibraryController library, Track shared) {
    final key = _matchKey(shared);
    for (final t in library.localTracks) {
      if (_matchKey(t) == key) return t;
    }
    return null;
  }

  String _matchKey(Track t) => '${t.title.trim().toLowerCase()}|${t.artist.trim().toLowerCase()}';

  Future<void> _playSharedTrack() async {
    final shared = _sharedTrack;
    if (shared == null) return;
    final library = context.read<LibraryController>();
    final player = context.read<PlayerController>();
    final localMatch = _findMatchingLocal(library, shared);
    final target = localMatch ?? shared;
    if (localMatch == null && shared.isLocal) {
      setState(() => _error = '本机曲库中没有找到这首歌，可以让好友直接发送音频文件，或先导入本地音频');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (localMatch == null) {
        await library.rememberOnlineTrack(target);
      }
      if (!mounted) return;
      Navigator.of(context).pop(ImportShareResult.played(target.title));
      await player.playTrackKeepQueue(target);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '播放失败：$e';
      });
    }
  }

  Future<void> _pickFile() async {
    setState(() => _error = null);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['lune', 'json', 'm3u', 'm3u8', 'txt'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final f = picked.files.single;
      final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
      if (bytes == null) {
        setState(() => _error = '无法读取所选文件');
        return;
      }
      final content = utf8.decode(bytes, allowMalformed: true);
      final shared = decodePlaylistFile(content, fileName: f.name);
      if (!mounted) return;
      setState(() {
        _shared = shared;
        _sharedTrack = null;
        _loading = false;
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '读取歌单文件失败：$e');
    }
  }

  Future<void> _save() async {
    final shared = _shared;
    if (shared == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final playlist = await context.read<OnlineController>().importShared(shared);
      if (!mounted) return;
      Navigator.of(context).pop(ImportShareResult.playlist(playlist.name));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '保存失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(28), boxShadow: AppShadows.floating),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.fillStrong, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: AppColors.purpleSoft, borderRadius: BorderRadius.circular(13)),
                    child: Icon(Icons.playlist_add_rounded, size: 22, color: AppColors.purple),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _sharedTrack != null ? '解析到的单曲' : (_shared == null ? '导入分享' : '解析到的歌单'),
                          style: AppText.h3,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _sharedTrack != null
                              ? '可直接播放，并快速定位到本机曲库中的同一首歌'
                              : (_shared == null ? '粘贴单曲 / 歌单分享链接，或选择歌单文件' : '确认后保存到我的歌单'),
                          style: AppText.caption.copyWith(fontSize: 11.5, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  IconCircleButton(
                    icon: Icons.close_rounded,
                    size: 34,
                    iconSize: 18,
                    background: AppColors.fill,
                    foreground: AppColors.inkSoft,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_sharedTrack != null)
                ..._trackPreviewView(_sharedTrack!)
              else if (_shared == null)
                ..._inputView()
              else
                ..._previewView(_shared!),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _inputView() {
    return [
      Container(
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.line)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Icon(Icons.link_rounded, size: 19, color: AppColors.sub),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _link,
                autofocus: false,
                keyboardType: TextInputType.url,
                autocorrect: false,
                minLines: 1,
                maxLines: 3,
                style: AppText.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.4),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _fetch(),
                decoration: InputDecoration(
                  hintText: '粘贴单曲 / 歌单分享链接',
                  hintStyle: AppText.bodyMuted.copyWith(color: AppColors.faint, fontSize: 13),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _loading ? null : _pasteAndFetch,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(9)),
                child: Text('粘贴', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft, fontSize: 11.5)),
              ),
            ),
          ],
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 10),
        Text(_error!, style: AppText.caption.copyWith(color: AppColors.dangerDeep, fontWeight: FontWeight.w600, height: 1.45)),
      ],
      const SizedBox(height: 12),
      PrimaryButton(
        label: '解析链接',
        icon: Icons.search_rounded,
        expanded: true,
        height: 46,
        loading: _loading,
        onTap: _loading ? null : _fetch,
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(child: Divider(height: 1, color: AppColors.lineSoft)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text('或', style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.faint)),
          ),
          Expanded(child: Divider(height: 1, color: AppColors.lineSoft)),
        ],
      ),
      const SizedBox(height: 12),
      SecondaryButton(
        label: '选择歌单文件',
        icon: Icons.folder_open_rounded,
        expanded: true,
        height: 46,
        onTap: _loading ? null : _pickFile,
      ),
      const SizedBox(height: 8),
      Center(
        child: Text(
          '支持 .lune / .m3u8 / .txt 文件',
          style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.faint),
        ),
      ),
    ];
  }

  List<Widget> _trackPreviewView(Track track) {
    final library = context.read<LibraryController>();
    final localMatch = _findMatchingLocal(library, track);
    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.accentSoft, AppColors.surface]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.accent.withOpacity(0.2)),
        ),
        child: Row(
          children: [
            CoverArt(track: track, size: 64, radius: 16),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.h3.copyWith(fontSize: 17)),
                  const SizedBox(height: 3),
                  Text(
                    '${track.displayArtist} · ${track.displayAlbum}${track.duration != null ? ' · ${formatDuration(track.duration)}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(fontSize: 12, height: 1.4),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      TagBadge(label: localMatch != null ? '本机曲库已有' : track.sourceLabel, color: localMatch != null ? AppColors.green : AppColors.purple, icon: localMatch != null ? Icons.library_music_rounded : Icons.music_note_rounded),
                      if (track.url?.isNotEmpty == true) TagBadge(label: '含可播放链接', color: AppColors.accentDeep, icon: Icons.link_rounded),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Text(
        localMatch != null
            ? '本机曲库中已找到同一首歌，点击「立即播放」会直接定位并播放本地版本。'
            : '点击「立即播放」会把这首歌加入在线曲库并开始播放；若好友拥有这首歌的本地文件，也可以让对方直接发送音频文件。',
        style: AppText.caption.copyWith(fontSize: 11.5, height: 1.45),
      ),
      if (_error != null) ...[
        const SizedBox(height: 10),
        Text(_error!, style: AppText.caption.copyWith(color: AppColors.dangerDeep, fontWeight: FontWeight.w600, height: 1.4)),
      ],
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: SecondaryButton(
              label: '重新输入',
              expanded: true,
              height: 44,
              onTap: _saving ? null : () => setState(() => _sharedTrack = null),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: PrimaryButton(
              label: localMatch != null ? '定位并播放本地版本' : '立即播放',
              icon: Icons.play_arrow_rounded,
              expanded: true,
              height: 44,
              loading: _saving,
              onTap: _saving ? null : _playSharedTrack,
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _previewView(SharedPlaylist shared) {
    final tracks = shared.tracks;
    final expires = shared.expiresAtMs == null ? null : '有效期至 ${formatDay(DateTime.fromMillisecondsSinceEpoch(shared.expiresAtMs!))}';
    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.accentSoft, AppColors.surface]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.accent.withOpacity(0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(shared.title, style: AppText.h2.copyWith(fontSize: 19)),
            if (shared.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(shared.description, style: AppText.caption.copyWith(fontSize: 12, height: 1.45)),
            ],
            const SizedBox(height: 7),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (shared.ownerName.isNotEmpty) TagBadge(label: '来自 ${shared.ownerName}', color: AppColors.accentDeep, icon: Icons.person_rounded),
                TagBadge(label: '${tracks.length} 首歌曲', color: AppColors.purple, icon: Icons.queue_music_rounded),
                if (expires != null) TagBadge(label: expires, color: AppColors.sub, icon: Icons.schedule_rounded),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Text('歌单列表', style: AppText.label.copyWith(fontSize: 11.5, color: AppColors.sub)),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 1, color: AppColors.lineSoft)),
          const SizedBox(width: 8),
          Text('共 ${tracks.length} 首', style: AppText.caption.copyWith(fontSize: 11.5)),
        ],
      ),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          children: [
            for (var i = 0; i < tracks.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text('${i + 1}'.padLeft(2, '0'), style: AppText.caption.copyWith(fontSize: 11, color: AppColors.faint, fontWeight: FontWeight.w700)),
                    ),
                    CoverArt(track: tracks[i], size: 38, radius: 9),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tracks[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          Text(
                            '${tracks[i].displayArtist}${tracks[i].duration != null ? ' · ${formatDuration(tracks[i].duration)}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    if (tracks[i].extra?[kSharedLocalKey] == true)
                      TagBadge(label: '本地', color: AppColors.amber)
                    else
                      TagBadge(label: tracks[i].sourceLabel, color: AppColors.purple),
                  ],
                ),
              ),
            if (tracks.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text('这个歌单里没有可导入的歌曲', style: AppText.caption),
              ),
          ],
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 10),
        Text(_error!, style: AppText.caption.copyWith(color: AppColors.dangerDeep, fontWeight: FontWeight.w600)),
      ],
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: SecondaryButton(
              label: '重新选择',
              expanded: true,
              height: 44,
              onTap: _saving ? null : () => setState(() => _shared = null),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: PrimaryButton(
              label: '保存为我的歌单',
              icon: Icons.playlist_add_check_rounded,
              expanded: true,
              height: 44,
              loading: _saving,
              onTap: (tracks.isEmpty || _saving) ? null : _save,
            ),
          ),
        ],
      ),
    ];
  }
}
