import 'dart:convert';

import 'package:crypto/crypto.dart';

String md5Hex(String input) => md5.convert(utf8.encode(input)).toString();

String formatDuration(Duration? d) {
  if (d == null || d.isNegative) return '--:--';
  final total = d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

String formatDurationLong(Duration? d) {
  if (d == null || d.isNegative) return '0 分钟';
  final total = d.inMinutes;
  if (total < 1) return '不到 1 分钟';
  final h = total ~/ 60;
  final m = total % 60;
  if (h > 0) return m == 0 ? '$h 小时' : '$h 小时 $m 分钟';
  return '$m 分钟';
}

/// Formats a listening-time total for the stats card ("2 小时 14 分").
String formatListeningTime(int seconds) {
  if (seconds <= 0) return '0 分钟';
  if (seconds < 60) return '不到 1 分钟';
  final totalMinutes = seconds ~/ 60;
  final h = totalMinutes ~/ 60;
  final m = totalMinutes % 60;
  if (h > 0) return m == 0 ? '$h 小时' : '$h 小时 $m 分';
  return '$totalMinutes 分钟';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
}

String formatDay(DateTime? date) {
  if (date == null) return '';
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '${date.year}.$m.$d';
}

String formatDate(DateTime? date) {
  if (date == null) return '';
  final now = DateTime.now();
  final diff = now.difference(date);
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
  if (diff.inDays < 1) return '${diff.inHours} 小时前';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  return '${date.year}.${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')}';
}

/// Relative label for a recent-play timestamp shown in the detail page:
/// 刚刚播放 / 3分钟前 / 1小时前 / 昨天 / 3月8日.
String formatRecentPlayedAt(int playedAtMs, {DateTime? now}) {
  if (playedAtMs <= 0) return '';
  final t = DateTime.fromMillisecondsSinceEpoch(playedAtMs);
  final ref = now ?? DateTime.now();
  final diff = ref.difference(t);
  if (diff.isNegative || diff.inMinutes < 1) return '刚刚播放';
  final today = DateTime(ref.year, ref.month, ref.day);
  final day = DateTime(t.year, t.month, t.day);
  final dayDiff = today.difference(day).inDays;
  if (dayDiff <= 0) {
    if (diff.inHours < 1) return '${diff.inMinutes}分钟前';
    return '${diff.inHours}小时前';
  }
  if (dayDiff == 1) return '昨天';
  if (t.year == ref.year) return '${t.month}月${t.day}日';
  return '${t.year}.${t.month.toString().padLeft(2, '0')}.${t.day.toString().padLeft(2, '0')}';
}

String greetingForNow() {
  final h = DateTime.now().hour;
  if (h < 5) return '夜深了';
  if (h < 11) return '早上好';
  if (h < 14) return '中午好';
  if (h < 18) return '下午好';
  return '晚上好';
}

String weekdayCn(DateTime date) {
  const names = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
  return names[date.weekday - 1];
}
