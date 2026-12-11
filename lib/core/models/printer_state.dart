enum ConnectionPhase {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

class PrinterFlags {
  const PrinterFlags({
    this.operational = false,
    this.printing = false,
    this.paused = false,
    this.pausing = false,
    this.cancelling = false,
    this.error = false,
    this.ready = false,
    this.closedOrError = true,
  });

  final bool operational;
  final bool printing;
  final bool paused;
  final bool pausing;
  final bool cancelling;
  final bool error;
  final bool ready;
  final bool closedOrError;

  bool get isJobActive => printing || paused || pausing || cancelling;

  factory PrinterFlags.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PrinterFlags();
    return PrinterFlags(
      operational: (json['operational'] as bool?) ?? false,
      printing: (json['printing'] as bool?) ?? false,
      paused: (json['paused'] as bool?) ?? false,
      pausing: (json['pausing'] as bool?) ?? false,
      cancelling: (json['cancelling'] as bool?) ?? false,
      error: (json['error'] as bool?) ?? false,
      ready: (json['ready'] as bool?) ?? false,
      closedOrError: (json['closedOrError'] as bool?) ?? false,
    );
  }
}

class TemperatureReading {
  const TemperatureReading({
    this.actual = 0,
    this.target = 0,
  });

  final double actual;
  final double target;

  factory TemperatureReading.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TemperatureReading();
    return TemperatureReading(
      actual: (json['actual'] as num?)?.toDouble() ?? 0,
      target: (json['target'] as num?)?.toDouble() ?? 0,
    );
  }
}

class TemperatureSample {
  const TemperatureSample({
    required this.timestamp,
    required this.tool0,
    required this.bed,
    this.chamber,
  });

  final DateTime timestamp;
  final TemperatureReading tool0;
  final TemperatureReading bed;
  final TemperatureReading? chamber;

  factory TemperatureSample.fromOctoPrintMap(Map<String, dynamic> json) {
    final tsSeconds = (json['time'] as num?)?.toInt();
    final timestamp = tsSeconds != null
        ? DateTime.fromMillisecondsSinceEpoch(tsSeconds * 1000, isUtc: true)
        : DateTime.now().toUtc();
    return TemperatureSample(
      timestamp: timestamp,
      tool0: TemperatureReading.fromJson(json['tool0'] as Map<String, dynamic>?),
      bed: TemperatureReading.fromJson(json['bed'] as Map<String, dynamic>?),
      chamber: json['chamber'] is Map<String, dynamic>
          ? TemperatureReading.fromJson(json['chamber'] as Map<String, dynamic>)
          : null,
    );
  }
}

class JobState {
  const JobState({
    this.fileName,
    this.filePath,
    this.fileOrigin,
    this.fileSize,
    this.completion,
    this.filePos,
    this.printTimeSeconds,
    this.printTimeLeftSeconds,
    this.estimatedPrintTimeSeconds,
  });

  final String? fileName;
  final String? filePath;
  final String? fileOrigin;
  final int? fileSize;
  final double? completion;
  final int? filePos;
  final int? printTimeSeconds;
  final int? printTimeLeftSeconds;
  final double? estimatedPrintTimeSeconds;

  bool get hasFile => fileName != null && fileName!.isNotEmpty;

  String? get jobKey {
    if (fileOrigin == null || filePath == null) return fileName;
    return '$fileOrigin/$filePath';
  }

  factory JobState.fromJson(
    Map<String, dynamic>? jobJson,
    Map<String, dynamic>? progressJson,
  ) {
    final file = jobJson?['file'] as Map<String, dynamic>?;
    return JobState(
      fileName: file?['name'] as String?,
      filePath: file?['path'] as String?,
      fileOrigin: file?['origin'] as String?,
      fileSize: (file?['size'] as num?)?.toInt(),
      estimatedPrintTimeSeconds:
          (jobJson?['estimatedPrintTime'] as num?)?.toDouble(),
      completion: (progressJson?['completion'] as num?)?.toDouble(),
      filePos: (progressJson?['filepos'] as num?)?.toInt(),
      printTimeSeconds: (progressJson?['printTime'] as num?)?.toInt(),
      printTimeLeftSeconds: (progressJson?['printTimeLeft'] as num?)?.toInt(),
    );
  }
}

class SerialConnectionInfo {
  const SerialConnectionInfo({
    this.state = 'Closed',
    this.port,
    this.baudrate,
    this.printerProfile,
    this.availablePorts = const [],
    this.availableBaudrates = const [115200, 250000],
  });

  final String state;
  final String? port;
  final int? baudrate;
  final String? printerProfile;
  final List<String> availablePorts;
  final List<int> availableBaudrates;

  factory SerialConnectionInfo.fromJson(Map<String, dynamic> json) {
    final current = json['current'] as Map<String, dynamic>? ?? const {};
    final options = json['options'] as Map<String, dynamic>? ?? const {};
    return SerialConnectionInfo(
      state: (current['state'] as String?) ?? 'Closed',
      port: current['port'] as String?,
      baudrate: (current['baudrate'] as num?)?.toInt(),
      printerProfile: current['printerProfile'] as String?,
      availablePorts: (options['ports'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      availableBaudrates: (options['baudrates'] as List?)
              ?.whereType<num>()
              .map((e) => e.toInt())
              .toList() ??
          const [115200, 250000],
    );
  }
}

class TerminalLine {
  const TerminalLine({
    required this.timestamp,
    required this.text,
    this.isOutgoing = false,
  });

  final DateTime timestamp;
  final String text;
  final bool isOutgoing;

  bool get isTemperatureNoise {
    final trimmed = text.trim();
    return trimmed.startsWith('Recv: T:') ||
        trimmed.startsWith('Recv:  T:') ||
        trimmed.startsWith('Recv: ok T:') ||
        trimmed == 'Send: M105' ||
        trimmed == 'Recv: wait' ||
        trimmed == 'Recv: ok';
  }
}

class PrinterStateSnapshot {
  const PrinterStateSnapshot({
    this.connectionPhase = ConnectionPhase.disconnected,
    this.stateText = 'Hors ligne',
    this.flags = const PrinterFlags(),
    this.job = const JobState(),
    this.currentTemps,
    this.tempHistory = const [],
    this.currentZ,
    this.serverVersion,
    this.webcamStreamUrl,
    this.webcamSnapshotUrl,
    this.serialInfo = const SerialConnectionInfo(),
    this.lastUpdated,
    this.errorMessage,
  });

  final ConnectionPhase connectionPhase;
  final String stateText;
  final PrinterFlags flags;
  final JobState job;
  final TemperatureSample? currentTemps;
  final List<TemperatureSample> tempHistory;
  final double? currentZ;
  final String? serverVersion;
  final String? webcamStreamUrl;
  final String? webcamSnapshotUrl;
  final SerialConnectionInfo serialInfo;
  final DateTime? lastUpdated;
  final String? errorMessage;

  bool get isConnected => connectionPhase == ConnectionPhase.connected;
  bool get isPrintingOrPaused => flags.isJobActive;

  PrinterStateSnapshot copyWith({
    ConnectionPhase? connectionPhase,
    String? stateText,
    PrinterFlags? flags,
    JobState? job,
    TemperatureSample? currentTemps,
    List<TemperatureSample>? tempHistory,
    double? currentZ,
    String? serverVersion,
    String? webcamStreamUrl,
    String? webcamSnapshotUrl,
    SerialConnectionInfo? serialInfo,
    DateTime? lastUpdated,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PrinterStateSnapshot(
      connectionPhase: connectionPhase ?? this.connectionPhase,
      stateText: stateText ?? this.stateText,
      flags: flags ?? this.flags,
      job: job ?? this.job,
      currentTemps: currentTemps ?? this.currentTemps,
      tempHistory: tempHistory ?? this.tempHistory,
      currentZ: currentZ ?? this.currentZ,
      serverVersion: serverVersion ?? this.serverVersion,
      webcamStreamUrl: webcamStreamUrl ?? this.webcamStreamUrl,
      webcamSnapshotUrl: webcamSnapshotUrl ?? this.webcamSnapshotUrl,
      serialInfo: serialInfo ?? this.serialInfo,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
