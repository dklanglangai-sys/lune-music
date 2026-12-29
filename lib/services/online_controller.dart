import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/online.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../utils/share_codec.dart';
import 'api_client.dart';
import 'library_controller.dart';
import 'settings_controller.dart';

enum ServerConnection { unconfigured, unknown, checking, connected, failed }

/// Owns the companion-server connection state and the playlist sharing calls.
///
/// Sharing is server-first: when the companion server is reachable the
/// playlist snapshot is uploaded and a short `/s/{code}` link is returned.
/// Without a server the UI exports a re-importable playlist file; the compact
/// `lune://share/<payload>` link remains only as a last-resort fallback.
class OnlineController extends ChangeNotifier {
  OnlineController(this.settings, this.library, {LuneApi Function(String url)? apiFactory}) : _apiFactory = apiFactory {
    _lastUrl = settings.serverUrl;
    settings.addListener(_onSettingsChanged);
    if (settings.hasServer) {
      unawaited(checkConnection(silent: true));
    }
  }

  final SettingsController settings;
  final LibraryController library;
  final LuneApi Function(String url)? _apiFactory;

  LuneApi _buildApi(String url) => _apiFactory?.call(url) ?? LuneApi(url);

  ServerConnection _state = ServerConnection.unconfigured;
  String? _message;
  ServerInfo? _info;
  int _seq = 0;
  String _lastUrl = '';
  bool _disposed = false;

  ServerConnection get state => _state;
  String? get message => _message;
  ServerInfo? get info => _info;
  String get baseUrl => settings.serverUrl;
  bool get isConfigured => settings.hasServer;
  bool get isConnected => _state == ServerConnection.connected;
  bool get isChecking => _state == ServerConnection.checking;
  String? get serverVersion => _info?.version;

  String get statusLabel {
    switch (_state) {
      case ServerConnection.unconfigured:
        return '未配置服务器';
      case ServerConnection.unknown:
        return '尚未检测';
      case ServerConnection.checking:
        return '正在连接…';
      case ServerConnection.connected:
        return '已连接';
      case ServerConnection.failed:
        return '连接失败';
    }
  }

  void _onSettingsChanged() {
    if (_disposed) return;
    if (settings.serverUrl == _lastUrl) return;
    _lastUrl = settings.serverUrl;
    _info = null;
    if (!settings.hasServer) {
      _seq++;
      _state = ServerConnection.unconfigured;
      _message = null;
      notifyListeners();
      return;
    }
    unawaited(checkConnection());
  }

  LuneApi? get apiOrNull => settings.hasServer ? _buildApi(settings.serverUrl) : null;

  LuneApi requireApi() {
    final api = apiOrNull;
    if (api == null) {
      throw const ApiException('server_unconfigured', '还没有设置服务器地址，请先在设置中填写并连接');
    }
    return api;
  }

  /// Pings `/api/health`. Never throws; the result is exposed via [state].
  Future<bool> checkConnection({bool silent = false}) async {
    final url = settings.serverUrl;
    if (url.isEmpty) {
      _state = ServerConnection.unconfigured;
      _message = null;
      notifyListeners();
      return false;
    }
    final seq = ++_seq;
    _state = ServerConnection.checking;
    if (!silent) _message = null;
    notifyListeners();
    try {
      final info = await _buildApi(url).health();
      if (_disposed || seq != _seq) return false;
      _info = info;
      _state = ServerConnection.connected;
      _message = null;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (_disposed || seq != _seq) return false;
      _info = null;
      _state = ServerConnection.failed;
      _message = e.isNetwork ? '${e.message}\n$url' : e.message;
      notifyListeners();
      return false;
    } catch (e) {
      if (_disposed || seq != _seq) return false;
      _info = null;
      _state = ServerConnection.failed;
      _message = '连接失败：$e';
      notifyListeners();
      return false;
    }
  }

  // ------------------------------------------------------------------ Shares

  /// Uploads the playlist snapshot to the companion server and returns the
  /// short `/s/{code}` link. Returns `null` when no server is configured or the
  /// server is unreachable (so callers can switch to file export). Invalid
  /// payload errors from the server are still thrown.
  Future<ShareCreated?> tryCreateServerShare({
    required String title,
    String description = '',
    String coverUrl = '',
    int? expiresInDays,
    required List<Track> tracks,
    String ownerName = 'Lune',
  }) async {
    if (tracks.isEmpty) {
      throw const ApiException('empty_playlist', '这个歌单里还没有歌曲，先添加几首再分享吧');
    }
    final api = apiOrNull;
    if (api == null) return null;
    try {
      final created = await api.createShare(
        title: title,
        description: description,
        ownerName: ownerName,
        coverUrl: coverUrl,
        expiresInDays: expiresInDays,
        tracks: tracks.map(trackToWire).toList(),
      );
      unawaited(checkConnection(silent: true));
      return created;
    } on ApiException catch (e) {
      if (e.isNetwork) {
        unawaited(checkConnection(silent: true));
        return null;
      }
      rethrow;
    }
  }

  /// Builds the self-contained fallback link (JSON -> gzip -> base64url).
  /// This is only a last resort when neither a server link nor a playlist file
  /// export is practical.
  ShareCreated buildFallbackShare({
    required String title,
    String description = '',
    String coverUrl = '',
    int? expiresInDays,
    required List<Track> tracks,
    String ownerName = 'Lune',
  }) {
    if (tracks.isEmpty) {
      throw const ApiException('empty_playlist', '这个歌单里还没有歌曲，先添加几首再分享吧');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final expiresAtMs = (expiresInDays != null && expiresInDays > 0) ? now + expiresInDays * 86400000 : null;
    final link = encodeShareLink(
      title: title,
      description: description,
      ownerName: ownerName,
      coverUrl: coverUrl,
      expiresAtMs: expiresAtMs,
      tracks: tracks,
    );
    return ShareCreated(
      code: 'LINK',
      title: title,
      trackCount: tracks.length,
      createdAtMs: now,
      expiresAtMs: expiresAtMs,
      url: link,
    );
  }

  /// Shares [tracks] as a playlist snapshot.
  ///
  /// Always prefers a server link; only falls back to the compact fallback
  /// link when no server is available. The UI additionally offers playlist
  /// files before resorting to the fallback link.
  Future<ShareCreated> sharePlaylist({
    required String title,
    String description = '',
    String coverUrl = '',
    int? expiresInDays,
    required List<Track> tracks,
    String ownerName = 'Lune',
  }) async {
    final created = await tryCreateServerShare(
      title: title,
      description: description,
      coverUrl: coverUrl,
      expiresInDays: expiresInDays,
      tracks: tracks,
      ownerName: ownerName,
    );
    if (created != null) return created;
    return buildFallbackShare(
      title: title,
      description: description,
      coverUrl: coverUrl,
      expiresInDays: expiresInDays,
      tracks: tracks,
      ownerName: ownerName,
    );
  }

  /// Fetches a shared playlist by code. When [baseUrl] is given (the link was
  /// generated by another server) that server is queried instead of the
  /// configured one.
  Future<SharedPlaylist> fetchShare(String code, {String? baseUrl}) async {
    final target = (baseUrl ?? '').trim().isNotEmpty ? baseUrl!.trim() : settings.serverUrl;
    if (target.isEmpty) {
      throw const ApiException('server_unconfigured', '这个链接需要服务器解析，请先在设置中填写服务器地址');
    }
    final api = target == settings.serverUrl ? requireApi() : _buildApi(target);
    try {
      return await api.getShare(code);
    } on ApiException catch (e) {
      if (e.isNetwork && target == settings.serverUrl) unawaited(checkConnection(silent: true));
      rethrow;
    }
  }

  /// Parses a pasted share link and resolves the playlist it carries.
  ///
  /// Supports both self-contained offline links (`lune://share/...`) and
  /// server links (`http://host/s/CODE`).
  Future<SharedPlaylist> fetchShareFromLink(String link) async {
    SharedPlaylist? offline;
    try {
      offline = decodeShareLink(link);
    } on FormatException {
      throw const ApiException('invalid_share_link', '分享链接内容不完整或已损坏，请让好友重新复制完整链接');
    }
    if (offline != null) {
      final exp = offline.expiresAtMs;
      if (exp != null && exp < DateTime.now().millisecondsSinceEpoch) {
        throw const ApiException('share_expired', '这个分享已过期');
      }
      return offline;
    }
    final parsed = parseShareLink(link);
    if (parsed == null) {
      throw const ApiException('invalid_share_link', '没有识别到有效的歌单分享链接，请粘贴完整的分享链接');
    }
    return fetchShare(parsed.code, baseUrl: parsed.baseUrl);
  }

  /// Saves a fetched share as a local playlist.
  Future<Playlist> importShared(SharedPlaylist shared) {
    final who = shared.ownerName.isEmpty ? '好友' : shared.ownerName;
    final desc = shared.description.isNotEmpty ? shared.description : '来自 $who 的分享链接';
    return library.importPlaylistTracks(name: shared.title, description: desc, tracks: shared.tracks);
  }

  @override
  void dispose() {
    _disposed = true;
    settings.removeListener(_onSettingsChanged);
    super.dispose();
  }
}
