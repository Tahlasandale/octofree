import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/screens/home_shell.dart';
import 'package:octofree/theme/app_theme.dart';

class OctoFreeApp extends ConsumerStatefulWidget {
  const OctoFreeApp({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<OctoFreeApp> createState() => _OctoFreeAppState();
}

class _OctoFreeAppState extends ConsumerState<OctoFreeApp> {
  Color? _dynamicSeedColor;

  @override
  void initState() {
    super.initState();
    _loadDynamicSeed();
  }

  Future<void> _loadDynamicSeed() async {
    if (kIsWeb) return;
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette != null && mounted) {
        setState(() {
          _dynamicSeedColor = Color(palette.primary.get(40));
        });
        return;
      }
      final accent = await DynamicColorPlugin.getAccentColor();
      if (accent != null && mounted) {
        setState(() => _dynamicSeedColor = accent);
      }
    } catch (_) {
      // Platform or test environment without dynamic color support.
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final effectiveSeed = (settings.useDynamicColor && _dynamicSeedColor != null)
        ? _dynamicSeedColor!
        : settings.accentSeed.color;

    final lightTheme = AppTheme.build(
      brightness: Brightness.light,
      fallbackSeed: effectiveSeed,
    );
    final darkTheme = AppTheme.build(
      brightness: Brightness.dark,
      fallbackSeed: effectiveSeed,
    );

    return MaterialApp(
      title: 'OctoFree',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: lightTheme,
      darkTheme: darkTheme,
      home: HomeShell(initialIndex: widget.initialTab),
    );
  }
}
