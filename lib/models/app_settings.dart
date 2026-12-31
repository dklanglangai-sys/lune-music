/// App-wide playback, lyric, download and failure-handling preferences.

enum LyricAnimationStyle { focus, rise, karaoke, pulse, typewriter, wave, neon, marker, bounce }

extension LyricAnimationStyleX on LyricAnimationStyle {
  String get label {
    switch (this) {
      case LyricAnimationStyle.focus:
        return '流光聚焦';
      case LyricAnimationStyle.rise:
        return '胶片上浮';
      case LyricAnimationStyle.karaoke:
        return '逐字唱针';
      case LyricAnimationStyle.pulse:
        return '呼吸律动';
      case LyricAnimationStyle.typewriter:
        return '打字机';
      case LyricAnimationStyle.wave:
        return '字符波浪';
      case LyricAnimationStyle.neon:
        return '霓虹闪烁';
      case LyricAnimationStyle.marker:
        return '荧光笔';
      case LyricAnimationStyle.bounce:
        return '字粒弹跳';
    }
  }

  String get description {
    switch (this) {
      case LyricAnimationStyle.focus:
        return '当前句放大聚焦，柔光随这句的演唱进度流动';
      case LyricAnimationStyle.rise:
        return '歌词像胶片一样上浮，旧句缓缓退场';
      case LyricAnimationStyle.karaoke:
        return '随旋律逐字点亮，像在 KTV 跟唱';
      case LyricAnimationStyle.pulse:
        return '跟随节拍轻轻呼吸，重点字词泛起涟漪';
      case LyricAnimationStyle.typewriter:
        return '像打字机一样逐字敲出，进度与演唱严格同步';
      case LyricAnimationStyle.wave:
        return '文字如音符般上下起伏，每个字错落跳动';
      case LyricAnimationStyle.neon:
        return '霓虹灯管逐字闪烁，高亮边缘泛着彩色光晕';
      case LyricAnimationStyle.marker:
        return '荧光笔沿句尾缓缓划过，标记正在唱的每一个字';
      case LyricAnimationStyle.bounce:
        return '按演唱进度逐个弹起字粒，轻快有节奏';
    }
  }

  /// Whether tapping a lyric line should seek playback to that line.
  /// Progress-locked / reading-oriented styles support direct jumping; ambient
  /// decorative styles (wave, neon) keep their uninterrupted rhythm and do not
  /// hijack taps.
  bool get supportsTapSeek {
    switch (this) {
      case LyricAnimationStyle.wave:
      case LyricAnimationStyle.neon:
        return false;
      case LyricAnimationStyle.focus:
      case LyricAnimationStyle.rise:
      case LyricAnimationStyle.karaoke:
      case LyricAnimationStyle.pulse:
      case LyricAnimationStyle.typewriter:
      case LyricAnimationStyle.marker:
      case LyricAnimationStyle.bounce:
        return true;
    }
  }
}

/// How the playback queue handles a newly added song whose "title + artist"
/// already exists in the queue.
enum QueueDuplicatePolicy { keepNewest, keepOldest, preferLocal, ask }

extension QueueDuplicatePolicyX on QueueDuplicatePolicy {
  String get label {
    switch (this) {
      case QueueDuplicatePolicy.keepNewest:
        return '保留最新';
      case QueueDuplicatePolicy.keepOldest:
        return '保留最先入队';
      case QueueDuplicatePolicy.preferLocal:
        return '优先本地歌曲';
      case QueueDuplicatePolicy.ask:
        return '加入前提示';
    }
  }

  String get description {
    switch (this) {
      case QueueDuplicatePolicy.keepNewest:
        return '用新加入的歌曲替换队列中的同名同歌手条目（默认）';
      case QueueDuplicatePolicy.keepOldest:
        return '保留最先加入队列的条目，忽略后续重复歌曲';
      case QueueDuplicatePolicy.preferLocal:
        return '本地歌曲优先；在线与本地重复时保留本地版本';
      case QueueDuplicatePolicy.ask:
        return '每次检测到同名同歌手时弹窗询问是否继续加入';
    }
  }
}

/// Bottom mini-player visual style. Every style exposes the same controls
/// (queue, previous, play/pause, next) and progress; only the presentation
/// differs so the user can pick what fits their taste.
enum MiniPlayerStyle { classic, glass, neon, minimal }

extension MiniPlayerStyleX on MiniPlayerStyle {
  String get label {
    switch (this) {
      case MiniPlayerStyle.classic:
        return '经典底栏';
      case MiniPlayerStyle.glass:
        return '玻璃悬浮';
      case MiniPlayerStyle.neon:
        return '霓虹沉浸';
      case MiniPlayerStyle.minimal:
        return '极简胶囊';
    }
  }

  String get description {
    switch (this) {
      case MiniPlayerStyle.classic:
        return '贴底通栏播放条，顶部细进度线，信息最完整';
      case MiniPlayerStyle.glass:
        return '悬浮圆角玻璃卡片，蓝紫柔光，底部内嵌进度条';
      case MiniPlayerStyle.neon:
        return '深色霓虹渐变卡片，青蓝高亮，沉浸感最强';
      case MiniPlayerStyle.minimal:
        return '小尺寸胶囊，仅保留核心信息与操作，最省空间';
    }
  }
}

/// Home-screen widget layout style.
enum WidgetStyle { classic, cover, minimal }

extension WidgetStyleX on WidgetStyle {
  String get label {
    switch (this) {
      case WidgetStyle.classic:
        return '经典信息';
      case WidgetStyle.cover:
        return '大封面';
      case WidgetStyle.minimal:
        return '极简控制';
    }
  }

  String get description {
    switch (this) {
      case WidgetStyle.classic:
        return '封面 + 歌名歌手 + 播放控制，信息最完整';
      case WidgetStyle.cover:
        return '大幅封面铺底，底部叠放歌名与控制';
      case WidgetStyle.minimal:
        return '只保留歌名与三枚控制键，干净省空间';
    }
  }

  String get providerName {
    switch (this) {
      case WidgetStyle.classic:
        return 'LuneWidgetProvider';
      case WidgetStyle.cover:
        return 'LuneWidgetCoverProvider';
      case WidgetStyle.minimal:
        return 'LuneWidgetMinimalProvider';
    }
  }
}

/// Home-screen widget size preset measured in launcher cells.
enum WidgetSizePreset { small, medium, large, wide, custom }

extension WidgetSizePresetX on WidgetSizePreset {
  String get label {
    switch (this) {
      case WidgetSizePreset.small:
        return '小 · 2×2';
      case WidgetSizePreset.medium:
        return '中 · 4×2';
      case WidgetSizePreset.large:
        return '大 · 4×3';
      case WidgetSizePreset.wide:
        return '宽 · 5×3';
      case WidgetSizePreset.custom:
        return '自定义';
    }
  }

  (int, int)? get cells {
    switch (this) {
      case WidgetSizePreset.small:
        return (2, 2);
      case WidgetSizePreset.medium:
        return (4, 2);
      case WidgetSizePreset.large:
        return (4, 3);
      case WidgetSizePreset.wide:
        return (5, 3);
      case WidgetSizePreset.custom:
        return null;
    }
  }
}

/// App appearance preference. "system" follows the device appearance.
enum AppThemeMode { system, light, dark }

extension AppThemeModeX on AppThemeMode {
  String get label {
    switch (this) {
      case AppThemeMode.system:
        return '跟随系统';
      case AppThemeMode.light:
        return '浅色';
      case AppThemeMode.dark:
        return '深色';
    }
  }
}

/// What the player should do when another app starts playing audio (a phone
/// call, a video, a voice message, a navigation prompt...).
enum InterruptionPolicy { pauseAndResume, pauseOnly, duck }

extension InterruptionPolicyX on InterruptionPolicy {
  String get label {
    switch (this) {
      case InterruptionPolicy.pauseAndResume:
        return '暂停，结束后继续';
      case InterruptionPolicy.pauseOnly:
        return '仅暂停，不自动继续';
      case InterruptionPolicy.duck:
        return '降低音量继续播放';
    }
  }

  String get description {
    switch (this) {
      case InterruptionPolicy.pauseAndResume:
        return '其他应用开始发声时自动暂停，对方结束后从原位置继续播放';
      case InterruptionPolicy.pauseOnly:
        return '被打断时暂停，即使对方结束也保持暂停，等你手动继续';
      case InterruptionPolicy.duck:
        return '被打断时把音量压低继续播放，对方结束后恢复原音量';
    }
  }
}

/// Resolved action for an audio interruption event.
enum InterruptionAction { none, pause, duck, resume }

/// Pure decision table so the interruption behaviour is unit-testable without
/// touching platform audio channels.
InterruptionAction interruptionActionFor({
  required InterruptionPolicy policy,
  required bool begin,
  required bool wasPlaying,
  required bool pausedBySystem,
  bool allowOtherMusic = false,
}) {
  // 「允许与其他音乐同时播放」开启时完全不响应外部打断：自己的音乐继续播放，
  // 不暂停也不压低音量（其它应用是否发声由系统混音决定）。
  if (allowOtherMusic) return InterruptionAction.none;
  if (!wasPlaying && !pausedBySystem) return InterruptionAction.none;
  if (begin) {
    switch (policy) {
      case InterruptionPolicy.pauseAndResume:
      case InterruptionPolicy.pauseOnly:
        return InterruptionAction.pause;
      case InterruptionPolicy.duck:
        return InterruptionAction.duck;
    }
  }
  // Interruption ended.
  if (pausedBySystem && policy == InterruptionPolicy.pauseAndResume) {
    return InterruptionAction.resume;
  }
  return InterruptionAction.none;
}

/// What the player should do after a load / playback failure. None of these
/// policies retry the same source indefinitely.
enum FailurePolicy { autoSkip, pauseAndPrompt, stopPlayback }

extension FailurePolicyX on FailurePolicy {
  String get label {
    switch (this) {
      case FailurePolicy.autoSkip:
        return '自动跳过';
      case FailurePolicy.pauseAndPrompt:
        return '暂停并提示';
      case FailurePolicy.stopPlayback:
        return '停止播放';
    }
  }

  String get description {
    switch (this) {
      case FailurePolicy.autoSkip:
        return '连续失败最多自动跳过 3 首，之后停下等待手动处理';
      case FailurePolicy.pauseAndPrompt:
        return '保留当前歌曲并显示失败原因，由你决定重试或切歌';
      case FailurePolicy.stopPlayback:
        return '立即停止播放并保留播放队列，不自动切换';
    }
  }
}

class EqualizerPreset {
  final String id;
  final String name;
  final List<double> gains;
  const EqualizerPreset(this.id, this.name, this.gains);
}

/// Canonical 10-band center frequencies used for presets and fallback sliders.
const List<double> kEqBandFrequencies = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];

const List<EqualizerPreset> kEqualizerPresets = [
  EqualizerPreset('flat', '平坦', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  EqualizerPreset('pop', '流行', [-1, 0, 2, 4, 4, 2, 0, 1, 2, 2]),
  EqualizerPreset('rock', '摇滚', [4, 3, 2, 0, -1, 0, 2, 3, 4, 4]),
  EqualizerPreset('jazz', '爵士', [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]),
  EqualizerPreset('classical', '古典', [2, 2, 1, 0, -1, -1, 0, 1, 2, 3]),
  EqualizerPreset('bass', '低音增强', [7, 6, 5, 3, 1, 0, 0, 0, 0, 0]),
  EqualizerPreset('vocal', '人声', [-2, -1, 0, 2, 4, 5, 4, 2, 1, 0]),
  EqualizerPreset('electronic', '电子', [4, 3, 1, 0, -2, 1, 2, 3, 4, 5]),
  EqualizerPreset('acoustic', '原声', [3, 3, 2, 1, 0, 0, 1, 2, 3, 3]),
  EqualizerPreset('dance', '舞曲', [6, 5, 3, 1, 0, -1, 0, 2, 4, 5]),
  EqualizerPreset('hiphop', '嘻哈', [6, 5, 3, 2, -1, -1, 1, 2, 3, 3]),
  EqualizerPreset('metal', '金属', [5, 4, 2, -1, -2, 0, 2, 4, 5, 5]),
  EqualizerPreset('rnb', 'R&B', [4, 4, 2, 1, -1, 0, 1, 2, 3, 3]),
  EqualizerPreset('blues', '蓝调', [4, 3, 2, 0, -2, -1, 0, 1, 2, 3]),
  EqualizerPreset('country', '乡村', [2, 2, 1, 0, -1, 0, 1, 2, 3, 3]),
  EqualizerPreset('folk', '民谣', [3, 2, 1, 1, 2, 3, 2, 1, 1, 0]),
  EqualizerPreset('live', '现场', [3, 2, 1, 0, 1, 1, 2, 3, 3, 2]),
  EqualizerPreset('treble', '高音增强', [-3, -2, -1, 0, 1, 2, 4, 5, 6, 6]),
  EqualizerPreset('loudness', '响度', [8, 6, 3, 0, -1, -1, 1, 3, 5, 6]),
  EqualizerPreset('night', '夜间', [-3, -2, 0, 1, 2, 2, 1, 0, -1, -2]),
];

List<double> eqCurveForPreset(String id, List<double> customGains) {
  if (id == 'custom') {
    if (customGains.length == kEqBandFrequencies.length) return List<double>.from(customGains);
    return List<double>.filled(kEqBandFrequencies.length, 0);
  }
  for (final p in kEqualizerPresets) {
    if (p.id == id) return List<double>.from(p.gains);
  }
  return List<double>.filled(kEqBandFrequencies.length, 0);
}

String eqPresetName(String id) {
  if (id == 'custom') return '自定义';
  for (final p in kEqualizerPresets) {
    if (p.id == id) return p.name;
  }
  return '平坦';
}

/// Interpolates a canonical 10-band curve at any hardware band frequency.
double eqGainAtFrequency(List<double> curve, double frequency) {
  if (curve.isEmpty) return 0;
  if (frequency <= kEqBandFrequencies.first) return curve.first;
  if (frequency >= kEqBandFrequencies.last) return curve.last;
  for (var i = 0; i < kEqBandFrequencies.length - 1; i++) {
    final f0 = kEqBandFrequencies[i];
    final f1 = kEqBandFrequencies[i + 1];
    if (frequency >= f0 && frequency <= f1) {
      final t = (frequency - f0) / (f1 - f0);
      return curve[i] + (curve[i + 1] - curve[i]) * t;
    }
  }
  return 0;
}

/// Minimum / maximum lyric font size (sp) for the desktop lyric overlay.
const double kMinDesktopLyricFontSize = 14;
const double kMaxDesktopLyricFontSize = 44;
const int kMinDesktopLyricMaxLines = 1;
const int kMaxDesktopLyricMaxLines = 5;

/// Horizontal alignment of the desktop lyric overlay text.
/// Transition / motion style of the immersive playback page.
/// Defaults to [off] so the page stays completely calm and flicker-free.
enum ImmersiveAnimationStyle { off, fade, slide, zoom }

extension ImmersiveAnimationStyleX on ImmersiveAnimationStyle {
  String get label {
    switch (this) {
      case ImmersiveAnimationStyle.off:
        return '关闭（默认）';
      case ImmersiveAnimationStyle.fade:
        return '淡入淡出';
      case ImmersiveAnimationStyle.slide:
        return '滑动';
      case ImmersiveAnimationStyle.zoom:
        return '缩放';
    }
  }

  String get description {
    switch (this) {
      case ImmersiveAnimationStyle.off:
        return '不播放过渡动画，界面保持静止，最省电也最流畅';
      case ImmersiveAnimationStyle.fade:
        return '切换歌词与信息时柔和淡入淡出';
      case ImmersiveAnimationStyle.slide:
        return '切换时从侧面轻滑进入';
      case ImmersiveAnimationStyle.zoom:
        return '切换时轻微缩放进入';
    }
  }
}

/// Whether the audio-focus request should allow other apps to duck us.
/// Needed by the "降低音量" interruption policy and by simultaneous playback;
/// otherwise Android only grants exclusive focus and never delivers a
/// can-duck focus loss.
bool allowsAudioDuckFocus({required bool allowOtherMusic, required InterruptionPolicy policy}) {
  return allowOtherMusic || policy == InterruptionPolicy.duck;
}

enum LyricAlignH { left, center, right }

extension LyricAlignHX on LyricAlignH {
  String get label {
    switch (this) {
      case LyricAlignH.left:
        return '左对齐';
      case LyricAlignH.center:
        return '居中';
      case LyricAlignH.right:
        return '右对齐';
    }
  }

  String get wireName => name;
}

/// Vertical position of the desktop lyric overlay on screen.
enum LyricAlignV { top, center, bottom }

extension LyricAlignVX on LyricAlignV {
  String get label {
    switch (this) {
      case LyricAlignV.top:
        return '顶部';
      case LyricAlignV.center:
        return '居中';
      case LyricAlignV.bottom:
        return '底部';
    }
  }

  String get wireName => name;
}
