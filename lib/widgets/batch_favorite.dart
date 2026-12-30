import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/error_log_service.dart';
import '../services/library_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Toolbar shown while a list is in multi-select mode. Lets the user add all
/// selected tracks to "我喜欢的音乐" in one operation.
class BatchFavoriteBar extends StatelessWidget {
  final int selectedCount;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const BatchFavoriteBar({
    super.key,
    required this.selectedCount,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
        boxShadow: AppShadows.soft,
      ),
      child: Row(
        children: [
          Text('已选 $selectedCount 首', style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
          const Spacer(),
          SecondaryButton(label: '取消', height: 36, onTap: onCancel),
          const SizedBox(width: 8),
          PrimaryButton(
            label: '加入我喜欢',
            icon: Icons.favorite_border_rounded,
            height: 36,
            onTap: selectedCount == 0 ? null : onConfirm,
          ),
        ],
      ),
    );
  }
}

/// Adds the selected tracks to favorites with a single database write and
/// reports the result to the user.
Future<int> addSelectedToFavorites(BuildContext context, List<Track> tracks, Set<String> selectedIds) async {
  final library = context.read<LibraryController>();
  final chosen = tracks.where((t) => selectedIds.contains(t.id)).toList();
  if (chosen.isEmpty) return 0;
  final added = await library.addFavorites(chosen);
  ErrorLogService.record(
    ErrorLogCategory.multiSelect,
    '批量收藏：选中 ${chosen.length} 首，成功加入 $added 首',
    level: added > 0 ? 'info' : 'warn',
  );
  if (context.mounted) {
    final msg = added > 0
        ? '已将 $added 首歌曲加入「我喜欢的音乐」'
        : (chosen.length == added ? '所选歌曲已经在「我喜欢的音乐」里了' : '所选歌曲已在收藏或黑名单中');
    showLuneSnack(context, msg, success: added > 0);
  }
  return added;
}
