import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import '../models/app_settings.dart';
import '../models/source.dart';
import '../models/track.dart';
import 'cache_manager.dart';
import 'error_log_service.dart';
import 'queue_duplicate_policy.dart';
import 'settings_controller.dart';
import 'stats_controller.dart';
import 'storage_service.dart';

export 'queue_duplicate_policy.dart' show RepeatMode;

/// A hardware equalizer band exposed by the Android audio effect.
class EqBandInfo {
  final int index;
  final double centerFrequency;
  final double minDb;
  final double maxDb;
  double gainDb;
  EqBandInfo({required this.index, required this.centerFrequency, required this.minDb, required this.maxDb, required this.gainDb});
}

class PlayerController extends ChangeNotifier {
  final StorageService storage;
  final SettingsController? _settings;
  final ListeningStatsController? _stats;

  /// Optional audio cache. When set, replaying an online track uses the cached
  /// file, and streamed audio is copied into the cache in the background.
  CacheManager? cache;

  PlayerController(this.storage, {SettingsController? settings, ListeningStatsController? stats})
      : _settings = settings,
        _stats = stats {
    _equalizer = AndroidEqualizer();
    // Interruptions (other apps playing audio, phone calls, unplugging
    // headphones) are handled manually so the user's policy is respected.
    _player = AudioPlayer(
      handleInterruptions: false,
      audioPipeline: AudioPipeline(androidAudioEffects: [if (Platform.isAndroid) _equalizer]),
    );
  }

  late final AudioPlayer _player;
  late final AndroidEqualizer _equalizer;
  AndroidEqualizerParameters? _eqParams;
  List<EqBandInfo> _eqBands = const [];
  bool _eqAvailable = false;
  String? _eqMessage;
  Timer? _statsTimer;
  bool _errorSkipScheduled = false;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;
  bool _pausedByInterruption = false;
  bool _duckedByInterruption = false;
  final List<Track> _queue = [];
  int _currentIndex = -1;
  Track? _current;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  bool _isLoading = false;
  bool _sourceLoaded = false;
  String? _error;
  String? _lyric;
  String? _translation;
  bool _lyricLoading = false;
  RepeatMode _repeat = RepeatMode.all;
  bool _shuffle = false;
  ResolvedAudio? _resolved;
  Duration? _restoredPosition;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  Timer? _persistTimer;
  int _consecutiveErrors = 0;
  int _persistTicks = 0;
  bool _disposed = false;
  Timer? _sleepTicker;
  DateTime? _sleepAt;
  int? _sleepMinutes;
  bool _sleepAfterCurrent = false;
  /// Guards against duplicate completion events (just_audio can emit more
  /// than one completed/paused transition when pause()+seek() follow a
  /// completion, which previously let the second event fall through to next()).
  bool _completionHandled = false;
  /// Whether playback is supposed to be running (set by play/resume, cleared
  /// by an explicit pause/stop). Used to recover a failed load on resume.
  bool _wantAutoPlay = false;
  DateTime? _loadingStartedAt;
  bool _timeoutRetryInFlight = false;
  bool _lastAllowOther = false;
  InterruptionPolicy _lastInterruptionPolicy = InterruptionPolicy.pauseAndResume;
  final List<int> _shuffleHistory = [];

  // Wired by the app after all controllers are constructed.
  Future<ResolvedAudio> Function(Track track)? resolver;

  /// 本地优先解析：在线歌曲如果已经下载到本地（或曲库里有同一首歌的本地文件），
  /// 优先返回该本地文件，避免再去请求外部音乐源。
  ResolvedAudio? Function(Track track)? localFallback;

  /// Returns true when [track] is on the user's blacklist. Blacklisted tracks
  /// are never added to the queue automatically.
  bool Function(Track track)? isBlacklisted;

  /// Invoked whenever the playback state changes in a way that other devices
  /// (listen together) care about: track, playing state, seek or queue edits.
  void Function()? onPlaybackEvent;

  /// Invoked when a track actually starts playing so the library can persist
  /// its play counter for the "按播放次数" sort option.
  void Function(String trackId)? onTrackPlayStarted;

  /// Invoked when a duplicate (title + artist) queue add needs user confirmation.
  /// Returning false cancels the add. When unset, the add proceeds.
  Future<bool> Function(Track track)? confirmDuplicateQueueAdd;

  /// Tests that drive two players in one process can disable interruption
  /// handling so the players do not pause each other through audio focus.
  bool handleAudioInterruptions = true;

  bool get interrupted => _pausedByInterruption || _duckedByInterruption;

  Future<({String? lyric, String? translation})> Function(Track track, ResolvedAudio? audio)? lyricFetcher;
  Future<String?> Function(Track track)? artworkFetcher;

  FailurePolicy get failurePolicy => _settings?.failurePolicy ?? FailurePolicy.autoSkip;
  List<EqBandInfo> get equalizerBands => List.unmodifiable(_eqBands);
  bool get equalizerAvailable => _eqAvailable;
  String? get equalizerMessage => _eqMessage;
  bool get equalizerReady => _eqParams != null;

  List<Track> get queue => List.unmodifiable(_queue);
  int get currentIndex => _currentIndex;
  Track? get current => _current;
  Duration get position => _position;
  Duration get duration => _duration > Duration.zero ? _duration : (_current?.duration ?? Duration.zero);
  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;
  /// When the current load started, so the UI can show live wait time.
  DateTime? get loadingStartedAt => _loadingStartedAt;
  /// Whether the in-flight load is the automatic retry after a timeout.
  bool get loadRetrying => _timeoutRetryInFlight;
  /// User-configurable wait budget for resolving online sources.
  Duration get loadTimeout => Duration(seconds: _settings?.loadTimeoutSeconds ?? kDefaultLoadTimeoutSeconds);
  String? get error => _error;
  String? get lyric => _lyric;
  String? get translation => _translation;
  bool get lyricLoading => _lyricLoading;
  RepeatMode get repeat => _repeat;
  bool get shuffle => _shuffle;
  ResolvedAudio? get resolved => _resolved;
  bool get hasTrack => _current != null;

  // ------------------------------------------------------------ Sleep timer
  bool get sleepTimerActive => _sleepAt != null || _sleepAfterCurrent;
  DateTime? get sleepAt => _sleepAt;
  int? get sleepMinutes => _sleepMinutes;
  bool get sleepAfterCurrent => _sleepAfterCurrent;

  /// Remaining time before playback stops automatically, or null when no
  /// countdown timer is running.
  Duration? get sleepRemaining {
    final at = _sleepAt;
    if (at == null) return null;
    final diff = at.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Pauses playback after [minutes] and cancels any "after current" flag.
  void startSleepTimer(int minutes) {
    if (minutes <= 0) {
      cancelSleepTimer();
      return;
    }
    _sleepTicker?.cancel();
    _sleepAfterCurrent = false;
    _sleepMinutes = minutes;
    _sleepAt = DateTime.now().add(Duration(minutes: minutes));
    _sleepTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      final remaining = sleepRemaining;
      if (remaining != null && remaining <= Duration.zero) {
        _clearSleepState(notify: false);
        unawaited(pause());
        return;
      }
      notifyListeners();
    });
    notifyListeners();
  }

  /// Stops playback once the current track finishes.
  void startSleepAfterCurrent() {
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepAt = null;
    _sleepMinutes = null;
    _sleepAfterCurrent = true;
    _completionHandled = false;
    notifyListeners();
  }

  void cancelSleepTimer() {
    final wasActive = sleepTimerActive;
    _clearSleepState(notify: false);
    if (wasActive) notifyListeners();
  }

  void _clearSleepState({bool notify = true}) {
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepAt = null;
    _sleepMinutes = null;
    _sleepAfterCurrent = false;
    if (notify && !_disposed) notifyListeners();
  }
  double get progress {
    final total = duration.inMilliseconds;
    if (total <= 0) return 0;
    return (_position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Future<void> init() async {
    _stateSub = _player.playerStateStream.listen((state) {
      final playing = state.playing && state.processingState != ProcessingState.completed;
      final changed = playing != _isPlaying;
      _isPlaying = playing;
      if (state.processingState == ProcessingState.completed) {
        _onCompleted();
      } else if (changed && playing) {
        // Playback just resumed after a stop/completion: allow the next
        // completion to be handled. Pause/seek transitions from a sleep stop
        // keep the guard so a duplicate completed event cannot advance next().
        _completionHandled = false;
      }
      if (changed) notifyListeners();
    });
    _posSub = _player.positionStream.listen((p) {
      if (_disposed) return;
      _position = p;
      // Fallback for Android/ExoPlayer cases where the track reaches its end
      // without emitting ProcessingState.completed: still honour the
      // "stop after current song" sleep option.
      if (_sleepAfterCurrent && _sourceLoaded && _duration > Duration.zero &&
          p >= _duration - const Duration(milliseconds: 250)) {
        _onCompleted();
      }
      notifyListeners();
    });
    _durSub = _player.durationStream.listen((d) {
      if (d != null && d > Duration.zero) {
        _duration = d;
        notifyListeners();
      }
    });
    _settings?.addListener(_onSettingsChanged);
    _configureAudioSession();
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      if (_isPlaying && _sourceLoaded && !_isLoading && _current != null) {
        _stats?.addListeningSecond(_current!);
        _persistTicks++;
        // Checkpoint the playback position regularly so closing the app from
        // recents restores the exact song and position next time.
        if (_persistTicks % 3 == 0) unawaited(_persist());
      }
    });
    await _restoreState();
  }

  void _onSettingsChanged() {
    if (_disposed) return;
    final allowOther = _settings?.allowPlayWithOtherMusic ?? false;
    final policy = _settings?.interruptionPolicy ?? InterruptionPolicy.pauseAndResume;
    final policyChanged = policy != _lastInterruptionPolicy;
    if (allowOther != _lastAllowOther || policyChanged) {
      // Apply the new conflict policy immediately (no app restart needed):
      // the audio-focus request type depends on the policy, so re-request
      // focus right away and undo any duck/pause state that no longer applies.
      if (policyChanged) {
        if (_duckedByInterruption && policy != InterruptionPolicy.duck && !allowOther) {
          _duckedByInterruption = false;
          unawaited(_player.setVolume(1.0));
        }
        notifyListeners();
      }
      unawaited(_reconfigureAudioFocus());
    }
    unawaited(_applyEqualizer());
  }

  void _emitPlaybackEvent() {
    if (!_disposed) onPlaybackEvent?.call();
  }

  // ------------------------------------------------- Audio focus / conflicts

  /// Configures the audio session once and listens for interruptions coming
  /// from other apps (music, videos, calls). just_audio's built-in handler is
  /// disabled so [SettingsController.interruptionPolicy] decides what happens.
  Future<void> _configureAudioSession() async {
    try {
      final session = await AudioSession.instance;
      final allowOther = _settings?.allowPlayWithOtherMusic ?? false;
      final policy = _settings?.interruptionPolicy ?? InterruptionPolicy.pauseAndResume;
      _lastAllowOther = allowOther;
      _lastInterruptionPolicy = policy;
      // 关闭「允许同时播放」且不是“降低音量”策略时请求独占音频焦点（gain），
      // 其它音乐会被暂停；允许同时播放或选择“降低音量”时改用
      // gainTransientMayDuck，让系统按可压低音量的方式下发焦点变化。
      final allowDuckFocus = allowsAudioDuckFocus(allowOtherMusic: allowOther, policy: policy);
      const base = AudioSessionConfiguration.music();
      await session.configure(AudioSessionConfiguration(
        avAudioSessionCategory: base.avAudioSessionCategory,
        avAudioSessionCategoryOptions: base.avAudioSessionCategoryOptions,
        avAudioSessionMode: base.avAudioSessionMode,
        avAudioSessionRouteSharingPolicy: base.avAudioSessionRouteSharingPolicy,
        avAudioSessionSetActiveOptions: base.avAudioSessionSetActiveOptions,
        androidAudioAttributes: base.androidAudioAttributes,
        androidAudioFocusGainType: allowDuckFocus ? AndroidAudioFocusGainType.gainTransientMayDuck : AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: base.androidWillPauseWhenDucked,
      ));
      await _interruptionSub?.cancel();
      _interruptionSub = session.interruptionEventStream.listen(_onInterruptionEvent);
      await _noisySub?.cancel();
      _noisySub = session.becomingNoisyEventStream.listen((_) {
        if (_isPlaying) unawaited(_safePause());
      });
    } catch (e) {
      debugPrint('audio session setup failed: $e');
    }
  }

  Future<void> _reconfigureAudioFocus() async {
    await _configureAudioSession();
    if (_isPlaying) {
      try {
        final session = await AudioSession.instance;
        await session.setActive(true);
      } catch (_) {}
    }
  }

  void _onInterruptionEvent(AudioInterruptionEvent event) {
    if (_disposed || !handleAudioInterruptions) return;
    final allowOther = _settings?.allowPlayWithOtherMusic ?? false;
    if (allowOther) {
      // 允许与其他音乐同时播放：不暂停、不压低音量，让两边的声音共存。
      return;
    }
    final policy = _settings?.interruptionPolicy ?? InterruptionPolicy.pauseAndResume;
    if (event.begin) {
      final action = interruptionActionFor(
        policy: policy,
        begin: true,
        wasPlaying: _isPlaying,
        pausedBySystem: false,
        allowOtherMusic: allowOther,
      );
      if (action == InterruptionAction.pause) {
        _pausedByInterruption = _isPlaying;
        unawaited(_safePause());
      } else if (action == InterruptionAction.duck) {
        _duckedByInterruption = _isPlaying;
        unawaited(_player.setVolume(0.25));
      }
    } else {
      if (_duckedByInterruption) {
        _duckedByInterruption = false;
        unawaited(_player.setVolume(1.0));
      }
      final shouldResume = _pausedByInterruption;
      _pausedByInterruption = false;
      if (shouldResume) {
        final action = interruptionActionFor(
          policy: policy,
          begin: false,
          wasPlaying: true,
          pausedBySystem: true,
          allowOtherMusic: allowOther,
        );
        if (action == InterruptionAction.resume && _current != null) {
          unawaited(_safePlay());
        }
      }
      notifyListeners();
    }
  }

  bool _isBlocked(Track track) => isBlacklisted?.call(track) ?? false;

  // ------------------------------------------------------------- Equalizer

  /// Loads hardware equalizer bands (Android) and applies the saved curve.
  Future<void> prepareEqualizer() async {
    await _applyEqualizer(forceLoadParameters: _eqParams == null);
  }

  Future<void> _applyEqualizer({bool forceLoadParameters = false}) async {
    if (!Platform.isAndroid) {
      _eqAvailable = false;
      _eqMessage = '当前平台不支持系统均衡器，设置已保存，在 Android 设备上自动生效';
      notifyListeners();
      return;
    }
    try {
      if (_eqParams == null || forceLoadParameters) {
        final params = await _equalizer.parameters.timeout(const Duration(seconds: 5));
        _eqParams = params;
        _eqBands = params.bands
            .map((b) => EqBandInfo(
                  index: b.index,
                  centerFrequency: b.centerFrequency,
                  minDb: params.minDecibels,
                  maxDb: params.maxDecibels,
                  gainDb: b.gain,
                ))
            .toList();
      }
      _eqAvailable = true;
      final curve = _settings?.eqCurve ?? List<double>.filled(kEqBandFrequencies.length, 0);
      final enabled = _settings?.eqEnabled ?? false;
      await _equalizer.setEnabled(enabled);
      for (final band in _eqParams!.bands) {
        final target = eqGainAtFrequency(curve, band.centerFrequency).clamp(_eqParams!.minDecibels, _eqParams!.maxDecibels).toDouble();
        await band.setGain(target);
        for (final info in _eqBands) {
          if (info.index == band.index) info.gainDb = target;
        }
      }
      _eqMessage = enabled ? null : '均衡器已关闭，开启后立即生效';
      notifyListeners();
    } on TimeoutException {
      _eqAvailable = _eqParams != null;
      _eqMessage = '播放一首歌后即可加载设备均衡器';
      notifyListeners();
    } catch (e) {
      _eqAvailable = false;
      var msg = e.toString();
      if (msg.startsWith('Exception: ')) msg = msg.substring('Exception: '.length);
      _eqMessage = '系统均衡器不可用：${msg.split('\n').first}';
      notifyListeners();
    }
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    await _settings?.setEqEnabled(enabled);
    notifyListeners();
    await _applyEqualizer();
  }

  Future<void> setEqualizerPreset(String id) async {
    await _settings?.setEqPreset(id);
    await _applyEqualizer();
  }

  Future<void> setEqualizerBand(int bandIndex, double db) async {
    await _settings?.setEqBandGain(bandIndex, db);
    await _applyEqualizer();
  }

  Future<void> resetEqualizer() async {
    await _settings?.resetEq();
    await _applyEqualizer();
  }

  Future<void> _restoreState() async {
    final data = await storage.readMap('player.json');
    if (data == null) return;
    try {
      final list = (data['queue'] as List?)?.whereType<Map>().map((e) => Track.fromJson(Map<String, dynamic>.from(e))).toList() ?? [];
      final index = (data['index'] as num?)?.toInt() ?? -1;
      if (list.isEmpty || index < 0 || index >= list.length) return;
      // Only restore local tracks that still exist.
      final valid = <Track>[];
      var newIndex = 0;
      for (var i = 0; i < list.length; i++) {
        final t = list[i];
        if (t.isLocal && t.filePath != null && !_fileExists(t.filePath!)) continue;
        if (i == index) newIndex = valid.length;
        valid.add(t);
      }
      if (valid.isEmpty) return;
      _queue
        ..clear()
        ..addAll(valid);
      _currentIndex = newIndex.clamp(0, valid.length - 1);
      _current = _queue[_currentIndex];
      _position = Duration(milliseconds: (data['positionMs'] as num?)?.toInt() ?? 0);
      _duration = _current?.duration ?? Duration.zero;
      _restoredPosition = _position;
      _repeat = RepeatMode.values.firstWhere((e) => e.name == data['repeat'], orElse: () => RepeatMode.all);
      _shuffle = data['shuffle'] == true;
      _sourceLoaded = false;
      _lyric = _fallbackLyric(_current!);
      notifyListeners();
    } catch (e) {
      debugPrint('restore player failed: $e');
    }
  }

  bool _fileExists(String path) {
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 800), _persist);
  }

  Future<void> _persist() async {
    if (_current == null) {
      await storage.writeMap('player.json', {'queue': const [], 'index': -1, 'positionMs': 0, 'repeat': _repeat.name, 'shuffle': _shuffle});
      return;
    }
    final trimmed = _queue.length > 60 ? _queue.sublist(_queue.length - 60) : _queue;
    var idx = _currentIndex;
    if (_queue.length > 60) idx = idx - (_queue.length - 60);
    await storage.writeMap('player.json', {
      'queue': trimmed.map((e) => e.toJson()).toList(),
      'index': idx,
      'positionMs': _position.inMilliseconds,
      'repeat': _repeat.name,
      'shuffle': _shuffle,
    });
  }

  String? _fallbackLyric(Track track) {
    if (track.lyric != null && track.lyric!.trim().isNotEmpty) return track.lyric;
    return null;
  }

  // ------------------------------------------------------------- Playback API

  Future<void> playTrack(Track track, {List<Track>? queue, int? index, bool autoPlay = true, Duration? startPosition}) async {
    if (queue != null && queue.isNotEmpty) {
      final filtered = <Track>[];
      var newIndex = -1;
      for (var i = 0; i < queue.length; i++) {
        final t = queue[i];
        if (t.id == track.id) {
          newIndex = filtered.length;
          filtered.add(t);
        } else if (!_isBlocked(t)) {
          filtered.add(t);
        }
      }
      if (newIndex < 0) {
        filtered.insert(0, track);
        newIndex = 0;
      }
      _queue
        ..clear()
        ..addAll(filtered);
      _currentIndex = newIndex;
    } else if (!_queue.any((t) => t.id == track.id)) {
      _queue
        ..clear()
        ..add(track);
      _currentIndex = 0;
    } else {
      _currentIndex = _queue.indexWhere((t) => t.id == track.id);
    }
    await _loadTrack(track, autoPlay: autoPlay, startPosition: startPosition);
  }

  /// Plays a single track without replacing the existing queue. If the track is
  /// not already in the queue it is inserted right after the current song, so
  /// browsing a playlist or library and tapping a song never silently wipes
  /// the user's queue — only an explicit "使用此歌单" / "播放全部" does that.
  Future<void> playTrackKeepQueue(Track track, {bool autoPlay = true, bool ignoreBlacklist = false}) async {
    // Blacklisted songs are kept out of playlists / queue additions, but an
    // explicit tap on a song (e.g. from 最近播放) must always start playback.
    if (!ignoreBlacklist && _isBlocked(track)) return;
    final exact = _queue.indexWhere((t) => t.id == track.id);
    if (exact >= 0) {
      _currentIndex = exact;
      await _loadTrack(track, autoPlay: autoPlay);
      return;
    }
    final decision = _resolveDuplicate(track);
    switch (decision.action) {
      case QueueAddAction.keepExisting:
        _currentIndex = decision.existingIndex;
        await _loadTrack(_queue[decision.existingIndex], autoPlay: autoPlay);
        return;
      case QueueAddAction.ask:
        final ok = await confirmDuplicateQueueAdd?.call(track) ?? true;
        if (!ok) return;
        _queue[decision.existingIndex] = track;
        _currentIndex = decision.existingIndex;
        notifyListeners();
        _emitPlaybackEvent();
        _schedulePersist();
        await _loadTrack(track, autoPlay: autoPlay);
        return;
      case QueueAddAction.replace:
        _queue[decision.existingIndex] = track;
        _currentIndex = decision.existingIndex;
        notifyListeners();
        _emitPlaybackEvent();
        _schedulePersist();
        await _loadTrack(track, autoPlay: autoPlay);
        return;
      case QueueAddAction.add:
        final insertAt = (_currentIndex + 1).clamp(0, _queue.length);
        _queue.insert(insertAt, track);
        _currentIndex = insertAt;
        await _loadTrack(track, autoPlay: autoPlay);
        return;
    }
  }

  Future<void> _loadTrack(Track track, {bool autoPlay = true, Duration? startPosition}) async {
    final same = _current?.id == track.id && _sourceLoaded && _error == null;
    _current = track;
    _consecutiveErrors = 0;
    if (same) {
      _error = null;
      if (startPosition != null && (startPosition - _position).inMilliseconds.abs() > 500) {
        await seek(startPosition);
      }
      if (autoPlay) {
        _wantAutoPlay = true;
        if (!_isPlaying) unawaited(_safePlay());
      }
      notifyListeners();
      _emitPlaybackEvent();
      return;
    }
    _sourceLoaded = false;
    if (startPosition != null) _restoredPosition = startPosition;
    await _loadCurrent(autoPlay: autoPlay);
  }

  /// Replaces the queue (used when other members add songs in listen-together)
  /// without restarting the current track.
  Future<void> syncQueue(List<Track> queue, int currentIndex) async {
    if (queue.isEmpty) return;
    final idx = currentIndex.clamp(0, queue.length - 1);
    _queue
      ..clear()
      ..addAll(queue);
    _currentIndex = idx;
    _current = _queue[idx];
    notifyListeners();
    _schedulePersist();
  }

  /// Pauses playback without toggling (used by listen-together sync).
  Future<void> pause() async {
    _wantAutoPlay = false;
    if (!_isPlaying) return;
    await _safePause();
    _emitPlaybackEvent();
    _schedulePersist();
  }

  /// Resumes the current track without toggling (loads it first if needed).
  Future<void> resume() async {
    if (_current == null) return;
    _wantAutoPlay = true;
    if (!_sourceLoaded || _error != null) {
      await _loadCurrent(autoPlay: true);
      return;
    }
    if (_player.processingState == ProcessingState.completed) {
      await _safeSeek(Duration.zero);
    }
    unawaited(_safePlay());
    _emitPlaybackEvent();
  }

  Future<void> togglePlayPause() async {
    final track = _current;
    if (track == null) return;
    if (!_sourceLoaded || _error != null) {
      _wantAutoPlay = true;
      await _loadCurrent(autoPlay: true);
      return;
    }
    if (_isPlaying) {
      _wantAutoPlay = false;
      await _safePause();
    } else {
      _wantAutoPlay = true;
      if (_player.processingState == ProcessingState.completed) {
        await _safeSeek(Duration.zero);
      }
      unawaited(_safePlay());
    }
    _emitPlaybackEvent();
    _schedulePersist();
  }

  /// Called when the app returns to the foreground. If playback was supposed
  /// to continue but the last load failed or never finished (for example a
  /// source lookup timed out while the screen was off), try again now that
  /// the app is active and the network is available.
  Future<void> onAppResumed() async {
    if (_disposed || _isLoading) return;
    final track = _current;
    if (track == null || !_wantAutoPlay) return;
    if (_sourceLoaded && _error == null) return;
    ErrorLogService.usage(
      '回到前台，重新加载：${track.title} - ${track.displayArtist}',
      detail: _error ?? '上次加载未完成',
    );
    _error = null;
    _consecutiveErrors = 0;
    _errorSkipScheduled = false;
    await _loadCurrent(autoPlay: true);
  }

  Future<void> _loadCurrent({bool autoPlay = true, bool timeoutRetry = false}) async {
    final track = _current;
    if (track == null) return;
    _wantAutoPlay = autoPlay;
    _completionHandled = false;
    _isLoading = true;
    _error = null;
    _loadingStartedAt = DateTime.now();
    _timeoutRetryInFlight = timeoutRetry;
    _lyricLoading = true;
    _resolved = null;
    _lyric = _fallbackLyric(track);
    _translation = null;
    _duration = track.duration ?? Duration.zero;
    _position = _restoredPosition ?? Duration.zero;
    notifyListeners();
    try {
      ResolvedAudio audio;
      if (track.isLocal) {
        if (track.assetPath != null) {
          audio = ResolvedAudio(assetPath: track.assetPath);
        } else if (track.filePath != null) {
          audio = ResolvedAudio(url: Uri.file(track.filePath!).toString());
        } else {
          throw '本地文件路径缺失';
        }
      } else {
        // 本地优先：已下载 / 曲库中存在的同一首歌直接播放本地文件，
        // 不再请求外部音源（歌单、队列中的在线条目同样生效）。
        ResolvedAudio? local;
        try {
          local = localFallback?.call(track);
        } catch (_) {
          local = null;
        }
        if (local != null && local.isPlayable) {
          audio = local;
        } else {
          // Replaying an online track: prefer the cached file so it doesn't
          // re-download.
          final cached = cache?.cachedFileFor(track.id);
          if (cached != null && cached.existsSync()) {
            audio = ResolvedAudio(url: Uri.file(cached.path).toString());
          } else {
            final fn = resolver;
            if (fn == null) throw '未配置在线音源解析器';
            // Overall wait budget: the user-configurable loading timeout.
            audio = await fn(track).timeout(loadTimeout);
          }
        }
      }
      if (audio.assetPath != null) {
        await _player.setAsset(audio.assetPath!);
      } else if (track.isLocal && track.filePath != null) {
        await _player.setFilePath(track.filePath!);
      } else if (audio.url != null && audio.url!.isNotEmpty) {
        await _player.setAudioSource(AudioSource.uri(
          Uri.parse(audio.url!),
          headers: audio.headers.isEmpty ? null : audio.headers,
        ));
        // Best-effort: copy a streamed HTTP source into the cache in the
        // background so the next play is instant and offline-friendly.
        _cacheInBackground(track, audio);
      } else {
        throw '没有可播放的音源地址';
      }
      _resolved = audio;
      _sourceLoaded = true;
      _isLoading = false;
      _loadingStartedAt = null;
      _timeoutRetryInFlight = false;
      _consecutiveErrors = 0;
      _errorSkipScheduled = false;
      _duration = _player.duration ?? _duration;
      unawaited(_applyEqualizer(forceLoadParameters: _eqParams == null));
      final restored = _restoredPosition;
      _restoredPosition = null;
      if (restored != null && restored > Duration.zero) {
        try {
          await _player.seek(restored);
          _position = restored;
        } catch (_) {}
      }
      if (autoPlay) {
        ErrorLogService.usage(
          '开始播放：${track.title} - ${track.displayArtist}',
          detail: [
            '来源：${track.isLocal ? '本地文件' : '在线音源'}',
            if ((audio.resolvedBy ?? '').isNotEmpty) '解析：${audio.resolvedBy}',
            if ((audio.quality ?? '').isNotEmpty) '音质：${audio.quality}',
          ].join('\n'),
        );
        unawaited(_safePlay());
        _stats?.recordPlay(track);
        try {
          onTrackPlayStarted?.call(track.id);
        } catch (_) {}
      }
      notifyListeners();
      _emitPlaybackEvent();
      _schedulePersist();
      unawaited(_loadLyricAndArtwork(track, audio));
    } catch (e) {
      final timedOut = _isTimeoutError(e);
      final budget = loadTimeout.inSeconds;
      // Auto-retry once on timeout when enabled: a second resolve often
      // recovers when the previous attempt hit a slow source.
      if (timedOut && !timeoutRetry && (_settings?.autoRetryOnTimeout ?? true) && !_disposed && _current?.id == track.id) {
        ErrorLogService.usage(
          '加载超时，自动重试 1 次：${track.title} - ${track.displayArtist}',
          detail: '等待 $budget 秒未拿到可用音源',
          level: 'warn',
        );
        _isLoading = true;
        _timeoutRetryInFlight = true;
        _error = null;
        _loadingStartedAt = DateTime.now();
        notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (_disposed || _current?.id != track.id) return;
        await _loadCurrent(autoPlay: autoPlay, timeoutRetry: true);
        return;
      }
      _isLoading = false;
      _loadingStartedAt = null;
      _timeoutRetryInFlight = false;
      _sourceLoaded = false;
      _error = timedOut
          ? '加载超时（等待 $budget 秒未拿到可用音源${timeoutRetry ? '，已自动重试 1 次仍失败' : ''}）。可点击「重试一次」，或在「设置 → 播放 → 等待加载秒数」调大等待时间'
          : _friendlyError(e);
      ErrorLogService.usage(
        '播放加载失败：${track.title} - ${track.displayArtist}',
        detail: '${timedOut ? '等待 $budget 秒超时' : _friendlyError(e)}\n$e',
        level: timedOut ? 'warn' : 'error',
      );
      _lyricLoading = false;
      notifyListeners();
      _handlePlayFailure();
    }
  }

  bool _isTimeoutError(Object e) {
    if (e is TimeoutException) return true;
    final msg = e.toString();
    return msg.contains('超时') || msg.contains('TimeoutException') || msg.contains('Timeout');
  }

  String _friendlyError(Object e) {
    var s = e.toString();
    if (s.startsWith('Exception: ')) s = s.substring('Exception: '.length);
    if (s.startsWith('PlayerException')) {
      return '音频加载失败，可能是文件损坏或网络音源已失效';
    }
    return s;
  }

  /// Downloads [audio.url] into the cache in the background. Best-effort:
  /// failures are swallowed so they never affect playback.
  void _cacheInBackground(Track track, ResolvedAudio audio) {
    final mgr = cache;
    final url = audio.url;
    if (mgr == null || url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return;
    if (mgr.cachedFileFor(track.id) != null) return;
    unawaited(() async {
      try {
        final client = http.Client();
        try {
          final req = http.Request('GET', uri);
          req.followRedirects = true;
          req.maxRedirects = 6;
          audio.headers.forEach((k, v) {
            if (k.toLowerCase() == 'accept-encoding') return;
            req.headers[k] = v;
          });
          if (!req.headers.keys.any((k) => k.toLowerCase() == 'user-agent')) {
            req.headers['User-Agent'] = 'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 LuneMusic/1.0';
          }
          final resp = await client.send(req).timeout(const Duration(seconds: 45));
          if (resp.statusCode < 200 || resp.statusCode >= 300) return;
          final ext = _cacheExtension(url, resp.headers['content-type']);
          final tmp = File('${storage.cacheDir.path}${Platform.pathSeparator}tmp_${DateTime.now().microsecondsSinceEpoch}.$ext');
          final sink = tmp.openWrite();
          await for (final chunk in resp.stream.timeout(const Duration(seconds: 30))) {
            sink.add(chunk);
          }
          await sink.flush();
          await sink.close();
          await mgr.cache(track.id, tmp, extension: ext);
          try {
            if (await tmp.exists()) await tmp.delete();
          } catch (_) {}
        } finally {
          client.close();
        }
      } catch (_) {
        // Cache miss is harmless.
      }
    }());
  }

  String _cacheExtension(String url, String? contentType) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    for (final ext in ['.mp3', '.flac', '.m4a', '.mp4', '.ogg', '.opus', '.wav', '.aac']) {
      if (path.endsWith(ext)) return ext.substring(1);
    }
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('flac')) return 'flac';
    if (ct.contains('mpeg') || ct.contains('mp3')) return 'mp3';
    if (ct.contains('mp4') || ct.contains('m4a') || ct.contains('aac')) return 'm4a';
    if (ct.contains('ogg')) return 'ogg';
    if (ct.contains('wav')) return 'wav';
    return 'mp3';
  }

  Future<void> _loadLyricAndArtwork(Track track, ResolvedAudio audio) async {
    String? lyric = audio.lyric ?? _fallbackLyric(track);
    String? translation = audio.translation;
    try {
      if (track.isLocal) {
        lyric ??= _fallbackLyric(track);
      } else if (lyric == null || lyric.trim().isEmpty) {
        // Prefer a previously cached lyric so online tracks keep their lyrics
        // across restarts and app upgrades without re-fetching.
        final cached = await storage.readLyric(track.id);
        lyric = cached?['lyric'] as String?;
        translation = cached?['translation'] as String?;
        if (lyric == null || lyric.trim().isEmpty) {
          final fn = lyricFetcher;
          if (fn != null) {
            final res = await fn(track, audio);
            lyric = res.lyric;
            translation = res.translation;
            if (lyric != null && lyric.trim().isNotEmpty) {
              unawaited(storage.writeLyric(track.id, lyric: lyric, translation: translation));
            }
          }
        }
      }
    } catch (e) {
      debugPrint('lyric load failed: $e');
    }
    if (_current?.id != track.id) return;
    _lyric = (lyric != null && lyric.trim().isNotEmpty) ? lyric : null;
    _translation = translation;
    _lyricLoading = false;
    notifyListeners();

    // Artwork enrichment (LX pic / plugin artwork) is best-effort.
    if (!track.isLocal && (track.artworkUrl == null || track.artworkUrl!.isEmpty)) {
      try {
        final artFn = artworkFetcher;
        final art = artFn == null ? null : await artFn(track);
        if (art != null && _current?.id == track.id) {
          _resolved = ResolvedAudio(
            url: audio.url,
            assetPath: audio.assetPath,
            headers: audio.headers,
            lyric: _lyric,
            translation: _translation,
            artworkUrl: art,
            quality: audio.quality,
            resolvedBy: audio.resolvedBy,
          );
          notifyListeners();
        }
      } catch (_) {}
    }
  }

  /// Starts/resumes playback without ever letting a platform error escape as
  /// an uncaught async exception. A streaming error is surfaced through the
  /// regular failure path so the UI can offer a retry instead of the app
  /// silently dying mid-song.
  Future<void> _safePlay() async {
    try {
      await _player.play();
    } on PlayerInterruptedException {
      // Superseded by a newer play()/stop() request; not a playback error.
    } catch (e, st) {
      if (_disposed) return;
      debugPrint('playback failed: $e');
      ErrorLogService.usage(
        '播放出错：${_current?.title ?? '未知歌曲'}',
        detail: '${_friendlyError(e)}\n$st',
        level: 'error',
      );
      _isPlaying = false;
      _sourceLoaded = false;
      _error = _friendlyError(e);
      notifyListeners();
      _handlePlayFailure();
    }
  }

  Future<void> _safePause() async {
    try {
      await _player.pause();
    } catch (e) {
      debugPrint('pause failed: $e');
    }
  }

  Future<void> _safeStop() async {
    try {
      await _player.stop();
    } catch (e) {
      debugPrint('stop failed: $e');
    }
  }

  Future<void> _safeSeek(Duration position) async {
    try {
      await _player.seek(position);
    } catch (e) {
      debugPrint('seek failed: $e');
    }
  }

  Future<void> _replayFromStart() async {
    await _safeSeek(Duration.zero);
    await _safePlay();
  }

  void _handlePlayFailure() {
    final policy = failurePolicy;
    if (policy == FailurePolicy.stopPlayback) {
      _wantAutoPlay = false;
      unawaited(_safeStop());
      _isPlaying = false;
      notifyListeners();
      return;
    }
    if (policy != FailurePolicy.autoSkip) {
      // pauseAndPrompt: keep the failure visible and wait for an explicit
      // retry / skip. Nothing is retried automatically.
      return;
    }
    // autoSkip: skip at most 3 consecutive failed tracks, then stay paused on
    // the failed item so repeated failures can never loop forever.
    if (_queue.length <= 1 || _consecutiveErrors >= 3 || _errorSkipScheduled) return;
    _consecutiveErrors++;
    _errorSkipScheduled = true;
    final failedId = _current?.id;
    Timer(const Duration(milliseconds: 900), () {
      _errorSkipScheduled = false;
      if (_disposed) return;
      if (_error != null && _current?.id == failedId) {
        unawaited(next(auto: true, fromError: true));
      }
    });
  }

  /// Explicit user-initiated retry of the failed track. Resets the failure
  /// budget; if it fails again the current policy applies once more.
  Future<void> retryCurrent() async {
    if (_current == null || _isLoading) return;
    _error = null;
    _sourceLoaded = false;
    _consecutiveErrors = 0;
    _errorSkipScheduled = false;
    notifyListeners();
    await _loadCurrent(autoPlay: true);
  }

  /// Explicit skip after a failure (always allowed, resets failure budget).
  Future<void> skipAfterError() async {
    if (_queue.length <= 1) {
      await retryCurrent();
      return;
    }
    _error = null;
    _sourceLoaded = false;
    _consecutiveErrors = 0;
    _errorSkipScheduled = false;
    notifyListeners();
    await next(auto: true, fromError: true);
  }

  void _onCompleted() {
    if (_disposed || _completionHandled) return;
    _completionHandled = true;
    if (_sleepAfterCurrent) {
      _wantAutoPlay = false;
      _clearSleepState(notify: false);
      _isPlaying = false;
      _position = Duration.zero;
      unawaited(_safePause());
      unawaited(_safeSeek(Duration.zero));
      notifyListeners();
      _emitPlaybackEvent();
      return;
    }
    if (_repeat == RepeatMode.one) {
      _completionHandled = false;
      unawaited(_replayFromStart());
      return;
    }
    _completionHandled = false;
    unawaited(next(auto: true));
  }

  Future<void> next({bool auto = false, bool fromError = false}) async {
    if (_queue.isEmpty) return;
    if (auto && _repeat == RepeatMode.one && !fromError) {
      await _safeSeek(Duration.zero);
      unawaited(_safePlay());
      return;
    }
    int nextIndex;
    if (_shuffle && _queue.length > 1) {
      var candidate = _currentIndex;
      var guard = 0;
      while (candidate == _currentIndex && guard < 12) {
        candidate = _randomIndex(_queue.length);
        guard++;
      }
      nextIndex = candidate;
      if (_currentIndex >= 0 && _currentIndex < _queue.length) {
        _shuffleHistory.add(_currentIndex);
        if (_shuffleHistory.length > 60) _shuffleHistory.removeAt(0);
      }
    } else {
      nextIndex = _currentIndex + 1;
      if (nextIndex >= _queue.length) {
        if (auto && !fromError && _repeat == RepeatMode.off) {
          await _safePause();
          await _safeSeek(Duration.zero);
          _position = Duration.zero;
          notifyListeners();
          _emitPlaybackEvent();
          return;
        }
        nextIndex = 0;
      }
    }
    if (nextIndex == _currentIndex && _queue.length == 1) {
      await _safeSeek(Duration.zero);
      unawaited(_safePlay());
      return;
    }
    _currentIndex = nextIndex;
    _current = _queue[_currentIndex];
    _sourceLoaded = false;
    _restoredPosition = null;
    await _loadCurrent(autoPlay: true);
  }

  int _randomIndex(int length) {
    final now = DateTime.now().microsecondsSinceEpoch;
    return now % length;
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
    if (_position.inSeconds > 3 && _sourceLoaded) {
      await seek(Duration.zero);
      return;
    }
    var prevIndex = _currentIndex - 1;
    if (prevIndex < 0) prevIndex = _queue.length - 1;
    if (_shuffle && _queue.length > 1) {
      // In shuffle mode "previous" walks back through the played history
      // instead of jumping to the neighbouring index in the queue.
      var picked = -1;
      while (_shuffleHistory.isNotEmpty) {
        final h = _shuffleHistory.removeLast();
        if (h >= 0 && h < _queue.length && h != _currentIndex) {
          picked = h;
          break;
        }
      }
      if (picked < 0) {
        var candidate = _currentIndex;
        var guard = 0;
        while (candidate == _currentIndex && guard < 12) {
          candidate = _randomIndex(_queue.length);
          guard++;
        }
        picked = candidate;
      }
      prevIndex = picked;
    }
    if (prevIndex == _currentIndex) {
      await seek(Duration.zero);
      return;
    }
    _currentIndex = prevIndex;
    _current = _queue[_currentIndex];
    _sourceLoaded = false;
    _restoredPosition = null;
    await _loadCurrent(autoPlay: true);
  }

  Future<void> seek(Duration position) async {
    if (!_sourceLoaded) return;
    final total = duration;
    var target = position;
    if (target < Duration.zero) target = Duration.zero;
    if (total > Duration.zero && target > total) target = total;
    _position = target;
    notifyListeners();
    try {
      await _player.seek(target);
    } catch (_) {}
    _emitPlaybackEvent();
    _schedulePersist();
  }

  Future<void> seekFraction(double fraction) async {
    final total = duration.inMilliseconds;
    if (total <= 0) return;
    await seek(Duration(milliseconds: (total * fraction.clamp(0.0, 1.0)).round()));
  }

  /// Jumps to [position] and makes sure playback is running, used when the
  /// listener taps a lyric line to start singing from that moment.
  Future<void> playFrom(Duration position) async {
    if (_current == null) return;
    if (!_sourceLoaded) {
      _restoredPosition = position;
      await _loadCurrent(autoPlay: true);
      return;
    }
    await seek(position);
    if (_isPlaying) return;
    if (_player.processingState == ProcessingState.completed) {
      await _safeSeek(position);
    }
    unawaited(_safePlay());
    _emitPlaybackEvent();
    _schedulePersist();
  }

  Future<void> toggleRepeat() async {
    switch (_repeat) {
      case RepeatMode.off:
        _repeat = RepeatMode.all;
        break;
      case RepeatMode.all:
        _repeat = RepeatMode.one;
        break;
      case RepeatMode.one:
        _repeat = RepeatMode.off;
        break;
    }
    notifyListeners();
    _emitPlaybackEvent();
    _schedulePersist();
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    notifyListeners();
    _emitPlaybackEvent();
    _schedulePersist();
  }

  /// Sets repeat/shuffle directly (used by the player's playback-mode menu).
  Future<void> setPlayMode({RepeatMode? repeat, bool? shuffle}) async {
    var changed = false;
    if (repeat != null && _repeat != repeat) {
      _repeat = repeat;
      changed = true;
    }
    if (shuffle != null && _shuffle != shuffle) {
      _shuffle = shuffle;
      changed = true;
    }
    if (!changed) return;
    _shuffleHistory.clear();
    notifyListeners();
    _emitPlaybackEvent();
    _schedulePersist();
  }

  Future<void> playQueue(List<Track> tracks, {int startIndex = 0, bool shuffled = false}) async {
    if (tracks.isEmpty) return;
    _shuffle = shuffled;
    _shuffleHistory.clear();
    final idx = startIndex.clamp(0, tracks.length - 1);
    await playTrack(tracks[idx], queue: tracks, index: idx);
  }

  QueueAddDecision _resolveDuplicate(Track track) => resolveQueueAdd(
        queue: _queue,
        incoming: track,
        checkEnabled: _settings?.queueDuplicateCheck ?? true,
        policy: _settings?.queueDuplicatePolicy ?? QueueDuplicatePolicy.keepNewest,
      );

  Future<QueueAddResult> _enqueue(Track track, {required bool next}) async {
    if (_isBlocked(track)) return QueueAddResult.blocked;
    final decision = _resolveDuplicate(track);
    switch (decision.action) {
      case QueueAddAction.keepExisting:
        return QueueAddResult.keptExisting;
      case QueueAddAction.ask:
        final confirmed = await confirmDuplicateQueueAdd?.call(track) ?? true;
        if (!confirmed) return QueueAddResult.cancelled;
        _insertQueueTrack(track, next: next);
        return QueueAddResult.added;
      case QueueAddAction.replace:
        _queue[decision.existingIndex] = track;
        notifyListeners();
        _emitPlaybackEvent();
        _schedulePersist();
        return QueueAddResult.replaced;
      case QueueAddAction.add:
        _insertQueueTrack(track, next: next);
        return QueueAddResult.added;
    }
  }

  void _insertQueueTrack(Track track, {required bool next}) {
    if (next && _queue.isNotEmpty) {
      _queue.insert((_currentIndex + 1).clamp(0, _queue.length), track);
    } else {
      _queue.add(track);
    }
    notifyListeners();
    _emitPlaybackEvent();
    _schedulePersist();
  }

  /// Detailed enqueue result so the UI can explain what happened when a
  /// same-title + same-artist entry was already present.
  Future<QueueAddResult> addToQueueDetailed(Track track) => _enqueue(track, next: false);

  Future<QueueAddResult> playNextInQueueDetailed(Track track) => _enqueue(track, next: true);

  /// Returns false when the track is blacklisted and was not queued.
  Future<bool> playNextInQueue(Track track) async =>
      await playNextInQueueDetailed(track) != QueueAddResult.blocked;

  /// Returns false when the track is blacklisted and was not queued.
  Future<bool> addToQueue(Track track) async =>
      await addToQueueDetailed(track) != QueueAddResult.blocked;

  /// Removes the queue entry at [index]. When the current track is removed the
  /// player moves on to the neighbour; removing the last remaining entry stops
  /// playback and clears the queue.
  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= _queue.length) return;
    final removedCurrent = index == _currentIndex;
    _queue.removeAt(index);
    if (_queue.isEmpty) {
      await clearQueue();
      return;
    }
    if (removedCurrent) {
      _currentIndex = index.clamp(0, _queue.length - 1);
      _current = _queue[_currentIndex];
      _sourceLoaded = false;
      _restoredPosition = null;
      notifyListeners();
      _emitPlaybackEvent();
      await _loadCurrent(autoPlay: true);
      return;
    }
    if (index < _currentIndex) _currentIndex--;
    notifyListeners();
    _emitPlaybackEvent();
    _schedulePersist();
  }

  /// Drops every queue entry with the given [trackId] (used when a track is
  /// blacklisted or removed completely). Keeps playback consistent when the
  /// current track was among them.
  Future<void> removeTrackIdFromQueue(String trackId) async {
    if (!_queue.any((t) => t.id == trackId)) return;
    final removedCurrent = _current?.id == trackId;
    final removedBefore = _queue.take(_currentIndex.clamp(0, _queue.length)).where((t) => t.id == trackId).length;
    _queue.removeWhere((t) => t.id == trackId);
    if (_queue.isEmpty) {
      await clearQueue();
      return;
    }
    if (removedCurrent) {
      _currentIndex = _currentIndex.clamp(0, _queue.length - 1);
      _current = _queue[_currentIndex];
      _sourceLoaded = false;
      _restoredPosition = null;
      notifyListeners();
      _emitPlaybackEvent();
      await _loadCurrent(autoPlay: true);
      return;
    }
    _currentIndex = (_currentIndex - removedBefore).clamp(0, _queue.length - 1);
    _current = _queue[_currentIndex];
    notifyListeners();
    _emitPlaybackEvent();
    _schedulePersist();
  }

  Future<void> clearQueue() async {
    _wantAutoPlay = false;
    _shuffleHistory.clear();
    _queue.clear();
    _currentIndex = -1;
    _current = null;
    _sourceLoaded = false;
    _resolved = null;
    _error = null;
    _isPlaying = false;
    _lyric = null;
    _persistTimer?.cancel();
    unawaited(_safeStop());
    notifyListeners();
    _emitPlaybackEvent();
    await _persist();
  }

  void dismissError() {
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _settings?.removeListener(_onSettingsChanged);
    _statsTimer?.cancel();
    _persistTimer?.cancel();
    _sleepTicker?.cancel();
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _interruptionSub?.cancel();
    _noisySub?.cancel();
    try {
      _player.dispose();
    } catch (_) {}
    super.dispose();
  }
}
