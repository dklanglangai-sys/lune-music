import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'common.dart';

/// Compact sort entry that always displays the active sort criterion and opens
/// a bottom sheet with checkmarked options when tapped.
class SortMenuButton<T> extends StatelessWidget {
  final T selected;
  final List<(T value, String label)> options;
  final ValueChanged<T> onChanged;
  final String tooltip;

  /// Render with the fixed dark-glass palette (used on the immersive local
  /// music page which keeps a dark look in every app theme).
  final bool dark;

  const SortMenuButton({
    super.key,
    required this.selected,
    required this.options,
    required this.onChanged,
    this.tooltip = '选择排序方式',
    this.dark = false,
  });

  String get _currentLabel {
    for (final o in options) {
      if (o.$1 == selected) return o.$2;
    }
    return options.isNotEmpty ? options.first.$2 : '排序';
  }

  @override
  Widget build(BuildContext context) {
    final bg = dark ? const Color(0x14FFFFFF) : AppColors.surface;
    final border = dark ? const Color(0x26FFFFFF) : AppColors.line;
    final accent = dark ? const Color(0xFF00D5FF) : AppColors.accent;
    final textColor = dark ? const Color(0xFFEAF2FF) : AppColors.inkSoft;
    final arrowColor = dark ? const Color(0xFF9AA5C4) : AppColors.sub;
    return ScaleTap(
      onTap: () => _openSheet(context),
      pressedScale: 0.96,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border),
          boxShadow: dark ? const [BoxShadow(color: Color(0x22168BFF), blurRadius: 14, offset: Offset(0, 4))] : AppShadows.soft,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sort_rounded, size: 15, color: accent),
            const SizedBox(width: 5),
            Text(
              _currentLabel,
              style: AppText.caption.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700, color: textColor),
            ),
            const SizedBox(width: 3),
            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: arrowColor),
          ],
        ),
      ),
    );
  }

  Future<void> _openSheet(BuildContext context) async {
    final sheetBg = dark ? const Color(0xFF0E1220) : AppColors.surface;
    final accent = dark ? const Color(0xFF00D5FF) : AppColors.accent;
    final accentDeep = dark ? const Color(0xFF7FE7FF) : AppColors.accentDeep;
    final titleColor = dark ? const Color(0xFFF4F7FF) : AppColors.ink;
    final subColor = dark ? const Color(0xFF9AA5C4) : AppColors.sub;
    final divColor = dark ? const Color(0x1FFFFFFF) : AppColors.lineSoft;
    final picked = await showModalBottomSheet<T>(
      context: context,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 6),
                child: Container(width: 38, height: 4, decoration: BoxDecoration(color: dark ? const Color(0x33FFFFFF) : AppColors.fillStrong, borderRadius: BorderRadius.circular(2))),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
              child: Row(
                children: [
                  Icon(Icons.sort_rounded, size: 18, color: accent),
                  const SizedBox(width: 8),
                  Text('排序方式', style: AppText.h3.copyWith(fontSize: 17, color: titleColor)),
                  const Spacer(),
                  Text('当前：$_currentLabel', style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: accentDeep)),
                ],
              ),
            ),
            Divider(height: 1, color: divColor),
            for (final o in options)
              ListTile(
                dense: true,
                title: Text(
                  o.$2,
                  style: AppText.body.copyWith(
                    fontSize: 14.5,
                    fontWeight: o.$1 == selected ? FontWeight.w700 : FontWeight.w500,
                    color: o.$1 == selected ? accent : (dark ? const Color(0xFFD6DEF5) : AppColors.ink),
                  ),
                ),
                trailing: o.$1 == selected ? Icon(Icons.check_circle_rounded, size: 20, color: accent) : Icon(Icons.circle_outlined, size: 18, color: subColor.withOpacity(0.5)),
                onTap: () => Navigator.of(context).pop(o.$1),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null) onChanged(picked);
  }
}
