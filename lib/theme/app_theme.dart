import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A selectable accent colour. Each accent ships a light and a dark "soft"
/// tint so chips and selected states stay legible in both appearances.
class AppAccent {
  final String id;
  final String label;
  final Color base;
  final Color deep;
  final Color warm;
  const AppAccent(this.id, this.label, this.base, this.deep, this.warm);
}

const List<AppAccent> kAppAccents = [
  AppAccent('coral', '珊瑚', Color(0xFFE86560), Color(0xFFC9504E), Color(0xFFF0A080)),
  AppAccent('blue', '银蓝', Color(0xFF91B4E9), Color(0xFF6F93CC), Color(0xFFC2D8FA)),
  AppAccent('purple', '月光紫', Color(0xFF9278E8), Color(0xFF7A5DD6), Color(0xFFC4B4FF)),
  AppAccent('green', '森林', Color(0xFF25B864), Color(0xFF17914B), Color(0xFF6EDB9A)),
  AppAccent('orange', '暮橙', Color(0xFFFF9500), Color(0xFFE07B00), Color(0xFFFFBE55)),
  AppAccent('pink', '莓粉', Color(0xFFFF375F), Color(0xFFE02550), Color(0xFFFF7A9C)),
];

AppAccent accentById(String? id) {
  for (final a in kAppAccents) {
    if (a.id == id) return a;
  }
  return kAppAccents.first;
}

/// User-defined colour theme edited in the "自定义主题" studio.
/// Colours are stored as ARGB ints so the model can be serialized to JSON for
/// export / backup and restored later.
class CustomTheme {
  final String id;
  String name;
  bool dark;
  int bg;
  int surface;
  int ink;
  int accent;
  int accentWarm;

  CustomTheme({
    required this.id,
    required this.name,
    required this.dark,
    required this.bg,
    required this.surface,
    required this.ink,
    required this.accent,
    required this.accentWarm,
  });

  Color get bgColor => Color(bg);
  Color get surfaceColor => Color(surface);
  Color get inkColor => Color(ink);
  Color get accentColor => Color(accent);
  Color get accentWarmColor => Color(accentWarm);

  CustomTheme copyWith({
    String? name,
    bool? dark,
    int? bg,
    int? surface,
    int? ink,
    int? accent,
    int? accentWarm,
  }) =>
      CustomTheme(
        id: id,
        name: name ?? this.name,
        dark: dark ?? this.dark,
        bg: bg ?? this.bg,
        surface: surface ?? this.surface,
        ink: ink ?? this.ink,
        accent: accent ?? this.accent,
        accentWarm: accentWarm ?? this.accentWarm,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'dark': dark,
        'bg': bg,
        'surface': surface,
        'ink': ink,
        'accent': accent,
        'accentWarm': accentWarm,
      };

  static CustomTheme? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final bg = (json['bg'] as num?)?.toInt();
    final ink = (json['ink'] as num?)?.toInt();
    final accent = (json['accent'] as num?)?.toInt();
    if (bg == null || ink == null || accent == null) return null;
    return CustomTheme(
      id: id,
      name: (json['name']?.toString() ?? '').trim().isEmpty ? '自定义主题' : json['name'].toString().trim(),
      dark: json['dark'] == true,
      bg: bg,
      surface: (json['surface'] as num?)?.toInt() ?? (json['dark'] == true ? 0xFF11131C : 0xFFFFFFFF),
      ink: ink,
      accent: accent,
      accentWarm: (json['accentWarm'] as num?)?.toInt() ?? accent,
    );
  }

  /// A ready-to-edit starter theme matching the given [dark] appearance.
  factory CustomTheme.starter({required bool dark, String name = '我的主题'}) => CustomTheme(
        id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        dark: dark,
        bg: dark ? 0xFF0B0C14 : 0xFFF6F6FA,
        surface: dark ? 0xFF161824 : 0xFFFFFFFF,
        ink: dark ? 0xFFF5F4FA : 0xFF171923,
        accent: dark ? 0xFFA992FF : 0xFF9278E8,
        accentWarm: dark ? 0xFFC9BBFF : 0xFFB9A6F5,
      );
}

_AppPalette _buildCustomPalette(CustomTheme t) {
  final dark = t.dark;
  final bg = Color(t.bg);
  final surface = Color(t.surface);
  final ink = Color(t.ink);
  final accent = Color(t.accent);
  final warm = Color(t.accentWarm);
  final deep = Color.lerp(accent, Colors.black, 0.16)!;
  Color mix(Color a, Color b, double amount) => Color.lerp(a, b, amount)!;
  return _AppPalette(
    dark: dark,
    bg: bg,
    bgDeep: dark ? mix(bg, Colors.black, 0.35) : mix(bg, Colors.black, 0.03),
    surface: surface,
    surfaceAlt: dark ? mix(surface, Colors.white, 0.05) : mix(surface, bg, 0.5),
    ink: ink,
    inkSoft: mix(ink, bg, 0.22),
    sub: mix(ink, bg, 0.44),
    faint: mix(ink, bg, 0.62),
    line: dark ? mix(surface, Colors.white, 0.14) : mix(surface, ink, 0.09),
    lineSoft: dark ? mix(surface, Colors.white, 0.07) : mix(surface, ink, 0.04),
    fill: dark ? mix(surface, Colors.white, 0.08) : mix(surface, bg, 0.7),
    fillStrong: dark ? mix(surface, Colors.white, 0.16) : mix(surface, ink, 0.10),
    navBar: surface.withOpacity(0.96),
    successSoft: dark ? const Color(0xFF14291D) : const Color(0xFFEAF7EE),
    warningSoft: dark ? const Color(0xFF322612) : const Color(0xFFFFF4E3),
    dangerSoft: dark ? const Color(0xFF341A1C) : const Color(0xFFFDEEEC),
    purpleSoft: mix(accent, surface, dark ? 0.78 : 0.86),
    blueSoft: dark ? const Color(0xFF16202F) : const Color(0xFFEAF2FD),
    greenSoft: dark ? const Color(0xFF14291D) : const Color(0xFFEAF6EE),
    accent: accent,
    accentDeep: dark ? mix(deep, Colors.white, 0.14) : deep,
    accentWarm: warm,
    accentSoft: mix(accent, surface, dark ? 0.78 : 0.86),
    green: dark ? const Color(0xFF35C27A) : const Color(0xFF2FA968),
    blue: dark ? const Color(0xFFA9C9F5) : const Color(0xFF91B4E9),
    purple: accent,
    amber: dark ? const Color(0xFFE8B45C) : const Color(0xFFDFA23D),
    navy: dark ? mix(bg, Colors.black, 0.35) : ink,
  );
}

class _AppPalette {
  final bool dark;
  final Color bg;
  final Color bgDeep;
  final Color surface;
  final Color surfaceAlt;
  final Color ink;
  final Color inkSoft;
  final Color sub;
  final Color faint;
  final Color line;
  final Color lineSoft;
  final Color fill;
  final Color fillStrong;
  final Color navBar;
  final Color successSoft;
  final Color warningSoft;
  final Color dangerSoft;
  final Color purpleSoft;
  final Color blueSoft;
  final Color greenSoft;
  final Color accent;
  final Color accentDeep;
  final Color accentWarm;
  final Color accentSoft;
  final Color green;
  final Color blue;
  final Color purple;
  final Color amber;
  final Color navy;

  const _AppPalette({
    required this.dark,
    required this.bg,
    required this.bgDeep,
    required this.surface,
    required this.surfaceAlt,
    required this.ink,
    required this.inkSoft,
    required this.sub,
    required this.faint,
    required this.line,
    required this.lineSoft,
    required this.fill,
    required this.fillStrong,
    required this.navBar,
    required this.successSoft,
    required this.warningSoft,
    required this.dangerSoft,
    required this.purpleSoft,
    required this.blueSoft,
    required this.greenSoft,
    required this.accent,
    required this.accentDeep,
    required this.accentWarm,
    required this.accentSoft,
    required this.green,
    required this.blue,
    required this.purple,
    required this.amber,
    required this.navy,
  });
}

_AppPalette _buildPalette({required bool dark, required AppAccent accent}) {
  if (!dark) {
    return _AppPalette(
      dark: false,
      bg: const Color(0xFFF6F6FA),
      bgDeep: const Color(0xFFEFEFF6),
      surface: const Color(0xFFFFFFFF),
      surfaceAlt: const Color(0xFFF8F8FD),
      ink: const Color(0xFF171923),
      inkSoft: const Color(0xFF3C3E4D),
      sub: const Color(0xFF777A89),
      faint: const Color(0xFFA2A4B1),
      line: const Color(0xFFECECF2),
      lineSoft: const Color(0xFFF2F2F7),
      fill: const Color(0xFFF0F0F6),
      fillStrong: const Color(0xFFE6E6EE),
      navBar: const Color(0xFAFFFFFF),
      successSoft: const Color(0xFFEAF7EE),
      warningSoft: const Color(0xFFFFF4E3),
      dangerSoft: const Color(0xFFFDEEEC),
      purpleSoft: const Color(0xFFEEE9FF),
      blueSoft: const Color(0xFFEAF2FD),
      greenSoft: const Color(0xFFEAF6EE),
      accent: accent.base,
      accentDeep: accent.deep,
      accentWarm: accent.warm,
      accentSoft: Color.lerp(accent.base, Colors.white, 0.88)!,
      green: const Color(0xFF2FA968),
      blue: const Color(0xFF91B4E9),
      purple: const Color(0xFF9278E8),
      amber: const Color(0xFFDFA23D),
      navy: const Color(0xFF171923),
    );
  }
  return _AppPalette(
    dark: true,
    bg: const Color(0xFF090A10),
    bgDeep: const Color(0xFF06070B),
    surface: const Color(0xFF11131C),
    surfaceAlt: const Color(0xFF191B27),
    ink: const Color(0xFFF5F4FA),
    inkSoft: const Color(0xFFD9D8E4),
    sub: const Color(0xFFA0A1B0),
    faint: const Color(0xFF686B7B),
    line: const Color(0xFF272937),
    lineSoft: const Color(0xFF1B1D28),
    fill: const Color(0xFF1A1D2A),
    fillStrong: const Color(0xFF262A3A),
    navBar: const Color(0xF20D0F16),
    successSoft: const Color(0xFF14291D),
    warningSoft: const Color(0xFF322612),
    dangerSoft: const Color(0xFF341A1C),
    purpleSoft: const Color(0xFF221D38),
    blueSoft: const Color(0xFF16202F),
    greenSoft: const Color(0xFF14291D),
    accent: Color.lerp(accent.base, Colors.white, 0.08)!,
    accentDeep: Color.lerp(accent.deep, Colors.white, 0.18)!,
    accentWarm: Color.lerp(accent.warm, Colors.white, 0.05)!,
    accentSoft: Color.lerp(accent.base, const Color(0xFF1B1B21), 0.80)!,
    green: const Color(0xFF35C27A),
    blue: const Color(0xFFA9C9F5),
    purple: const Color(0xFF9B83F5),
    amber: const Color(0xFFE8B45C),
    navy: const Color(0xFF06070B),
  );
}

/// Lune's design tokens. Colours are resolved from the active palette so the
/// whole app can switch between light, dark and custom accent themes live.
/// Always consume these tokens instead of hard-coding neutral colours.
class AppColors {
  static _AppPalette _p = _buildPalette(dark: false, accent: accentById('purple'));

  static bool get isDark => _p.dark;

  /// Applies a palette. Called whenever the theme preference or the platform
  /// brightness changes.
  static void apply({required bool dark, String accentId = 'purple'}) {
    _p = _buildPalette(dark: dark, accent: accentById(accentId));
  }

  /// Applies a user-defined custom theme (overrides mode + accent).
  static void applyCustom(CustomTheme theme) {
    _p = _buildCustomPalette(theme);
  }

  static Color get bg => _p.bg;
  static Color get bgDeep => _p.bgDeep;
  static Color get surface => _p.surface;
  static Color get surfaceAlt => _p.surfaceAlt;
  static Color get ink => _p.ink;
  static Color get inkSoft => _p.inkSoft;
  static Color get sub => _p.sub;
  static Color get faint => _p.faint;
  static Color get line => _p.line;
  static Color get lineSoft => _p.lineSoft;
  static Color get fill => _p.fill;
  static Color get fillStrong => _p.fillStrong;
  static Color get navBar => _p.navBar;
  static Color get successSoft => _p.successSoft;
  static Color get warningSoft => _p.warningSoft;
  static Color get dangerSoft => _p.dangerSoft;
  static Color get purpleSoft => _p.purpleSoft;
  static Color get blueSoft => _p.blueSoft;
  static Color get greenSoft => _p.greenSoft;

  static Color get accent => _p.accent;
  static Color get accentDeep => _p.accentDeep;
  static Color get accentWarm => _p.accentWarm;
  static Color get accentSoft => _p.accentSoft;
  static Color get green => _p.green;
  static Color get blue => _p.blue;
  static Color get purple => _p.purple;
  static Color get amber => _p.amber;
  static Color get navy => _p.navy;

  static const Color danger = Color(0xFFE5484D);
  static const Color dangerDeep = Color(0xFFD93A3F);
  static const Color success = Color(0xFF30C759);

  static LinearGradient get brandGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accent, accentWarm],
      );

  static const LinearGradient nightGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1A1C28), Color(0xFF0D0E15)],
  );

  /// Frosted-glass panel fill over colourful backdrops (now playing page).
  static Color glass(double lightOpacity) => _p.dark
      ? Color.lerp(surface, Colors.white, 0.06)!.withOpacity(0.72)
      : Colors.white.withOpacity(lightOpacity);

  static Color get glassBorder => _p.dark ? Colors.white.withOpacity(0.10) : Colors.white.withOpacity(0.78);
}

const List<String> kFontFallback = [
  'PingFang SC',
  'HarmonyOS Sans SC',
  'Noto Sans CJK SC',
  'Source Han Sans SC',
  'Microsoft YaHei',
];

class AppShadows {
  static List<BoxShadow> get card => AppColors.isDark
      ? const [
          BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6)),
        ]
      : const [
          BoxShadow(
            color: Color(0x0D1D1D1F),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ];
  static List<BoxShadow> get soft => AppColors.isDark
      ? const [
          BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3)),
        ]
      : const [
          BoxShadow(
            color: Color(0x0A1D1D1F),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ];
  static List<BoxShadow> get floating => AppColors.isDark
      ? const [
          BoxShadow(color: Color(0x8C000000), blurRadius: 28, offset: Offset(0, 10)),
        ]
      : const [
          BoxShadow(
            color: Color(0x261D1D1F),
            blurRadius: 28,
            offset: Offset(0, 10),
          ),
        ];
  static List<BoxShadow> get accent => [
        BoxShadow(
          color: AppColors.accent.withOpacity(0.26),
          blurRadius: 14,
          offset: const Offset(0, 6),
        ),
      ];
}

ThemeData buildAppTheme() {
  final dark = AppColors.isDark;
  final baseText = Typography.material2021(platform: TargetPlatform.android)
      .white
      .apply(
        bodyColor: AppColors.ink,
        displayColor: AppColors.ink,
        fontFamilyFallback: kFontFallback,
      );
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.accent,
    brightness: dark ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: AppColors.accent,
    onPrimary: Colors.white,
    secondary: AppColors.accentWarm,
    surface: AppColors.surface,
    onSurface: AppColors.ink,
    error: AppColors.danger,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    canvasColor: AppColors.bg,
    textTheme: baseText,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: dark ? const Color(0x10FFFFFF) : const Color(0x08000000),
    dividerColor: AppColors.line,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: AppColors.ink,
      systemOverlayStyle: systemOverlayFor(dark),
      centerTitle: false,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
      },
    ),
    cupertinoOverrideTheme: CupertinoThemeData(
      primaryColor: AppColors.accent,
      barBackgroundColor: AppColors.bg,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        return Colors.white;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        return states.contains(WidgetState.selected) ? AppColors.accent : (dark ? const Color(0xFF3A3A44) : const Color(0xFFD9D9DE));
      }),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(dark ? const Color(0x40FFFFFF) : const Color(0x33000000)),
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(8),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.ink.withOpacity(0.92),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: TextStyle(color: dark ? const Color(0xFF111114) : Colors.white, fontSize: 12),
      waitDuration: const Duration(milliseconds: 500),
    ),
  );
}

SystemUiOverlayStyle systemOverlayFor(bool dark) {
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: dark ? const Color(0xFF090A10) : Colors.white,
    systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  );
}

/// Text styles used across the app. Keeps hierarchy tight and predictable.
class AppText {
  static TextStyle get hero => TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
        height: 1.12,
        color: AppColors.ink,
      );
  static TextStyle get h1 => TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        height: 1.18,
        color: AppColors.ink,
      );
  static TextStyle get h2 => TextStyle(
        fontSize: 21,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.25,
        color: AppColors.ink,
      );
  static TextStyle get h3 => TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        height: 1.3,
        color: AppColors.ink,
      );
  static TextStyle get body => TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        height: 1.4,
        color: AppColors.ink,
      );
  static TextStyle get bodyMuted => TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 1.45,
        color: AppColors.sub,
      );
  static TextStyle get caption => TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: AppColors.sub,
      );
  static TextStyle get label => TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: AppColors.sub,
      );
  static TextStyle get button => const TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
      );
  static TextStyle get mono => TextStyle(
        fontSize: 12,
        height: 1.55,
        fontFamily: 'monospace',
        fontFamilyFallback: const ['Menlo', 'Consolas', 'Courier New'],
        color: AppColors.inkSoft,
      );
}

/// Convenience helpers for page padding and breakpoints.
class Breakpoints {
  static const compact = 640.0;
  static const medium = 900.0;
  static const wide = 1180.0;
}

EdgeInsets pagePadding(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  if (w >= Breakpoints.wide) {
    return const EdgeInsets.fromLTRB(40, 28, 40, 32);
  }
  if (w >= Breakpoints.medium) {
    return const EdgeInsets.fromLTRB(28, 24, 28, 28);
  }
  if (w >= Breakpoints.compact) {
    return const EdgeInsets.fromLTRB(24, 20, 24, 24);
  }
  return const EdgeInsets.fromLTRB(18, 14, 18, 22);
}

/// Short haptic helper that never throws on desktop/test platforms.
void lightHaptic() {
  try {
    HapticFeedback.selectionClick();
  } catch (_) {}
}
