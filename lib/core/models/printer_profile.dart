class TemperaturePreset {
  const TemperaturePreset({
    required this.id,
    required this.name,
    required this.nozzle,
    required this.bed,
  });

  final String id;
  final String name;
  final double nozzle;
  final double bed;

  TemperaturePreset copyWith({
    String? id,
    String? name,
    double? nozzle,
    double? bed,
  }) {
    return TemperaturePreset(
      id: id ?? this.id,
      name: name ?? this.name,
      nozzle: nozzle ?? this.nozzle,
      bed: bed ?? this.bed,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'nozzle': nozzle,
        'bed': bed,
      };

  factory TemperaturePreset.fromJson(Map<String, dynamic> json) {
    return TemperaturePreset(
      id: (json['id'] as String?) ?? 'preset',
      name: (json['name'] as String?) ?? 'Preset',
      nozzle: (json['nozzle'] as num?)?.toDouble() ?? 0,
      bed: (json['bed'] as num?)?.toDouble() ?? 0,
    );
  }

  static const List<TemperaturePreset> defaults = [
    TemperaturePreset(id: 'pla', name: 'PLA', nozzle: 200, bed: 60),
    TemperaturePreset(id: 'petg', name: 'PETG', nozzle: 235, bed: 75),
    TemperaturePreset(id: 'abs', name: 'ABS', nozzle: 245, bed: 100),
    TemperaturePreset(id: 'tpu', name: 'TPU', nozzle: 220, bed: 50),
    TemperaturePreset(id: 'cool', name: 'Refroidir', nozzle: 0, bed: 0),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TemperaturePreset &&
          id == other.id &&
          name == other.name &&
          nozzle == other.nozzle &&
          bed == other.bed;

  @override
  int get hashCode => Object.hash(id, name, nozzle, bed);
}

class GcodeMacro {
  const GcodeMacro({
    required this.id,
    required this.name,
    required this.commands,
    this.confirmBeforeRun = false,
  });

  final String id;
  final String name;
  final List<String> commands;
  final bool confirmBeforeRun;

  GcodeMacro copyWith({
    String? id,
    String? name,
    List<String>? commands,
    bool? confirmBeforeRun,
  }) {
    return GcodeMacro(
      id: id ?? this.id,
      name: name ?? this.name,
      commands: commands ?? this.commands,
      confirmBeforeRun: confirmBeforeRun ?? this.confirmBeforeRun,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'commands': commands,
        'confirmBeforeRun': confirmBeforeRun,
      };

  factory GcodeMacro.fromJson(Map<String, dynamic> json) {
    final rawCmds = json['commands'];
    return GcodeMacro(
      id: (json['id'] as String?) ?? 'macro',
      name: (json['name'] as String?) ?? 'Macro',
      commands: rawCmds is List
          ? rawCmds.map((e) => e.toString()).toList()
          : const <String>[],
      confirmBeforeRun: (json['confirmBeforeRun'] as bool?) ?? false,
    );
  }

  static const List<GcodeMacro> defaults = [
    GcodeMacro(
      id: 'home_all',
      name: 'Origine XYZ',
      commands: ['G28'],
    ),
    GcodeMacro(
      id: 'motors_off',
      name: 'Moteurs OFF',
      commands: ['M84'],
    ),
    GcodeMacro(
      id: 'bed_level',
      name: 'Nivellement (G29)',
      commands: ['G28', 'G29'],
    ),
    GcodeMacro(
      id: 'filament_change',
      name: 'Changement filament',
      commands: ['M600'],
      confirmBeforeRun: true,
    ),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GcodeMacro &&
          id == other.id &&
          name == other.name &&
          confirmBeforeRun == other.confirmBeforeRun &&
          commands.length == other.commands.length &&
          List.generate(commands.length, (i) => commands[i] == other.commands[i])
              .every((e) => e);

  @override
  int get hashCode => Object.hash(id, name, confirmBeforeRun, Object.hashAll(commands));
}

class WebcamConfig {
  const WebcamConfig({
    this.streamUrlOverride,
    this.snapshotUrlOverride,
    this.rotationDegrees = 0,
    this.flipHorizontal = false,
    this.flipVertical = false,
    this.snapshotFallbackOnly = false,
  });

  final String? streamUrlOverride;
  final String? snapshotUrlOverride;
  final int rotationDegrees;
  final bool flipHorizontal;
  final bool flipVertical;
  final bool snapshotFallbackOnly;

  WebcamConfig copyWith({
    String? streamUrlOverride,
    String? snapshotUrlOverride,
    int? rotationDegrees,
    bool? flipHorizontal,
    bool? flipVertical,
    bool? snapshotFallbackOnly,
    bool clearStreamOverride = false,
    bool clearSnapshotOverride = false,
  }) {
    return WebcamConfig(
      streamUrlOverride: clearStreamOverride
          ? null
          : (streamUrlOverride ?? this.streamUrlOverride),
      snapshotUrlOverride: clearSnapshotOverride
          ? null
          : (snapshotUrlOverride ?? this.snapshotUrlOverride),
      rotationDegrees: rotationDegrees ?? this.rotationDegrees,
      flipHorizontal: flipHorizontal ?? this.flipHorizontal,
      flipVertical: flipVertical ?? this.flipVertical,
      snapshotFallbackOnly: snapshotFallbackOnly ?? this.snapshotFallbackOnly,
    );
  }

  Map<String, dynamic> toJson() => {
        'streamUrlOverride': streamUrlOverride,
        'snapshotUrlOverride': snapshotUrlOverride,
        'rotationDegrees': rotationDegrees,
        'flipHorizontal': flipHorizontal,
        'flipVertical': flipVertical,
        'snapshotFallbackOnly': snapshotFallbackOnly,
      };

  factory WebcamConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const WebcamConfig();
    return WebcamConfig(
      streamUrlOverride: json['streamUrlOverride'] as String?,
      snapshotUrlOverride: json['snapshotUrlOverride'] as String?,
      rotationDegrees: (json['rotationDegrees'] as num?)?.toInt() ?? 0,
      flipHorizontal: (json['flipHorizontal'] as bool?) ?? false,
      flipVertical: (json['flipVertical'] as bool?) ?? false,
      snapshotFallbackOnly: (json['snapshotFallbackOnly'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WebcamConfig &&
          streamUrlOverride == other.streamUrlOverride &&
          snapshotUrlOverride == other.snapshotUrlOverride &&
          rotationDegrees == other.rotationDegrees &&
          flipHorizontal == other.flipHorizontal &&
          flipVertical == other.flipVertical &&
          snapshotFallbackOnly == other.snapshotFallbackOnly;

  @override
  int get hashCode => Object.hash(
        streamUrlOverride,
        snapshotUrlOverride,
        rotationDegrees,
        flipHorizontal,
        flipVertical,
        snapshotFallbackOnly,
      );
}

class PrinterProfile {
  const PrinterProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.basicAuthUsername,
    this.customHeaders = const {},
    this.allowSelfSignedCert = false,
    this.webcam = const WebcamConfig(),
    this.bedWidthMm = 220,
    this.bedDepthMm = 220,
    this.bedOriginCenter = false,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String? basicAuthUsername;
  final Map<String, String> customHeaders;
  final bool allowSelfSignedCert;
  final WebcamConfig webcam;
  final double bedWidthMm;
  final double bedDepthMm;
  final bool bedOriginCenter;

  String get normalizedBaseUrl {
    var trimmed = baseUrl.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  PrinterProfile copyWith({
    String? id,
    String? name,
    String? baseUrl,
    String? basicAuthUsername,
    bool clearBasicAuthUsername = false,
    Map<String, String>? customHeaders,
    bool? allowSelfSignedCert,
    WebcamConfig? webcam,
    double? bedWidthMm,
    double? bedDepthMm,
    bool? bedOriginCenter,
  }) {
    return PrinterProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      basicAuthUsername: clearBasicAuthUsername
          ? null
          : (basicAuthUsername ?? this.basicAuthUsername),
      customHeaders: customHeaders ?? this.customHeaders,
      allowSelfSignedCert: allowSelfSignedCert ?? this.allowSelfSignedCert,
      webcam: webcam ?? this.webcam,
      bedWidthMm: bedWidthMm ?? this.bedWidthMm,
      bedDepthMm: bedDepthMm ?? this.bedDepthMm,
      bedOriginCenter: bedOriginCenter ?? this.bedOriginCenter,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'basicAuthUsername': basicAuthUsername,
        'customHeaders': customHeaders,
        'allowSelfSignedCert': allowSelfSignedCert,
        'webcam': webcam.toJson(),
        'bedWidthMm': bedWidthMm,
        'bedDepthMm': bedDepthMm,
        'bedOriginCenter': bedOriginCenter,
      };

  factory PrinterProfile.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['customHeaders'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        headers[entry.key.toString()] = entry.value.toString();
      }
    }
    return PrinterProfile(
      id: (json['id'] as String?) ?? 'default',
      name: (json['name'] as String?) ?? 'Imprimante 3D',
      baseUrl: (json['baseUrl'] as String?) ?? 'http://octopi.local',
      basicAuthUsername: json['basicAuthUsername'] as String?,
      customHeaders: headers,
      allowSelfSignedCert: (json['allowSelfSignedCert'] as bool?) ?? false,
      webcam: WebcamConfig.fromJson(json['webcam'] as Map<String, dynamic>?),
      bedWidthMm: (json['bedWidthMm'] as num?)?.toDouble() ?? 220,
      bedDepthMm: (json['bedDepthMm'] as num?)?.toDouble() ?? 220,
      bedOriginCenter: (json['bedOriginCenter'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrinterProfile &&
          id == other.id &&
          name == other.name &&
          baseUrl == other.baseUrl &&
          basicAuthUsername == other.basicAuthUsername &&
          allowSelfSignedCert == other.allowSelfSignedCert &&
          webcam == other.webcam &&
          bedWidthMm == other.bedWidthMm &&
          bedDepthMm == other.bedDepthMm &&
          bedOriginCenter == other.bedOriginCenter;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        baseUrl,
        basicAuthUsername,
        allowSelfSignedCert,
        webcam,
        bedWidthMm,
        bedDepthMm,
        bedOriginCenter,
      );
}
