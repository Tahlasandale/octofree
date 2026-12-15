import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/core/api/mjpeg_stream_client.dart';
import 'package:octofree/core/api/octoprint_rest_client.dart';
import 'package:octofree/core/api/octoprint_socket_client.dart';
import 'package:octofree/core/gcode/gcode_layer_index.dart';
import 'package:octofree/core/gcode/gcode_parser.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/core/notifications/notification_service.dart';
import 'package:octofree/core/notifications/print_monitor_service.dart';
import 'package:octofree/core/storage/atomic_json_store.dart';
import 'package:octofree/core/storage/secret_store.dart';

final persistenceProvider = Provider<OctoFreePersistence>((ref) {
  return OctoFreePersistence(AtomicJsonStore());
});

final secretStoreProvider = Provider<SecretStore>((ref) {
  return SecureSecretStore();
});

final notificationSinkProvider = Provider<NotificationSink>((ref) {
  return NotificationService();
});

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class ProfilesState {
  const ProfilesState({
    this.profiles = const [],
    this.activeProfileId,
    this.isLoaded = false,
    this.revision = 0,
  });

  final List<PrinterProfile> profiles;
  final String? activeProfileId;
  final bool isLoaded;
  final int revision;

  PrinterProfile? get activeProfile {
    if (profiles.isEmpty) return null;
    if (activeProfileId != null) {
      for (final p in profiles) {
        if (p.id == activeProfileId) return p;
      }
    }
    return profiles.first;
  }

  ProfilesState copyWith({
    List<PrinterProfile>? profiles,
    String? activeProfileId,
    bool clearActiveProfile = false,
    bool? isLoaded,
    int? revision,
  }) {
    return ProfilesState(
      profiles: profiles ?? this.profiles,
      activeProfileId: clearActiveProfile
          ? null
          : (activeProfileId ?? this.activeProfileId),
      isLoaded: isLoaded ?? this.isLoaded,
      revision: revision ?? this.revision,
    );
  }
}

class ProfilesNotifier extends Notifier<ProfilesState> {
  ProfilesNotifier({this.initialState});

  final ProfilesState? initialState;

  @override
  ProfilesState build() {
    if (initialState != null) return initialState!;
    Future.microtask(load);
    return const ProfilesState();
  }

  Future<void> load() async {
    final persistence = ref.read(persistenceProvider);
    final loaded = await persistence.loadProfiles();
    state = ProfilesState(
      profiles: loaded,
      activeProfileId: loaded.isNotEmpty ? loaded.first.id : null,
      isLoaded: true,
    );
  }

  Future<void> addOrUpdateProfile(
    PrinterProfile profile, {
    String? apiKey,
    String? basicAuthPassword,
  }) async {
    final secrets = ref.read(secretStoreProvider);
    if (apiKey != null && apiKey.isNotEmpty) {
      await secrets.writeApiKey(profile.id, apiKey);
    }
    if (basicAuthPassword != null && basicAuthPassword.isNotEmpty) {
      await secrets.writeBasicAuthPassword(profile.id, basicAuthPassword);
    }

    final list = [...state.profiles];
    final idx = list.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      list[idx] = profile;
    } else {
      list.add(profile);
    }

    state = state.copyWith(
      profiles: list,
      activeProfileId: profile.id,
      isLoaded: true,
      revision: state.revision + 1,
    );
    await ref.read(persistenceProvider).saveProfiles(list);
  }

  Future<void> deleteProfile(String profileId) async {
    final list = state.profiles.where((p) => p.id != profileId).toList();
    final nextActive = state.activeProfileId == profileId
        ? (list.isNotEmpty ? list.first.id : null)
        : state.activeProfileId;

    state = state.copyWith(
      profiles: list,
      activeProfileId: nextActive,
      clearActiveProfile: nextActive == null,
    );
    await ref.read(secretStoreProvider).deleteSecretsForProfile(profileId);
    await ref
        .read(persistenceProvider)
        .saveProfiles(list, allowEmptyOverwrite: list.isEmpty);
  }

  void selectProfile(String profileId) {
    if (state.profiles.any((p) => p.id == profileId)) {
      state = state.copyWith(activeProfileId: profileId);
    }
  }
}

final profilesProvider = NotifierProvider<ProfilesNotifier, ProfilesState>(
  ProfilesNotifier.new,
);

class SettingsNotifier extends Notifier<AppSettings> {
  SettingsNotifier({this.initialSettings});

  final AppSettings? initialSettings;

  @override
  AppSettings build() {
    if (initialSettings != null) return initialSettings!;
    Future.microtask(load);
    return const AppSettings();
  }

  Future<void> load() async {
    final loaded = await ref.read(persistenceProvider).loadSettings();
    state = loaded;
  }

  Future<void> _update(AppSettings next) async {
    state = next;
    await ref.read(persistenceProvider).saveSettings(next);
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _update(state.copyWith(themeMode: mode));

  Future<void> setUseDynamicColor(bool value) =>
      _update(state.copyWith(useDynamicColor: value));

  Future<void> setAccentSeed(AccentSeedPreset preset) =>
      _update(state.copyWith(accentSeed: preset));

  Future<void> setDashboardLayout(DashboardLayout layout) =>
      _update(state.copyWith(dashboardLayout: layout));

  Future<void> setNotifications(NotificationSettings notifications) =>
      _update(state.copyWith(notifications: notifications));

  Future<void> setTemperaturePresets(List<TemperaturePreset> presets) =>
      _update(state.copyWith(temperaturePresets: presets));

  Future<void> setMacros(List<GcodeMacro> macros) =>
      _update(state.copyWith(macros: macros));

  Future<void> setBabystepStepMm(double step) =>
      _update(state.copyWith(babystepStepMm: step));

  Future<void> setHideTerminalNoise(bool hide) =>
      _update(state.copyWith(hideTerminalNoise: hide));

  Future<void> setCustomExtrudeMm(double mm) =>
      _update(state.copyWith(customExtrudeMm: mm));

  Future<void> setCustomPreheat({
    required double nozzle,
    required double bed,
  }) =>
      _update(
        state.copyWith(
          customPreheatNozzle: nozzle,
          customPreheatBed: bed,
        ),
      );
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class OctoSessionState {
  const OctoSessionState({
    this.printer = const PrinterStateSnapshot(),
    this.files = const [],
    this.isLoadingFiles = false,
    this.terminalLines = const [],
    this.systemCommands = const [],
    this.gcodeIndex,
    this.loadedGcodeKey,
    this.isLoadingGcode = false,
    this.inspectedLayer,
    this.feedratePercent = 100,
    this.flowratePercent = 100,
    this.fanPercent = 0,
    this.babystepOffsetMm = 0.0,
    this.manualWorkspaceMode,
    this.lastActionError,
    this.authHeaders = const {},
    this.connectedUsername,
    this.timelapseData = const OctoTimelapseData(),
    this.isLoadingTimelapses = false,
  });

  final PrinterStateSnapshot printer;
  final List<OctoFile> files;
  final bool isLoadingFiles;
  final List<TerminalLine> terminalLines;
  final List<OctoSystemCommand> systemCommands;
  final GcodeLayerIndex? gcodeIndex;
  final String? loadedGcodeKey;
  final bool isLoadingGcode;
  final int? inspectedLayer;
  final int feedratePercent;
  final int flowratePercent;
  final int fanPercent;
  final double babystepOffsetMm;

  /// Null = auto switch based on printing state; true = force Print; false = force Prepare.
  final bool? manualWorkspaceMode;
  final String? lastActionError;
  final Map<String, String> authHeaders;
  final String? connectedUsername;
  final OctoTimelapseData timelapseData;
  final bool isLoadingTimelapses;

  int? get currentLiveLayer {
    final index = gcodeIndex;
    final pos = printer.job.filePos;
    if (index == null || index.isEmpty || pos == null) return null;
    return index.layerIndexForByteOffset(pos);
  }

  int? get totalLayers {
    final index = gcodeIndex;
    if (index == null || index.isEmpty) return null;
    return index.totalLayers;
  }

  bool isPrintWorkspaceActive(bool autoSwitch) {
    if (manualWorkspaceMode != null) return manualWorkspaceMode!;
    if (!autoSwitch) return false;
    return printer.isPrintingOrPaused;
  }

  OctoSessionState copyWith({
    PrinterStateSnapshot? printer,
    List<OctoFile>? files,
    bool? isLoadingFiles,
    List<TerminalLine>? terminalLines,
    List<OctoSystemCommand>? systemCommands,
    GcodeLayerIndex? gcodeIndex,
    bool clearGcodeIndex = false,
    String? loadedGcodeKey,
    bool clearLoadedGcodeKey = false,
    bool? isLoadingGcode,
    int? inspectedLayer,
    bool clearInspectedLayer = false,
    int? feedratePercent,
    int? flowratePercent,
    int? fanPercent,
    double? babystepOffsetMm,
    bool? manualWorkspaceMode,
    bool clearManualWorkspaceMode = false,
    String? lastActionError,
    bool clearLastActionError = false,
    Map<String, String>? authHeaders,
    String? connectedUsername,
    OctoTimelapseData? timelapseData,
    bool? isLoadingTimelapses,
  }) {
    return OctoSessionState(
      printer: printer ?? this.printer,
      files: files ?? this.files,
      isLoadingFiles: isLoadingFiles ?? this.isLoadingFiles,
      terminalLines: terminalLines ?? this.terminalLines,
      systemCommands: systemCommands ?? this.systemCommands,
      gcodeIndex: clearGcodeIndex ? null : (gcodeIndex ?? this.gcodeIndex),
      loadedGcodeKey: clearLoadedGcodeKey
          ? null
          : (loadedGcodeKey ?? this.loadedGcodeKey),
      isLoadingGcode: isLoadingGcode ?? this.isLoadingGcode,
      inspectedLayer: clearInspectedLayer
          ? null
          : (inspectedLayer ?? this.inspectedLayer),
      feedratePercent: feedratePercent ?? this.feedratePercent,
      flowratePercent: flowratePercent ?? this.flowratePercent,
      fanPercent: fanPercent ?? this.fanPercent,
      babystepOffsetMm: babystepOffsetMm ?? this.babystepOffsetMm,
      manualWorkspaceMode: clearManualWorkspaceMode
          ? null
          : (manualWorkspaceMode ?? this.manualWorkspaceMode),
      lastActionError: clearLastActionError
          ? null
          : (lastActionError ?? this.lastActionError),
      authHeaders: authHeaders ?? this.authHeaders,
      connectedUsername: connectedUsername ?? this.connectedUsername,
      timelapseData: timelapseData ?? this.timelapseData,
      isLoadingTimelapses: isLoadingTimelapses ?? this.isLoadingTimelapses,
    );
  }
}

class OctoSessionNotifier extends Notifier<OctoSessionState> {
  OctoSessionNotifier({this.initialState, this.autoConnect = true});

  final OctoSessionState? initialState;
  final bool autoConnect;

  OctoPrintRestClient? _restClient;
  OctoPrintSocketClient? _socketClient;
  StreamSubscription<OctoSocketMessage>? _socketSub;
  PrintMonitorService? _monitor;
  String? _connectedProfileId;
  int _connectedRevision = -1;
  AppLifecycleListener? _lifecycleListener;

  @override
  OctoSessionState build() {
    ref.onDispose(() {
      _lifecycleListener?.dispose();
      _lifecycleListener = null;
      _teardownConnection();
    });
    if (autoConnect) {
      _lifecycleListener = AppLifecycleListener(
        onPause: () => unawaited(_handleAppPaused()),
        onHide: () => unawaited(_handleAppPaused()),
        onResume: () => unawaited(_handleAppResumed()),
      );
      ref.listen<ProfilesState>(profilesProvider, (previous, next) {
        final active = next.activeProfile;
        if (active != null &&
            (active.id != _connectedProfileId ||
                next.revision != _connectedRevision)) {
          _connectedRevision = next.revision;
          unawaited(connectToProfile(active));
        } else if (active == null && _connectedProfileId != null) {
          disconnect();
        }
      });
    }
    return initialState ?? const OctoSessionState();
  }

  Future<void> _handleAppPaused() async {
    await _socketClient?.pauseForBackground();
  }

  Future<void> _handleAppResumed() async {
    final socket = _socketClient;
    final rest = _restClient;
    if (socket == null || rest == null) return;
    (String, String)? session;
    try {
      session = await rest.passiveLogin();
    } catch (_) {}
    await socket.resumeFromBackground(
      authUser: session?.$1,
      authSession: session?.$2,
    );
  }

  void _teardownConnection() {
    _socketSub?.cancel();
    _socketSub = null;
    _socketClient?.dispose();
    _socketClient = null;
    _restClient?.close();
    _restClient = null;
    _connectedProfileId = null;
  }

  void disconnect() {
    _teardownConnection();
    state = state.copyWith(
      printer: state.printer.copyWith(
        connectionPhase: ConnectionPhase.disconnected,
        stateText: 'Hors ligne',
      ),
    );
  }

  Future<void> connectToProfile(PrinterProfile profile) async {
    _teardownConnection();
    _connectedProfileId = profile.id;

    state = state.copyWith(
      printer: PrinterStateSnapshot(
        connectionPhase: ConnectionPhase.connecting,
        stateText: 'Connexion…',
      ),
      clearLastActionError: true,
    );

    final secrets = ref.read(secretStoreProvider);
    final apiKey = (await secrets.readApiKey(profile.id)) ?? '';
    final basicPwd = await secrets.readBasicAuthPassword(profile.id);

    final rest = OctoPrintRestClient(
      profile: profile,
      apiKey: apiKey,
      basicAuthPassword: basicPwd,
    );
    _restClient = rest;
    state = state.copyWith(authHeaders: rest.buildAuthHeaders());

    _monitor = PrintMonitorService(
      sink: ref.read(notificationSinkProvider),
      snapshotFetcher: _fetchCurrentSnapshotForNotification,
    );

    try {
      final version = await rest.fetchVersion();

      // /api/settings requiert souvent la permission Admin (SETTINGS_READ) :
      // on le rend non bloquant pour fonctionner même avec une clé utilisateur.
      OctoServerSettings? serverSettings;
      try {
        serverSettings = await rest.fetchSettings();
      } catch (_) {}

      SerialConnectionInfo serial = const SerialConnectionInfo();
      try {
        serial = await rest.fetchConnection();
      } catch (_) {}

      final defaultStream = '${profile.normalizedBaseUrl}/webcam/?action=stream';
      final defaultSnap = '${profile.normalizedBaseUrl}/webcam/?action=snapshot';

      state = state.copyWith(
        printer: state.printer.copyWith(
          connectionPhase: ConnectionPhase.connected,
          serverVersion: version.text.isNotEmpty ? version.text : version.server,
          webcamStreamUrl: profile.webcam.streamUrlOverride ??
              serverSettings?.webcamStreamUrl ??
              defaultStream,
          webcamSnapshotUrl: profile.webcam.snapshotUrlOverride ??
              serverSettings?.webcamSnapshotUrl ??
              defaultSnap,
          serialInfo: serial,
          lastUpdated: DateTime.now(),
          clearError: true,
        ),
      );

      // Start WebSocket with passive session auth
      (String, String)? session;
      try {
        session = await rest.passiveLogin();
      } catch (_) {}
      if (session != null) {
        state = state.copyWith(connectedUsername: session.$1);
      }
      final socket = OctoPrintSocketClient(
        baseUrl: profile.normalizedBaseUrl,
        headers: rest.buildAuthHeaders(),
        allowSelfSignedCert: profile.allowSelfSignedCert,
      );
      _socketClient = socket;
      _socketSub = socket.messages.listen(_handleSocketMessage);
      socket.connect(
        authUser: session?.$1,
        authSession: session?.$2,
      );

      // Refresh job, files, timelapses & system commands in parallel
      unawaited(refreshFiles());
      unawaited(refreshTimelapses());
      unawaited(_refreshSystemCommands());
      unawaited(_refreshJobOnce());
    } on OctoPrintApiException catch (e) {
      final friendly = e.isAuthError
          ? 'Clé API manquante ou refusée (HTTP ${e.statusCode}). Ouvrez Modifier / Appairer pour configurer votre clé.'
          : e.message;
      state = state.copyWith(
        printer: state.printer.copyWith(
          connectionPhase: ConnectionPhase.error,
          stateText: e.isAuthError ? 'Clé API requise' : 'Erreur de connexion',
          errorMessage: friendly,
        ),
        lastActionError: friendly,
      );
    } catch (e) {
      state = state.copyWith(
        printer: state.printer.copyWith(
          connectionPhase: ConnectionPhase.error,
          stateText: 'Erreur de connexion',
          errorMessage: e.toString(),
        ),
        lastActionError: e.toString(),
      );
    }
  }

  Future<Uint8List?> _fetchCurrentSnapshotForNotification() async {
    final rest = _restClient;
    final snapUrl = state.printer.webcamSnapshotUrl;
    if (rest != null && snapUrl != null && snapUrl.isNotEmpty) {
      try {
        final bytes = await rest.fetchSnapshotBytes(snapUrl);
        if (bytes.isNotEmpty) return bytes;
      } catch (_) {}
    }

    final streamUrl = state.printer.webcamStreamUrl;
    if (streamUrl == null || streamUrl.isEmpty) return null;

    final allowSelfSigned =
        ref.read(profilesProvider).activeProfile?.allowSelfSignedCert ?? false;
    final mjpeg = MjpegStreamClient();
    try {
      final frame = await mjpeg
          .connect(
            streamUrl,
            headers: state.authHeaders,
            allowSelfSignedCert: allowSelfSigned,
          )
          .first
          .timeout(const Duration(seconds: 2));
      return frame.isNotEmpty ? frame : null;
    } catch (_) {
      return null;
    } finally {
      mjpeg.dispose();
    }
  }

  Future<void> _refreshJobOnce() async {
    final rest = _restClient;
    if (rest == null) return;
    try {
      final res = await rest.fetchJobState();
      state = state.copyWith(
        printer: state.printer.copyWith(
          job: res.job,
          stateText: res.state.isNotEmpty ? res.state : state.printer.stateText,
        ),
      );
      unawaited(_ensureGcodeLoadedForCurrentJob());
    } catch (_) {}
  }

  Future<void> _refreshSystemCommands() async {
    final rest = _restClient;
    if (rest == null) return;
    try {
      final cmds = await rest.fetchSystemCommands();
      state = state.copyWith(systemCommands: cmds);
    } catch (_) {}
  }

  void _handleSocketMessage(OctoSocketMessage message) {
    switch (message) {
      case ConnectionStatusMessage(:final phase, :final errorMessage):
        state = state.copyWith(
          printer: state.printer.copyWith(
            connectionPhase: phase,
            stateText: phase == ConnectionPhase.reconnecting
                ? 'Reconnexion…'
                : (phase == ConnectionPhase.disconnected
                    ? 'Hors ligne'
                    : state.printer.stateText),
            errorMessage: errorMessage,
            clearError: errorMessage == null,
          ),
        );
      case HistoryStateMessage(
          :final stateText,
          :final flags,
          :final job,
          :final tempHistory,
          :final currentZ,
          :final logs,
        ):
        final mergedHistory = tempHistory.length > 180
            ? tempHistory.sublist(tempHistory.length - 180)
            : tempHistory;
        final nextPrinter = state.printer.copyWith(
          connectionPhase: ConnectionPhase.connected,
          stateText: stateText,
          flags: flags,
          job: job,
          tempHistory: mergedHistory,
          currentTemps: mergedHistory.isNotEmpty
              ? mergedHistory.last
              : state.printer.currentTemps,
          currentZ: currentZ ?? state.printer.currentZ,
          lastUpdated: DateTime.now(),
        );
        state = state.copyWith(
          printer: nextPrinter,
          terminalLines: _appendTerminalLogs(state.terminalLines, logs),
        );
        unawaited(_ensureGcodeLoadedForCurrentJob());
        unawaited(_notifyMonitor(nextPrinter));
      case CurrentStateMessage(
          :final stateText,
          :final flags,
          :final job,
          :final currentTemps,
          :final currentZ,
          :final logs,
        ):
        final history = [...state.printer.tempHistory];
        if (currentTemps != null) {
          history.add(currentTemps);
          if (history.length > 180) {
            history.removeRange(0, history.length - 180);
          }
        }
        final nextPrinter = state.printer.copyWith(
          connectionPhase: ConnectionPhase.connected,
          stateText: stateText,
          flags: flags,
          job: job,
          currentTemps: currentTemps ?? state.printer.currentTemps,
          tempHistory: history,
          currentZ: currentZ ?? state.printer.currentZ,
          lastUpdated: DateTime.now(),
        );
        state = state.copyWith(
          printer: nextPrinter,
          terminalLines: _appendTerminalLogs(state.terminalLines, logs),
        );
        unawaited(_ensureGcodeLoadedForCurrentJob());
        unawaited(_notifyMonitor(nextPrinter));
      case OctoEventMessage(:final type, :final payload):
        final monitor = _monitor;
        if (monitor != null) {
          unawaited(
            monitor.onOctoEvent(
              type,
              payload: payload,
              settings: ref.read(settingsProvider).notifications,
            ),
          );
        }
        if (type == 'UpdatedFiles' || type == 'Upload') {
          unawaited(refreshFiles());
        }
    }
  }

  List<TerminalLine> _appendTerminalLogs(
    List<TerminalLine> existing,
    List<String> logs,
  ) {
    if (logs.isEmpty) return existing;
    final now = DateTime.now();
    final updated = [
      ...existing,
      for (final line in logs) TerminalLine(timestamp: now, text: line),
    ];
    if (updated.length > 500) {
      return updated.sublist(updated.length - 500);
    }
    return updated;
  }

  Future<void> _notifyMonitor(PrinterStateSnapshot printer) async {
    final monitor = _monitor;
    if (monitor == null) return;
    await monitor.onStateUpdate(
      printer,
      currentLayer: state.currentLiveLayer,
      totalLayers: state.totalLayers,
      settings: ref.read(settingsProvider).notifications,
    );
  }

  Future<void> _ensureGcodeLoadedForCurrentJob() async {
    final rest = _restClient;
    final job = state.printer.job;
    final key = job.jobKey;
    if (rest == null ||
        key == null ||
        job.fileOrigin == null ||
        job.filePath == null ||
        state.loadedGcodeKey == key ||
        state.isLoadingGcode) {
      return;
    }

    state = state.copyWith(isLoadingGcode: true);
    try {
      final path = '/downloads/files/${job.fileOrigin}/${job.filePath}';
      final content = await rest.downloadGcodeContent(path);
      final index = await GcodeParser.parseInIsolate(content);
      state = state.copyWith(
        gcodeIndex: index,
        loadedGcodeKey: key,
        isLoadingGcode: false,
        clearInspectedLayer: true,
      );
    } catch (_) {
      state = state.copyWith(isLoadingGcode: false);
    }
  }

  Future<GcodeLayerIndex?> loadGcodePreviewForFile(OctoFile file) async {
    final rest = _restClient;
    if (rest == null) return null;
    final target =
        file.downloadUrl ?? '/downloads/files/${file.origin}/${file.path}';
    final content = await rest.downloadGcodeContent(target);
    return GcodeParser.parseInIsolate(content);
  }

  void setInspectedLayer(int? layerNumber) {
    state = state.copyWith(
      inspectedLayer: layerNumber,
      clearInspectedLayer: layerNumber == null,
    );
  }

  void setManualWorkspaceMode(bool? forcePrint) {
    state = state.copyWith(
      manualWorkspaceMode: forcePrint,
      clearManualWorkspaceMode: forcePrint == null,
    );
  }

  Future<void> _runAction(Future<void> Function(OctoPrintRestClient rest) fn) async {
    final rest = _restClient;
    if (rest == null) return;
    try {
      state = state.copyWith(clearLastActionError: true);
      await fn(rest);
    } catch (e) {
      state = state.copyWith(lastActionError: e.toString());
    }
  }

  Future<void> refreshFiles() async {
    final rest = _restClient;
    if (rest == null) return;
    state = state.copyWith(isLoadingFiles: true);
    try {
      final files = await rest.fetchFiles(recursive: true);
      state = state.copyWith(files: files, isLoadingFiles: false);
    } catch (e) {
      state = state.copyWith(
        isLoadingFiles: false,
        lastActionError: e.toString(),
      );
    }
  }

  Future<void> startJob() => _runAction((r) => r.sendJobCommand('start'));

  Future<void> togglePause() =>
      _runAction((r) => r.sendJobCommand('pause', action: 'toggle'));

  Future<void> cancelJob() => _runAction((r) => r.sendJobCommand('cancel'));

  Future<void> setToolTarget(double temp) =>
      _runAction((r) => r.setToolTarget(temp));

  Future<void> setBedTarget(double temp) =>
      _runAction((r) => r.setBedTarget(temp));

  Future<void> jog({double? x, double? y, double? z}) =>
      _runAction((r) => r.jog(x: x, y: y, z: z));

  Future<void> home(List<String> axes) => _runAction((r) => r.home(axes));

  Future<void> extrude(double amountMm) =>
      _runAction((r) => r.extrude(amountMm));

  Future<void> setFeedrate(int percent) async {
    state = state.copyWith(feedratePercent: percent);
    await _runAction((r) => r.setFeedrate(percent));
  }

  Future<void> setFlowrate(int percent) async {
    state = state.copyWith(flowratePercent: percent);
    await _runAction((r) => r.setFlowrate(percent));
  }

  Future<void> setFanPercent(int percent) async {
    final clamped = percent.clamp(0, 100);
    state = state.copyWith(fanPercent: clamped);
    final pwm = ((clamped / 100.0) * 255).round();
    final cmd = clamped == 0 ? 'M107' : 'M106 S$pwm';
    await sendGcode([cmd]);
  }

  Future<void> babystepZ(double deltaMm) async {
    final next = double.parse((state.babystepOffsetMm + deltaMm).toStringAsFixed(3));
    state = state.copyWith(babystepOffsetMm: next);
    final sign = deltaMm >= 0 ? '' : '';
    await sendGcode(['M290 Z$sign${deltaMm.toStringAsFixed(2)}']);
  }

  Future<void> sendGcode(List<String> commands) async {
    final now = DateTime.now();
    final appended = [
      ...state.terminalLines,
      for (final cmd in commands)
        TerminalLine(timestamp: now, text: 'Send: $cmd', isOutgoing: true),
    ];
    state = state.copyWith(
      terminalLines:
          appended.length > 500 ? appended.sublist(appended.length - 500) : appended,
    );
    await _runAction((r) => r.sendGcodeCommands(commands));
  }

  Future<void> emergencyStop() => sendGcode(['M112']);

  Future<void> selectAndPrintFile(OctoFile file, {bool print = true}) async {
    await _runAction(
      (r) => r.selectAndPrintFile(file.origin, file.path, print: print),
    );
  }

  Future<void> deleteFile(OctoFile file) async {
    await _runAction((r) => r.deleteFile(file.origin, file.path));
    await refreshFiles();
  }

  Future<void> uploadGcodeFile(
    String filePath,
    String fileName, {
    void Function(int sent, int total)? onProgress,
  }) async {
    await _runAction(
      (r) => r.uploadGcodeFile(filePath, fileName, onProgress: onProgress),
    );
    await refreshFiles();
  }

  Future<void> connectSerial({String? port, int? baudrate}) async {
    await _runAction((r) => r.connectPrinter(port: port, baudrate: baudrate));
    final rest = _restClient;
    if (rest != null) {
      try {
        final serial = await rest.fetchConnection();
        state = state.copyWith(
          printer: state.printer.copyWith(serialInfo: serial),
        );
      } catch (_) {}
    }
  }

  Future<void> disconnectSerial() async {
    await _runAction((r) => r.disconnectPrinter());
    final rest = _restClient;
    if (rest != null) {
      try {
        final serial = await rest.fetchConnection();
        state = state.copyWith(
          printer: state.printer.copyWith(serialInfo: serial),
        );
      } catch (_) {}
    }
  }

  Future<void> executeSystemCommand(OctoSystemCommand cmd) =>
      _runAction((r) => r.executeSystemCommand(cmd.source, cmd.action));

  Future<void> refreshTimelapses() async {
    final rest = _restClient;
    if (rest == null) return;
    state = state.copyWith(isLoadingTimelapses: true);
    try {
      final data = await rest.fetchTimelapses();
      state = state.copyWith(timelapseData: data, isLoadingTimelapses: false);
    } catch (_) {
      state = state.copyWith(isLoadingTimelapses: false);
    }
  }

  Future<void> setTimelapseMode(String type) async {
    final rest = _restClient;
    if (rest == null) return;
    await _runAction((r) async {
      final updated = await r.setTimelapseConfig(
        type: type,
        intervalSeconds: state.timelapseData.intervalSeconds,
        save: true,
      );
      state = state.copyWith(timelapseData: updated);
    });
  }

  Future<void> deleteTimelapse(String filename) async {
    await _runAction((r) => r.deleteTimelapse(filename));
    await refreshTimelapses();
  }

  Future<void> shutdownServerWithPassword({
    required String username,
    required String password,
  }) async {
    final rest = _restClient;
    if (rest == null) {
      throw const OctoPrintApiException(
        message: 'Aucune connexion active vers le serveur OctoPrint.',
      );
    }
    await rest.shutdownServerWithPassword(
      username: username,
      password: password,
    );
  }
}

final octoSessionProvider =
    NotifierProvider<OctoSessionNotifier, OctoSessionState>(
  OctoSessionNotifier.new,
);
