import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Brand mark used across the app (settings, profile, sidebar and empty
/// states). Falls back to the accent-gradient crescent if the asset is absent.
class LuneLogo extends StatelessWidget {
  final double size;
  final double radius;
  final bool shadow;

  const LuneLogo({super.key, this.size = 44, this.radius = 12, this.shadow = false});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: AppColors.accent.withOpacity(0.32),
                  blurRadius: size * 0.34,
                  offset: Offset(0, size * 0.12),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: r,
        child: Image.asset(
          'assets/images/lune_logo.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => Container(
            width: size,
            height: size,
            decoration: BoxDecoration(gradient: AppColors.brandGradient),
            child: Icon(Icons.nightlight_round, color: Colors.white, size: size * 0.5),
          ),
        ),
      ),
    );
  }
}
