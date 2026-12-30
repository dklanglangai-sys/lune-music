import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/online.dart';
import '../models/track.dart';
import 'api_client.dart';
import 'error_log_service.dart';
import 'online_controller.dart';
import 'player_controller.dart';

enum TogetherRole { none, host, guest }

/// Keeps several devices on the same playback timeline and shared queue.
///
/// The host is the source of truth for playback: its playback changes are
/// pushed to the companion service immediately and a heartbeat repeats the
/// full state every few seconds. Guests poll the room state and follow it —
/// starting new tracks at the exact room position, seeking to the elapsed
/// position and mirroring play/pause so lyrics stay in step on every phone.
/// While the host allows it, guests may also control playback; every member
/// (host and guests alike) can add songs to the shared queue.
class ListenTogetherController extends ChangeNotifier {
  ListenTogetherController({required this.online, required this.player}) {
    player.onPlaybackEvent = _onPlaybackEvent;
  }

  final OnlineController online;
  final PlayerController player;

  static const Duration _heartbeatEvery = Duration(milliseconds: 2000);
  static const Duration _pollEvery = Duration(milliseconds: 1200);
  static const Duration _debounceDelay = Duration(milliseconds: 220);
  static const int _playingToleranceMs = 900;
  static const int _pausedToleranceMs = 1600;

  TogetherRole _role = TogetherRole.none;
  String? _code;
  String _roomName = '';
  String _hostName = '';
  String _nickname = '';
  String? _memberToken;
  bool _allowGuestControl = true;
  List<RoomMember> _members = const [];
  bool _closed = false;
  bool _busy = false;
  bool _addingTrack = false;
  String? _error;
  String? _notice;
  int _stateVersion = 0;
  int _lastSyncLocalMs = 0;
  int _applying = 0;
  bool _pushing = false;
  bool _polling = false;
  bool _disposed = false;
  Timer? _heartbeat;
  Timer? _poll;
  Timer? _debounce;

  TogetherRole get role => _role;
  bool get isActive => _role != TogetherRole.none;
  bool get isHost => _role == TogetherRole.host;
  bool get isGuest => _role == TogetherRole.guest;
  String? get code => _code;
  String get roomName => _roomName;
  String get hostName => _hostName;
  String get nickname => _nickname;
  bool get allowGuestControl => _allowGuestControl;
  List<RoomMember> get members => _members;
  bool get closed => _closed;
  bool get busy => _busy;
  bool get addingTrack => _addingTrack;
  String? get error => _error;
  String? get notice => _notice;
  int get stateVersion => _stateVersion;
  int get lastSyncLocalMs => _lastSyncLocalMs;

  /// Guests can control playback only while the host allows it and the room
  /// is open.
  bool get canControlPlayback => isHost || (isGuest && _allowGuestControl && !_closed);

  /// Every member may add songs to the shared queue while the room is open.
  bool get canAddToQueue => isActive && !_closed;

  /// The single line shown in the mini player while a room is active.
  String get bannerText {
    if (!isActive) return '';
    if (_closed) return '一起听 · 房间已关闭';
    final who = isHost ? '我是房主' : '跟随 $hostName';
    final mode = isGuest && !_allowGuestControl ? ' · 仅房主可控制' : '';
    return '一起听 · $code · $who$mode';
  }

  int get secondsSinceSync => _lastSyncLocalMs == 0 ? 0 : ((DateTime.now().millisecondsSinceEpoch - _lastSyncLocalMs) / 1000).floor();

  void _setBusy(bool value) {
    _busy = value;
    if (!_disposed) notifyListeners();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ------------------------------------------------------------------- host

  /// Creates a room from the current play queue and starts syncing it.
  Future<bool> hostRoom({required String nickname, String roomName = '', bool allowGuestControl = true}) async {
    if (isActive) return true;
    if (!online.isConfigured) {
      _error = '请先在设置中填写服务器地址，再启用一起听';
      _notify();
      return false;
    }
    if (player.queue.isEmpty) {
      _error = '播放队列为空，先播放一首歌再发起一起听';
      _notify();
      return false;
    }
    _setBusy(true);
    _error = null;
    _notice = null;
    try {
      final api = online.requireApi();
      final queue = player.queue;
      final index = player.currentIndex.clamp(0, queue.length - 1);
      final nick = nickname.trim().isEmpty ? '房主' : nickname.trim();
      final session = await api.createRoom(
        nickname: nick,
        name: roomName.trim(),
        allowGuestControl: allowGuestControl,
        queue: queue.map(trackToWire).toList(),
        currentIndex: index,
        positionMs: player.position.inMilliseconds,
        isPlaying: player.isPlaying,
      );
      _role = TogetherRole.host;
      _code = session.code;
      _memberToken = session.memberToken;
      _nickname = nick;
      _closed = false;
      _notice = '房间已创建，好友输入房间号即可一起听；大家都可以在搜索页加歌';
      _applyRoomMeta(session.room);
      _startHeartbeat();
      _setBusy(false);
      return true;
    } on ApiException catch (e) {
      _error = e.isNetwork ? '${e.message}（${online.baseUrl}）' : e.message;
      if (e.isNetwork) unawaited(online.checkConnection(silent: true));
      _setBusy(false);
      return false;
    } catch (e) {
      _error = '创建房间失败：$e';
      _setBusy(false);
      return false;
    }
  }

  // ------------------------------------------------------------------ guest

  Future<bool> joinRoom({required String code, required String nickname}) async {
    if (!online.isConfigured) {
      _error = '请先在设置中填写服务器地址，再启用一起听';
      _notify();
      return false;
    }
    final cleaned = code.trim().toUpperCase();
    if (cleaned.isEmpty) {
      _error = '请输入房间号';
      _notify();
      return false;
    }
    if (isActive) await leave();
    _setBusy(true);
    _error = null;
    _notice = null;
    try {
      final api = online.requireApi();
      final nick = nickname.trim().isEmpty ? '听众' : nickname.trim();
      final res = await api.joinRoom(cleaned, nickname: nick);
      _role = TogetherRole.guest;
      _code = res.code;
      _memberToken = res.memberToken;
      _nickname = nick;
      _closed = false;
      _notice = '已加入房间，正在同步到房间当前进度；在搜索页可以把歌曲加入一起听队列';
      _applyRoomMeta(res.room);
      _startPolling();
      // Start at the exact room position (not from 0) so every phone is in step.
      await _applyRemote(res.room);
      _setBusy(false);
      unawaited(_pollOnce());
      return true;
    } on ApiException catch (e) {
      _error = e.isNetwork ? '${e.message}（${online.baseUrl}）' : e.message;
      if (e.isNetwork) unawaited(online.checkConnection(silent: true));
      _role = TogetherRole.none;
      _code = null;
      _memberToken = null;
      _setBusy(false);
      return false;
    } catch (e) {
      _error = '加入房间失败：$e';
      _role = TogetherRole.none;
      _setBusy(false);
      return false;
    }
  }

  // ---------------------------------------------------------------- controls

  /// Adds [track] to the shared room queue. Works for both host and guests,
  /// regardless of who is allowed to control playback.
  Future<bool> addTrackToQueue(Track track) async {
    if (!isActive || _closed) {
      _error = _closed ? '房间已关闭，无法加歌' : '当前没有进行中的一起听房间';
      _notify();
      return false;
    }
    if (_addingTrack) return false;
    if (isHost) {
      final ok = await player.addToQueue(track);
      if (!ok) {
        _error = '这首歌已被拉黑，无法加入一起听队列';
        _notify();
        return false;
      }
      _notice = '已把「${track.title}」加入一起听队列';
      _error = null;
      _notify();
      unawaited(_pushState());
      return true;
    }
    final code = _code;
    final token = _memberToken;
    final api = online.apiOrNull;
    if (code == null || token == null || api == null) {
      _error = '与服务器的连接不可用，请稍后重试';
      ErrorLogService.record(ErrorLogCategory.sync, '一起听同步失败：服务器连接不可用');
      _notify();
      return false;
    }
    _addingTrack = true;
    _notify();
    try {
      final state = await api.addRoomTrack(code, memberToken: token, track: trackToWire(track));
      if (_disposed || _code != code) return false;
      _applyRoomMeta(state);
      // Keep the local track object so this device resolves it with its own sources.
      await _applyRemote(state, overrides: {track.id: track});
      _notice = '已把「${track.title}」加入一起听队列';
      _error = null;
      return true;
    } on ApiException catch (e) {
      _error = e.isNetwork ? '${e.message}（${online.baseUrl}）' : e.message;
      if (e.isNetwork) unawaited(online.checkConnection(silent: true));
      return false;
    } catch (e) {
      _error = '加入一起听队列失败：$e';
      return false;
    } finally {
      _addingTrack = false;
      _notify();
    }
  }

  Future<void> setGuestControl(bool allow) async {
    if (!isHost || _closed) return;
    _allowGuestControl = allow;
    _notice = allow ? '成员现在可以控制播放' : '已关闭成员控制，只有你能切歌与暂停（成员仍可往队列加歌）';
    _notify();
    await _pushState();
  }

  /// Host: force an immediate push. Guest: poll right away.
  Future<void> syncNow() async {
    if (!isActive) return;
    if (isHost) {
      await _pushState();
    } else {
      await _pollOnce();
    }
  }

  /// Leaves the room. When the host leaves, the service closes the room for
  /// everyone; guests simply disappear from the member list.
  Future<void> leave() async {
    final api = online.apiOrNull;
    final code = _code;
    final token = _memberToken;
    await _stopLocal();
    if (api != null && code != null && token != null) {
      try {
        await api.leaveRoom(code, memberToken: token);
      } catch (_) {
        // Leaving is best-effort: the local room state is already cleared.
      }
    }
  }

  Future<void> dismissClosed() async {
    await _stopLocal();
  }

  Future<void> _stopLocal() async {
    _heartbeat?.cancel();
    _poll?.cancel();
    _debounce?.cancel();
    _heartbeat = null;
    _poll = null;
    _debounce = null;
    _role = TogetherRole.none;
    _code = null;
    _memberToken = null;
    _members = const [];
    _closed = false;
    _busy = false;
    _addingTrack = false;
    _error = null;
    _notice = null;
    _allowGuestControl = true;
    _roomName = '';
    _hostName = '';
    _lastSyncLocalMs = 0;
    _notify();
  }

  // ---------------------------------------------------------------- internals

  void _applyRoomMeta(RoomState s) {
    _roomName = s.name;
    _hostName = s.hostName;
    _allowGuestControl = s.allowGuestControl;
    _members = s.members;
    _closed = s.closed;
    _stateVersion = s.stateVersion;
    _lastSyncLocalMs = DateTime.now().millisecondsSinceEpoch;
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(_heartbeatEvery, (_) {
      if (_disposed || !isHost || _closed) return;
      unawaited(_heartbeatTick());
    });
  }

  /// Host heartbeat. Always reads the room first so songs added by guests are
  /// merged before publishing the host state; higher state versions (guest
  /// playback control or queue additions) are followed immediately.
  Future<void> _heartbeatTick() async {
    if (_disposed || !isHost || _closed || _pushing) return;
    final code = _code;
    final token = _memberToken;
    final api = online.apiOrNull;
    if (code == null || token == null || api == null) return;
    try {
      final state = await api.getRoomState(code, memberToken: token);
      if (_disposed || _code != code || !isHost) return;
      if (state.closed) {
        _applyRoomMeta(state);
        _markClosed('房间已关闭');
        _notify();
        return;
      }
      if (state.stateVersion != _stateVersion) {
        _applyRoomMeta(state);
        _notify();
        await _applyRemote(state);
      }
    } catch (_) {
      // Fall through to pushing; transient errors are handled there.
    }
    await _pushState(skipHostSync: true);
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(_pollEvery, (_) {
      if (_disposed || !isGuest) return;
      unawaited(_pollOnce());
    });
  }

  void _onPlaybackEvent() {
    if (_disposed || _applying > 0 || !isActive || _closed) return;
    if (!canControlPlayback) return;
    _debounce?.cancel();
    _debounce = Timer(_debounceDelay, () {
      if (_disposed || !isActive || _closed) return;
      if (!canControlPlayback) return;
      unawaited(_pushState());
    });
  }

  Future<void> _pushState({bool skipHostSync = false}) async {
    if (_pushing || !isActive || _closed) return;
    final code = _code;
    final token = _memberToken;
    if (code == null || token == null) return;
    final api = online.apiOrNull;
    if (api == null) return;
    if (player.queue.isEmpty) return;
    _pushing = true;
    try {
      final host = isHost;
      if (host && !skipHostSync) {
        // Make sure no guest added songs or changed playback since our last
        // state before overwriting the room with our own snapshot.
        try {
          final latest = await api.getRoomState(code, memberToken: token);
          if (_disposed || _code != code) return;
          if (latest.closed) {
            _applyRoomMeta(latest);
            _markClosed('房间已关闭');
            _notify();
            return;
          }
          if (latest.stateVersion != _stateVersion) {
            _applyRoomMeta(latest);
            await _applyRemote(latest);
          }
        } catch (_) {}
      }
      final queue = player.queue;
      if (queue.isEmpty) return;
      final index = player.currentIndex.clamp(0, queue.length - 1);
      final state = await api.updateRoomState(
        code,
        memberToken: token,
        currentIndex: index,
        positionMs: player.position.inMilliseconds.clamp(0, 86400000),
        isPlaying: player.isPlaying,
        queue: host ? queue.map(trackToWire).toList() : null,
        allowGuestControl: host ? _allowGuestControl : null,
      );
      if (_disposed || _code != code) return;
      _applyRoomMeta(state);
      if (state.closed) {
        _markClosed('房间已关闭');
      } else if (_error != null) {
        _error = null;
      }
      _notify();
    } on ApiException catch (e) {
      if (_disposed || _code != code) return;
      _handleApiError(e, pushing: true);
    } catch (_) {
      // Never let a sync error crash playback.
    } finally {
      _pushing = false;
    }
  }

  Future<void> _pollOnce() async {
    if (_polling || !isGuest || _closed) return;
    final code = _code;
    final token = _memberToken;
    if (code == null || token == null) return;
    final api = online.apiOrNull;
    if (api == null) return;
    _polling = true;
    try {
      final state = await api.getRoomState(code, memberToken: token);
      if (_disposed || _code != code) return;
      _applyRoomMeta(state);
      if (state.closed) {
        _markClosed('房主已关闭房间');
        _notify();
        return;
      }
      if (_error != null) _error = null;
      await _applyRemote(state);
      _notify();
    } on ApiException catch (e) {
      if (_disposed || _code != code) return;
      _handleApiError(e, pushing: false);
    } catch (_) {
      // Ignore transient parse errors, the next poll will retry.
    } finally {
      _polling = false;
    }
  }

  void _handleApiError(ApiException e, {required bool pushing}) {
    if (e.code == 'not_a_member' || e.code == 'room_not_found' || e.code == 'room_closed') {
      _markClosed(e.message);
      _notify();
      return;
    }
    if (e.code == 'guest_control_disabled') {
      _allowGuestControl = false;
      _error = '房主已关闭成员控制播放';
      _notify();
      return;
    }
    if (e.isNetwork) {
      _error = pushing ? '同步失败，正在自动重试…' : '与服务器的连接中断，正在重试…';
      ErrorLogService.record(
        ErrorLogCategory.sync,
        pushing ? '一起听状态推送失败（网络异常）' : '一起听状态拉取失败（网络异常）',
        detail: e.message,
        level: 'warn',
      );
      unawaited(online.checkConnection(silent: true));
    } else {
      _error = e.message;
    }
    _notify();
  }

  void _markClosed(String reason) {
    _closed = true;
    _error = reason;
    _heartbeat?.cancel();
    _poll?.cancel();
    _heartbeat = null;
    _poll = null;
  }

  bool _sameQueue(List<Track> a, List<Track> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  /// Makes the local player follow [state]. Guarded by [_applying] so the
  /// resulting player callbacks never bounce back to the server.
  ///
  /// Queue entries that already exist locally keep their local objects (so the
  /// host keeps its local files and every device resolves online tracks with
  /// its own data sources); [overrides] injects freshly added local tracks.
  Future<void> _applyRemote(RoomState state, {Map<String, Track> overrides = const {}}) async {
    if (state.queue.isEmpty || _applying > 0) return;
    final localQueue = player.queue;
    final localById = <String, Track>{
      for (final t in localQueue) t.id: t,
      ...overrides,
    };
    final merged = state.queue.map((t) => localById[t.id] ?? t).toList();
    final index = state.currentIndex.clamp(0, merged.length - 1);
    final target = merged[index];
    final elapsed = state.isPlaying ? (state.serverNowMs - state.stateUpdatedAtMs).clamp(0, 600000) : 0;
    final targetPos = Duration(milliseconds: (state.positionMs + elapsed).clamp(0, 86400000));
    _applying++;
    try {
      final sameTrack = player.current?.id == target.id;
      if (!sameTrack) {
        // Start new tracks exactly at the room position instead of from 0.
        await player.playTrack(target, queue: merged, index: index, autoPlay: state.isPlaying, startPosition: targetPos);
        if (_code == null) return;
        if (!state.isPlaying) {
          if (player.isPlaying) await player.pause();
          if ((player.position - targetPos).inMilliseconds.abs() > 250) await player.seek(targetPos);
        }
        return;
      }
      if (!_sameQueue(localQueue, merged)) {
        await player.syncQueue(merged, index);
      }
      if (state.isPlaying != player.isPlaying) {
        if (state.isPlaying) {
          await player.resume();
        } else {
          await player.pause();
        }
      }
      final drift = (player.position - targetPos).inMilliseconds.abs();
      final tolerance = state.isPlaying ? _playingToleranceMs : _pausedToleranceMs;
      if (drift > tolerance) {
        await player.seek(targetPos);
      }
    } catch (e) {
      var msg = e.toString();
      if (msg.startsWith('Exception: ')) msg = msg.substring('Exception: '.length);
      _error = '跟随播放失败：${msg.split('\n').first}';
      ErrorLogService.record(ErrorLogCategory.sync, '一起听跟随播放失败', detail: msg);
    } finally {
      _applying--;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _heartbeat?.cancel();
    _poll?.cancel();
    _debounce?.cancel();
    super.dispose();
  }
}
