enum DashboardWidgetType {
  webcam('webcam', 'Caméra Live'),
  gcodePreview('gcode_preview', 'Aperçu G-code (Couches)'),
  preview3d('preview3d', 'Aperçu 3D (Objet fini)'),
  jobStatus('job_status', 'Statut & Progression'),
  temperatures('temperatures', 'Températures & Graphique'),
  jogControl('jog_control', 'Déplacements X/Y/Z & M112'),
  extruderControl('extruder_control', 'Extrudeur & Filament'),
  preheatPresets('preheat_presets', 'Presets de Préchauffage'),
  liveTuning('live_tuning', 'Réglages Live (Feed/Flow/Fan/Z)'),
  macros('macros', 'Macros G-code'),
  timelapses('timelapses', 'Timelapses'),
  printerConnection('printer_connection', 'Connexion Série Imprimante');

  const DashboardWidgetType(this.id, this.labelFr);

  final String id;
  final String labelFr;

  static DashboardWidgetType? fromId(String id) {
    // Rétrocompatibilité v1.0.x : quick_controls -> jogControl
    if (id == 'quick_controls') return DashboardWidgetType.jogControl;
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

class DashboardWidgetConfig {
  const DashboardWidgetConfig({
    required this.type,
    this.visible = true,
    this.compact = false,
  });

  final DashboardWidgetType type;
  final bool visible;
  final bool compact;

  DashboardWidgetConfig copyWith({
    DashboardWidgetType? type,
    bool? visible,
    bool? compact,
  }) {
    return DashboardWidgetConfig(
      type: type ?? this.type,
      visible: visible ?? this.visible,
      compact: compact ?? this.compact,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type.id,
        'visible': visible,
        'compact': compact,
      };

  factory DashboardWidgetConfig.fromJson(Map<String, dynamic> json) {
    final type = DashboardWidgetType.fromId((json['type'] as String?) ?? '') ??
        DashboardWidgetType.jobStatus;
    return DashboardWidgetConfig(
      type: type,
      visible: (json['visible'] as bool?) ?? true,
      compact: (json['compact'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DashboardWidgetConfig &&
          type == other.type &&
          visible == other.visible &&
          compact == other.compact;

  @override
  int get hashCode => Object.hash(type, visible, compact);
}

class DashboardLayout {
  const DashboardLayout({
    required this.prepareWidgets,
    required this.printWidgets,
    this.autoSwitchWorkspace = true,
  });

  final List<DashboardWidgetConfig> prepareWidgets;
  final List<DashboardWidgetConfig> printWidgets;
  final bool autoSwitchWorkspace;

  factory DashboardLayout.defaults() {
    return const DashboardLayout(
      autoSwitchWorkspace: true,
      prepareWidgets: [
        DashboardWidgetConfig(
          type: DashboardWidgetType.printerConnection,
          visible: true,
          compact: true,
        ),
        DashboardWidgetConfig(type: DashboardWidgetType.webcam, visible: true),
        DashboardWidgetConfig(
          type: DashboardWidgetType.temperatures,
          visible: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.jogControl,
          visible: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.extruderControl,
          visible: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.preheatPresets,
          visible: true,
        ),
        DashboardWidgetConfig(type: DashboardWidgetType.macros, visible: true),
        DashboardWidgetConfig(
          type: DashboardWidgetType.timelapses,
          visible: true,
          compact: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.jobStatus,
          visible: true,
          compact: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.gcodePreview,
          visible: false,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.preview3d,
          visible: false,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.liveTuning,
          visible: false,
        ),
      ],
      printWidgets: [
        DashboardWidgetConfig(type: DashboardWidgetType.jobStatus, visible: true),
        DashboardWidgetConfig(type: DashboardWidgetType.webcam, visible: true),
        DashboardWidgetConfig(
          type: DashboardWidgetType.gcodePreview,
          visible: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.preview3d,
          visible: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.temperatures,
          visible: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.liveTuning,
          visible: true,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.jogControl,
          visible: false,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.extruderControl,
          visible: false,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.preheatPresets,
          visible: false,
        ),
        DashboardWidgetConfig(type: DashboardWidgetType.macros, visible: false),
        DashboardWidgetConfig(
          type: DashboardWidgetType.timelapses,
          visible: false,
        ),
        DashboardWidgetConfig(
          type: DashboardWidgetType.printerConnection,
          visible: false,
        ),
      ],
    );
  }

  DashboardLayout copyWith({
    List<DashboardWidgetConfig>? prepareWidgets,
    List<DashboardWidgetConfig>? printWidgets,
    bool? autoSwitchWorkspace,
  }) {
    return DashboardLayout(
      prepareWidgets: prepareWidgets ?? this.prepareWidgets,
      printWidgets: printWidgets ?? this.printWidgets,
      autoSwitchWorkspace: autoSwitchWorkspace ?? this.autoSwitchWorkspace,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoSwitchWorkspace': autoSwitchWorkspace,
        'prepareWidgets': prepareWidgets.map((e) => e.toJson()).toList(),
        'printWidgets': printWidgets.map((e) => e.toJson()).toList(),
      };

  static List<DashboardWidgetConfig> _ensureAllTypes(
    List<DashboardWidgetConfig> parsed,
    List<DashboardWidgetConfig> defaults,
  ) {
    final seen = <DashboardWidgetType>{};
    final result = <DashboardWidgetConfig>[];
    for (final item in parsed) {
      if (seen.add(item.type)) {
        result.add(item);
      }
    }
    for (final def in defaults) {
      if (seen.add(def.type)) {
        result.add(def);
      }
    }
    return result;
  }

  factory DashboardLayout.fromJson(Map<String, dynamic>? json) {
    final def = DashboardLayout.defaults();
    if (json == null) return def;

    final rawPrep = json['prepareWidgets'] as List?;
    final rawPrint = json['printWidgets'] as List?;

    final parsedPrep = rawPrep
            ?.whereType<Map<String, dynamic>>()
            .map(DashboardWidgetConfig.fromJson)
            .toList() ??
        def.prepareWidgets;
    final parsedPrint = rawPrint
            ?.whereType<Map<String, dynamic>>()
            .map(DashboardWidgetConfig.fromJson)
            .toList() ??
        def.printWidgets;

    return DashboardLayout(
      autoSwitchWorkspace: (json['autoSwitchWorkspace'] as bool?) ?? true,
      prepareWidgets: _ensureAllTypes(parsedPrep, def.prepareWidgets),
      printWidgets: _ensureAllTypes(parsedPrint, def.printWidgets),
    );
  }
}
