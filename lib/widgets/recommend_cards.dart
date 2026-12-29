import 'package:flutter/material.dart';

import '../models/recommend.dart';
import '../theme/app_theme.dart';
import 'cover_art.dart';
import 'common.dart';

/// Cover card used by home recommendations and the discover page.
class RecommendCard extends StatelessWidget {
  final RecommendPlaylist item;
  final double width;
  final VoidCallback onTap;
  final bool showSource;

  const RecommendCard({
    super.key,
    required this.item,
    required this.width,
    required this.onTap,
    this.showSource = false,
  });

  @override
  Widget build(BuildContext context) {
    final cover = width;
    return SizedBox(
      width: width,
      child: ScaleTap(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                CoverArt(
                  artworkUrl: item.artwork,
                  title: item.title,
                  seed: item.paletteKey,
                  size: cover,
                  radius: 20,
                  shadow: true,
                  showTitle: false,
                ),
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withOpacity(0.42), borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(item.isTop ? Icons.local_fire_department_rounded : Icons.auto_awesome_rounded, size: 11, color: const Color(0xFFFFC56B)),
                        const SizedBox(width: 3),
                        Text(
                          showSource ? item.platform : (item.isTop ? '热榜' : '推荐'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
                if (item.playCount != null && item.playCount! > 0)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                      decoration: BoxDecoration(color: Colors.black.withOpacity(0.42), borderRadius: BorderRadius.circular(8)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.headphones_rounded, size: 11, color: Colors.white),
                          const SizedBox(width: 3),
                          Text(formatPlayCount(item.playCount!), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 9),
            Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.3)),
            const SizedBox(height: 3),
            Text(item.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}

class RecommendCardSkeleton extends StatelessWidget {
  final double width;
  const RecommendCardSkeleton({super.key, required this.width});
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: width,
            height: width,
            decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(20)),
            child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.faint))),
          ),
          const SizedBox(height: 10),
          Container(width: width * 0.8, height: 11, decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(6))),
          const SizedBox(height: 6),
          Container(width: width * 0.5, height: 9, decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(6))),
        ],
      ),
    );
  }
}

/// Compact horizontal chip describing a source error inside recommendation UI.
class RecommendErrorBanner extends StatelessWidget {
  final List<RecommendError> errors;
  final VoidCallback? onRetry;
  const RecommendErrorBanner({super.key, required this.errors, this.onRetry});

  @override
  Widget build(BuildContext context) {
    if (errors.isEmpty) return const SizedBox.shrink();
    final first = errors.first;
    final text = errors.length > 1 ? '${first.scope}：${first.message}（另有 ${errors.length - 1} 个音源未返回）' : '${first.scope}：${first.message}';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
      decoration: BoxDecoration(color: AppColors.warningSoft, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFFFE2BC))),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: AppColors.amber),
          const SizedBox(width: 8),
          Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(color: const Color(0xFF8A5A0A), fontWeight: FontWeight.w600, height: 1.4))),
          if (onRetry != null) ...[
            const SizedBox(width: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(9)),
                child: Text('重试', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.inkSoft, fontSize: 11.5)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Small badge for showing which plugin a recommendation came from.
class RecommendSourceBadge extends StatelessWidget {
  final String name;
  const RecommendSourceBadge({super.key, required this.name});
  @override
  Widget build(BuildContext context) => TagBadge(label: name, color: AppColors.purple, icon: Icons.extension_rounded);
}
