import '../models/app_settings.dart';
import '../models/track.dart';

/// Repeat mode of the playback queue.
enum RepeatMode { off, all, one }

/// Normalised "song title + artist" identity used for queue duplicate checks.
String queueDuplicateKey(Track track) =>
    '${track.title.trim().toLowerCase()}|${track.artist.trim().toLowerCase()}';

/// Decision produced when a track is about to be added to the playback queue.
enum QueueAddAction {
  /// No conflicting entry (or check disabled / user confirmed): append normally.
  add,
  /// Replace the conflicting queue entry at [index] with the incoming track.
  replace,
  /// An existing entry wins; do not modify the queue.
  keepExisting,
  /// Ask the user for confirmation before continuing.
  ask,
}

/// Outcome of an enqueue operation, surfaced to the UI for feedback.
enum QueueAddResult { added, replaced, keptExisting, blocked, cancelled }

class QueueAddDecision {
  final QueueAddAction action;
  final int existingIndex;
  const QueueAddDecision(this.action, {this.existingIndex = -1});

  bool get isDuplicate => action != QueueAddAction.add;
}

/// Decides what to do with [incoming] given the current [queue] and the user's
/// duplicate-detection settings.
QueueAddDecision resolveQueueAdd({
  required List<Track> queue,
  required Track incoming,
  required bool checkEnabled,
  required QueueDuplicatePolicy policy,
}) {
  final key = queueDuplicateKey(incoming);
  final index = queue.indexWhere((t) => queueDuplicateKey(t) == key);
  if (index < 0 || !checkEnabled) {
    return const QueueAddDecision(QueueAddAction.add);
  }
  switch (policy) {
    case QueueDuplicatePolicy.keepNewest:
      return QueueAddDecision(QueueAddAction.replace, existingIndex: index);
    case QueueDuplicatePolicy.keepOldest:
      return QueueAddDecision(QueueAddAction.keepExisting, existingIndex: index);
    case QueueDuplicatePolicy.preferLocal:
      final existing = queue[index];
      if (incoming.isLocal && !existing.isLocal) {
        return QueueAddDecision(QueueAddAction.replace, existingIndex: index);
      }
      if (!incoming.isLocal && existing.isLocal) {
        return QueueAddDecision(QueueAddAction.keepExisting, existingIndex: index);
      }
      // Same origin type: newest wins so re-queuing still updates metadata.
      return QueueAddDecision(QueueAddAction.replace, existingIndex: index);
    case QueueDuplicatePolicy.ask:
      return QueueAddDecision(QueueAddAction.ask, existingIndex: index);
  }
}

/// Replaces [index] in [queue] with [track] and returns the adjusted current
/// playback index so that the currently playing song stays selected.
(int, List<Track>) replaceQueueEntry(
  List<Track> queue,
  int currentIndex,
  int index,
  Track track,
) {
  if (index < 0 || index >= queue.length) return (currentIndex, queue);
  final updated = List<Track>.from(queue);
  updated[index] = track;
  return (currentIndex, updated);
}

/// Playback mode cycle used by the one-tap queue mode button:
/// 顺序播放 → 列表循环 → 单曲循环 → 顺序播放.
/// When shuffle was active, the first tap returns to 顺序播放.
(RepeatMode, bool) nextPlayMode(RepeatMode repeat, bool shuffle) {
  if (shuffle) return (RepeatMode.off, false);
  switch (repeat) {
    case RepeatMode.off:
      return (RepeatMode.all, false);
    case RepeatMode.all:
      return (RepeatMode.one, false);
    case RepeatMode.one:
      return (RepeatMode.off, false);
  }
}

String playModeLabel(RepeatMode repeat, bool shuffle) {
  if (shuffle) return '随机播放';
  switch (repeat) {
    case RepeatMode.off:
      return '顺序播放';
    case RepeatMode.all:
      return '列表循环';
    case RepeatMode.one:
      return '单曲循环';
  }
}
