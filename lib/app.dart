import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'models/app_settings.dart';
import 'screens/app_shell.dart';
import 'services/settings_controller.dart';
import 'theme/app_theme.dart';

class LuneApp extends StatefulWidget {
  /// Global navigator key so non-UI services can show dialogs / share sheets.
  static final GlobalKey<NavigatorState> rootKey = GlobalKey<NavigatorState>();

  const LuneApp({super.key});

  @override
  State<LuneApp> createState() => _LuneAppState();
}

class _LuneAppState extends State<LuneApp> with WidgetsBindingObserver {
  String _paletteSignature = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Widgets read palette tokens from [AppColors] directly, so after a theme
  /// switch every element must rebuild to pick up the new colours. Marking the
  /// tree dirty keeps navigation state and scroll positions intact (unlike
  /// re-keying the app), while guaranteeing pushed routes are refreshed too.
  void _refreshPaletteTree() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;
    void visit(Element element) {
      element.markNeedsBuild();
      element.visitChildren(visit);
    }
    try {
      root.markNeedsBuild();
    } catch (_) {
      // The root element is managed by the binding; its children still rebuild.
    }
    root.visitChildren(visit);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted) setState(() {});
  }

  ThemeMode _themeModeFor(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.system:
        return ThemeMode.system;
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    settings.applyTheme(platformBrightness);
    final custom = settings.activeCustomTheme;
    final dark = AppColors.isDark;
    final overlay = systemOverlayFor(dark);
    SystemChrome.setSystemUIOverlayStyle(overlay);
    final signature = custom != null
        ? 'custom-${custom.id}-${custom.dark}-${custom.bg}-${custom.surface}-${custom.ink}-${custom.accent}-${custom.accentWarm}'
        : 'builtin-$dark-${settings.accentId}';
    if (_paletteSignature.isNotEmpty && signature != _paletteSignature) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshPaletteTree();
      });
    }
    _paletteSignature = signature;
    return MaterialApp(
      navigatorKey: LuneApp.rootKey,
      title: 'LuneMusic',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      darkTheme: buildAppTheme(),
      themeMode: custom != null ? (custom.dark ? ThemeMode.dark : ThemeMode.light) : _themeModeFor(settings.themeMode),
      home: const AppShell(),
      builder: (context, child) {
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlay,
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: 0.9,
            maxScaleFactor: 1.15,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
