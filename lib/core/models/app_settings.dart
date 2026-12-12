import 'package:flutter/material.dart';
import 'dashboard_layout.dart';
import 'printer_profile.dart';

enum AccentSeedPreset {
  octoprintGreen('octoprint_green', 'Vert OctoPrint', Color(0xFF13C100)),
  pixelBlue('pixel_blue', 'Bleu Pixel', Color(0xFF1A73E8)),
  indigo('indigo', 'Indigo', Color(0xFF3F51B5)),
  teal('teal', 'Sarcelle', Color(0xFF00897B)),
  amber('amber', 'Ambre', Color(0xFFFF8F00)),
  coral('coral', 'Corail', Color(0xFFE53935));

  const AccentSeedPreset(this.id, this.labelFr, this.color);

  final String id;
  final String labelFr;
  final Color color;

  static AccentSeedPreset fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return AccentSeedPreset.octoprintGreen;
  }
}

class NotificationSettings {
  const NotificationSettings({
    this.enabled = true,
    this.persistentProgressBar = true,
    this.notifyLayer1 = true,
    this.notifyLayer3 = true,
    this.customLayerMilestones = const [],
    this.notifyPrintDone = true,
    this.notifyPauseOrError = true,
    this.notifyHeatingReached = true,
  });

  final bool enabled;
  final bool persistentProgressBar;
  final bool notifyLayer1;
  final bool notifyLayer3;
  final List<int> customLayerMilestones;
  final bool notifyPrintDone;
  final bool notifyPauseOrError;
  final bool notifyHeatingReached;

  Set<int> get activeLayerMilestones {
    final set = <int>{...customLayerMilestones.where((l) => l > 0)};
    if (notifyLayer1) set.add(1);
    if (notifyLayer3) set.add(3);
    return set;
  }

  NotificationSettings copyWith({
    bool? enabled,
    bool? persistentProgressBar,
    bool? notifyLayer1,
    bool? notifyLayer3,
    List<int>? customLayerMilestones,
    bool? notifyPrintDone,
    bool? notifyPauseOrError,
    bool? notifyHeatingReached,
  }) {
    return NotificationSettings(
      enabled: enabled ?? this.enabled,
      persistentProgressBar:
          persistentProgressBar ?? this.persistentProgressBar,
      notifyLayer1: notifyLayer1 ?? this.notifyLayer1,
      notifyLayer3: notifyLayer3 ?? this.notifyLayer3,
      customLayerMilestones:
          customLayerMilestones ?? this.customLayerMilestones,
      notifyPrintDone: notifyPrintDone ?? this.notifyPrintDone,
      notifyPauseOrError: notifyPauseOrError ?? this.notifyPauseOrError,
      notifyHeatingReached: notifyHeatingReached ?? this.notifyHeatingReached,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'persistentProgressBar': persistentProgressBar,
        'notifyLayer1': notifyLayer1,
        'notifyLayer3': notifyLayer3,
        'customLayerMilestones': customLayerMilestones,
        'notifyPrintDone': notifyPrintDone,
        'notifyPauseOrError': notifyPauseOrError,
        'notifyHeatingReached': notifyHeatingReached,
      };

  factory NotificationSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const NotificationSettings();
    final rawCustom = json['customLayerMilestones'] as List?;
    return NotificationSettings(
      enabled: (json['enabled'] as bool?) ?? true,
      persistentProgressBar: (json['persistentProgressBar'] as bool?) ?? true,
      notifyLayer1: (json['notifyLayer1'] as bool?) ?? true,
      notifyLayer3: (json['notifyLayer3'] as bool?) ?? true,
      customLayerMilestones: rawCustom
              ?.whereType<num>()
              .map((e) => e.toInt())
              .where((e) => e > 0)
              .toList() ??
          const [],
      notifyPrintDone: (json['notifyPrintDone'] as bool?) ?? true,
      notifyPauseOrError: (json['notifyPauseOrError'] as bool?) ?? true,
      notifyHeatingReached: (json['notifyHeatingReached'] as bool?) ?? true,
    );
  }
}

class AppSettings {
  const AppSettings({
    this.schemaVersion = 1,
    this.themeMode = ThemeMode.system,
    this.useDynamicColor = true,
    this.accentSeed = AccentSeedPreset.octoprintGreen,
    this.dashboardLayout,
    this.temperaturePresets = TemperaturePreset.defaults,
    this.macros = GcodeMacro.defaults,
    this.notifications = const NotificationSettings(),
    this.babystepStepMm = 0.02,
    this.hideTerminalNoise = true,
    this.customExtrudeMm = 15.0,
    this.customPreheatNozzle = 215.0,
    this.customPreheatBed = 65.0,
  });

  final int schemaVersion;
  final ThemeMode themeMode;
  final bool useDynamicColor;
  final AccentSeedPreset accentSeed;
  final DashboardLayout? dashboardLayout;
  final List<TemperaturePreset> temperaturePresets;
  final List<GcodeMacro> macros;
  final NotificationSettings notifications;
  final double babystepStepMm;
  final bool hideTerminalNoise;
  final double customExtrudeMm;
  final double customPreheatNozzle;
  final double customPreheatBed;

  DashboardLayout get effectiveDashboardLayout =>
      dashboardLayout ?? DashboardLayout.defaults();

  AppSettings copyWith({
    int? schemaVersion,
    ThemeMode? themeMode,
    bool? useDynamicColor,
    AccentSeedPreset? accentSeed,
    DashboardLayout? dashboardLayout,
    List<TemperaturePreset>? temperaturePresets,
    List<GcodeMacro>? macros,
    NotificationSettings? notifications,
    double? babystepStepMm,
    bool? hideTerminalNoise,
    double? customExtrudeMm,
    double? customPreheatNozzle,
    double? customPreheatBed,
  }) {
    return AppSettings(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      themeMode: themeMode ?? this.themeMode,
      useDynamicColor: useDynamicColor ?? this.useDynamicColor,
      accentSeed: accentSeed ?? this.accentSeed,
      dashboardLayout: dashboardLayout ?? this.dashboardLayout,
      temperaturePresets: temperaturePresets ?? this.temperaturePresets,
      macros: macros ?? this.macros,
      notifications: notifications ?? this.notifications,
      babystepStepMm: babystepStepMm ?? this.babystepStepMm,
      hideTerminalNoise: hideTerminalNoise ?? this.hideTerminalNoise,
      customExtrudeMm: customExtrudeMm ?? this.customExtrudeMm,
      customPreheatNozzle: customPreheatNozzle ?? this.customPreheatNozzle,
      customPreheatBed: customPreheatBed ?? this.customPreheatBed,
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'themeMode': themeMode.name,
        'useDynamicColor': useDynamicColor,
        'accentSeed': accentSeed.id,
        'dashboardLayout': effectiveDashboardLayout.toJson(),
        'temperaturePresets':
            temperaturePresets.map((e) => e.toJson()).toList(),
        'macros': macros.map((e) => e.toJson()).toList(),
        'notifications': notifications.toJson(),
        'babystepStepMm': babystepStepMm,
        'hideTerminalNoise': hideTerminalNoise,
        'customExtrudeMm': customExtrudeMm,
        'customPreheatNozzle': customPreheatNozzle,
        'customPreheatBed': customPreheatBed,
      };

  factory AppSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AppSettings();

    final modeStr = json['themeMode'] as String?;
    final themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => ThemeMode.system,
    );

    final rawPresets = json['temperaturePresets'] as List?;
    final rawMacros = json['macros'] as List?;

    return AppSettings(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      themeMode: themeMode,
      useDynamicColor: (json['useDynamicColor'] as bool?) ?? true,
      accentSeed: AccentSeedPreset.fromId(json['accentSeed'] as String?),
      dashboardLayout: DashboardLayout.fromJson(
        json['dashboardLayout'] as Map<String, dynamic>?,
      ),
      temperaturePresets: rawPresets != null
          ? rawPresets
              .whereType<Map<String, dynamic>>()
              .map(TemperaturePreset.fromJson)
              .toList()
          : TemperaturePreset.defaults,
      macros: rawMacros != null
          ? rawMacros
              .whereType<Map<String, dynamic>>()
              .map(GcodeMacro.fromJson)
              .toList()
          : GcodeMacro.defaults,
      notifications: NotificationSettings.fromJson(
        json['notifications'] as Map<String, dynamic>?,
      ),
      babystepStepMm: (json['babystepStepMm'] as num?)?.toDouble() ?? 0.02,
      hideTerminalNoise: (json['hideTerminalNoise'] as bool?) ?? true,
      customExtrudeMm: (json['customExtrudeMm'] as num?)?.toDouble() ?? 15.0,
      customPreheatNozzle:
          (json['customPreheatNozzle'] as num?)?.toDouble() ?? 215.0,
      customPreheatBed: (json['customPreheatBed'] as num?)?.toDouble() ?? 65.0,
    );
  }
}
