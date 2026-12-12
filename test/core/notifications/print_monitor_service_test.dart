import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/core/notifications/notification_service.dart';
import 'package:octofree/core/notifications/print_monitor_service.dart';
import 'package:octofree/widgets/common/confirm_dialog.dart';

class _ProgressCall {
  const _ProgressCall({
    required this.fileName,
    required this.progressPercent,
    this.currentLayer,
    this.totalLayers,
    this.nozzleActual,
    this.nozzleTarget,
    this.bedActual,
    this.bedTarget,
    this.printTimeLeftSeconds,
  });

  final String fileName;
  final int progressPercent;
  final int? currentLayer;
  final int? totalLayers;
  final double? nozzleActual;
  final double? nozzleTarget;
  final double? bedActual;
  final double? bedTarget;
  final int? printTimeLeftSeconds;
}

class _AlertCall {
  const _AlertCall({
    required this.kind,
    required this.title,
    required this.body,
    this.snapshotBytes,
  });

  final PrintAlertKind kind;
  final String title;
  final String body;
  final Uint8List? snapshotBytes;
}

class _FakeNotificationSink implements NotificationSink {
  final List<_ProgressCall> progressCalls = [];
  final List<_AlertCall> alertCalls = [];
  int cancelCount = 0;

  @override
  Future<void> showOrUpdateProgress({
    required String fileName,
    required int progressPercent,
    int? currentLayer,
    int? totalLayers,
    double? nozzleActual,
    double? nozzleTarget,
    double? bedActual,
    double? bedTarget,
    int? printTimeLeftSeconds,
  }) async {
    progressCalls.add(
      _ProgressCall(
        fileName: fileName,
        progressPercent: progressPercent,
        currentLayer: currentLayer,
        totalLayers: totalLayers,
        nozzleActual: nozzleActual,
        nozzleTarget: nozzleTarget,
        bedActual: bedActual,
        bedTarget: bedTarget,
        printTimeLeftSeconds: printTimeLeftSeconds,
      ),
    );
  }

  @override
  Future<void> cancelProgress() async {
    cancelCount++;
  }

  @override
  Future<void> showMilestoneAlert({
    required PrintAlertKind kind,
    required String title,
    required String body,
    Uint8List? snapshotBytes,
  }) async {
    alertCalls.add(
      _AlertCall(
        kind: kind,
        title: title,
        body: body,
        snapshotBytes: snapshotBytes,
      ),
    );
  }
}

PrinterStateSnapshot _printingState({
  String fileName = 'benchy.gcode',
  String filePath = 'benchy.gcode',
  double completion = 10.0,
  int? printTimeLeftSeconds = 600,
  double nozzleActual = 205,
  double nozzleTarget = 205,
  double bedActual = 60,
  double bedTarget = 60,
}) {
  return PrinterStateSnapshot(
    connectionPhase: ConnectionPhase.connected,
    stateText: 'Printing',
    flags: const PrinterFlags(operational: true, printing: true, closedOrError: false),
    job: JobState(
      fileName: fileName,
      filePath: filePath,
      fileOrigin: 'local',
      completion: completion,
      printTimeLeftSeconds: printTimeLeftSeconds,
    ),
    currentTemps: TemperatureSample(
      timestamp: DateTime.utc(2026, 1, 1),
      tool0: TemperatureReading(actual: nozzleActual, target: nozzleTarget),
      bed: TemperatureReading(actual: bedActual, target: bedTarget),
    ),
  );
}

PrinterStateSnapshot _operationalState({
  String fileName = 'benchy.gcode',
  String filePath = 'benchy.gcode',
  double? completion = 100.0,
}) {
  return PrinterStateSnapshot(
    connectionPhase: ConnectionPhase.connected,
    stateText: 'Operational',
    flags: const PrinterFlags(operational: true, ready: true, closedOrError: false),
    job: JobState(
      fileName: fileName,
      filePath: filePath,
      fileOrigin: 'local',
      completion: completion,
    ),
  );
}

void main() {
  group('PrintMonitorService', () {
    late _FakeNotificationSink sink;
    late PrintMonitorService monitor;
    const defaultSettings = NotificationSettings();

    setUp(() {
      sink = _FakeNotificationSink();
      monitor = PrintMonitorService(sink: sink);
    });

    test('shows and updates persistent progress bar during active print and cancels on finish', () async {
      await monitor.onStateUpdate(
        _printingState(completion: 25.4, printTimeLeftSeconds: 1200),
        currentLayer: 12,
        totalLayers: 100,
        settings: defaultSettings.copyWith(notifyLayer1: false, notifyLayer3: false),
      );

      expect(sink.progressCalls, hasLength(1));
      expect(sink.progressCalls.first.fileName, 'benchy.gcode');
      expect(sink.progressCalls.first.progressPercent, 25);
      expect(sink.progressCalls.first.currentLayer, 12);
      expect(sink.progressCalls.first.totalLayers, 100);
      expect(sink.progressCalls.first.nozzleActual, 205);
      expect(sink.progressCalls.first.bedActual, 60);
      expect(sink.cancelCount, 0);

      await monitor.onStateUpdate(
        _operationalState(completion: 100.0),
        settings: defaultSettings.copyWith(notifyLayer1: false, notifyLayer3: false),
      );

      expect(sink.cancelCount, 1);
    });

    test('triggers layer 1, layer 3, and custom layer N milestones once per job', () async {
      const settings = NotificationSettings(
        notifyLayer1: true,
        notifyLayer3: true,
        customLayerMilestones: [5],
      );

      // Layer 1 in progress -> no milestone yet.
      await monitor.onStateUpdate(
        _printingState(completion: 2),
        currentLayer: 1,
        totalLayers: 50,
        settings: settings,
      );
      expect(sink.alertCalls, isEmpty);

      // Layer 1 -> 2: triggers layer 1 done.
      await monitor.onStateUpdate(
        _printingState(completion: 4),
        currentLayer: 2,
        totalLayers: 50,
        settings: settings,
      );
      expect(sink.alertCalls, hasLength(1));
      expect(sink.alertCalls.last.kind, PrintAlertKind.layerMilestone);
      expect(sink.alertCalls.last.title, contains('1re couche'));

      // Duplicate layer 2 tick -> no duplicate alert.
      await monitor.onStateUpdate(
        _printingState(completion: 5),
        currentLayer: 2,
        totalLayers: 50,
        settings: settings,
      );
      expect(sink.alertCalls, hasLength(1));

      // Layer 3 in progress -> no new alert yet.
      await monitor.onStateUpdate(
        _printingState(completion: 7),
        currentLayer: 3,
        totalLayers: 50,
        settings: settings,
      );
      expect(sink.alertCalls, hasLength(1));

      // Layer 3 -> 4: triggers layer 3 done.
      await monitor.onStateUpdate(
        _printingState(completion: 9),
        currentLayer: 4,
        totalLayers: 50,
        settings: settings,
      );
      expect(sink.alertCalls, hasLength(2));
      expect(sink.alertCalls.last.title, contains('3e couche'));

      // Layer 5 -> 6: triggers custom milestone 5.
      await monitor.onStateUpdate(
        _printingState(completion: 14),
        currentLayer: 6,
        totalLayers: 50,
        settings: settings,
      );
      expect(sink.alertCalls, hasLength(3));
      expect(sink.alertCalls.last.title, contains('5'));
    });

    test('triggers printDone on printing -> operational transition with completion >= 98% and avoids duplicates', () async {
      await monitor.onStateUpdate(
        _printingState(completion: 99.1),
        settings: defaultSettings,
      );

      await monitor.onStateUpdate(
        _operationalState(completion: 100.0),
        settings: defaultSettings,
      );

      expect(sink.alertCalls, hasLength(1));
      expect(sink.alertCalls.first.kind, PrintAlertKind.printDone);
      expect(sink.cancelCount, 1);

      // Explicit PrintDone event right after should NOT duplicate.
      await monitor.onOctoEvent('PrintDone', settings: defaultSettings);
      expect(sink.alertCalls, hasLength(1));
    });

    test('does NOT trigger printDone when cancelled at 50%', () async {
      await monitor.onStateUpdate(
        _printingState(completion: 50.0),
        settings: defaultSettings,
      );

      await monitor.onStateUpdate(
        _operationalState(completion: 50.0),
        settings: defaultSettings,
      );

      expect(sink.alertCalls, isEmpty);
      expect(sink.cancelCount, 1);
    });

    test('triggers printDone on explicit PrintDone event', () async {
      await monitor.onStateUpdate(
        _printingState(completion: 95.0),
        settings: defaultSettings,
      );

      await monitor.onOctoEvent(
        'PrintDone',
        payload: {'name': 'benchy.gcode'},
        settings: defaultSettings,
      );

      expect(sink.alertCalls, hasLength(1));
      expect(sink.alertCalls.first.kind, PrintAlertKind.printDone);
      expect(sink.cancelCount, 1);
    });

    test('triggers pause and error alerts and cancels progress on PrintFailed', () async {
      await monitor.onStateUpdate(
        _printingState(completion: 30.0),
        settings: defaultSettings,
      );

      // Paused state.
      await monitor.onStateUpdate(
        PrinterStateSnapshot(
          connectionPhase: ConnectionPhase.connected,
          stateText: 'Paused',
          flags: const PrinterFlags(operational: true, paused: true, closedOrError: false),
          job: const JobState(
            fileName: 'benchy.gcode',
            filePath: 'benchy.gcode',
            fileOrigin: 'local',
            completion: 30.0,
          ),
        ),
        settings: defaultSettings,
      );

      expect(sink.alertCalls, hasLength(1));
      expect(sink.alertCalls.last.kind, PrintAlertKind.printPaused);

      // PrintFailed event.
      await monitor.onOctoEvent(
        'PrintFailed',
        payload: {'name': 'benchy.gcode'},
        settings: defaultSettings,
      );

      expect(sink.alertCalls, hasLength(2));
      expect(sink.alertCalls.last.kind, PrintAlertKind.printError);
      expect(sink.cancelCount, 1);
    });

    test('resets milestones when a new job starts', () async {
      // First job reaches layer 2 -> triggers layer 1 done.
      await monitor.onStateUpdate(
        _printingState(fileName: 'job1.gcode', filePath: 'job1.gcode', completion: 2),
        currentLayer: 1,
        settings: defaultSettings,
      );
      await monitor.onStateUpdate(
        _printingState(fileName: 'job1.gcode', filePath: 'job1.gcode', completion: 4),
        currentLayer: 2,
        settings: defaultSettings,
      );
      expect(sink.alertCalls, hasLength(1));

      // Second job starts with a new jobKey -> layer 1 done should trigger again.
      await monitor.onStateUpdate(
        _printingState(fileName: 'job2.gcode', filePath: 'job2.gcode', completion: 2),
        currentLayer: 1,
        settings: defaultSettings,
      );
      await monitor.onStateUpdate(
        _printingState(fileName: 'job2.gcode', filePath: 'job2.gcode', completion: 4),
        currentLayer: 2,
        settings: defaultSettings,
      );
      expect(sink.alertCalls, hasLength(2));
      expect(sink.alertCalls.last.body, contains('job2.gcode'));
    });

    test('respects disabled notification settings', () async {
      const disabled = NotificationSettings(enabled: false);

      await monitor.onStateUpdate(
        _printingState(completion: 10),
        currentLayer: 1,
        settings: disabled,
      );
      await monitor.onStateUpdate(
        _printingState(completion: 20),
        currentLayer: 2,
        settings: disabled,
      );
      await monitor.onOctoEvent('PrintDone', settings: disabled);

      expect(sink.progressCalls, isEmpty);
      expect(sink.alertCalls, isEmpty);
    });

    test('attaches snapshot bytes to milestone alerts and tolerates fetcher errors', () async {
      final fakeBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final monitorWithSnapshot = PrintMonitorService(
        sink: sink,
        snapshotFetcher: () async => fakeBytes,
      );

      await monitorWithSnapshot.onStateUpdate(
        _printingState(completion: 2),
        currentLayer: 1,
        settings: defaultSettings,
      );
      await monitorWithSnapshot.onStateUpdate(
        _printingState(completion: 4),
        currentLayer: 2,
        settings: defaultSettings,
      );

      expect(sink.alertCalls, hasLength(1));
      expect(sink.alertCalls.first.snapshotBytes, equals(fakeBytes));

      // Fetcher throws -> alert is still delivered without snapshot.
      final sink2 = _FakeNotificationSink();
      final monitorFailingSnapshot = PrintMonitorService(
        sink: sink2,
        snapshotFetcher: () async => throw Exception('camera offline'),
      );
      await monitorFailingSnapshot.onOctoEvent('PrintDone', settings: defaultSettings);
      expect(sink2.alertCalls, hasLength(1));
      expect(sink2.alertCalls.first.snapshotBytes, isNull);
    });

    test('triggers heatingReached once when nozzle and bed reach targets and re-arms on target change', () async {
      PrinterStateSnapshot stateWithTemps(
        double toolActual,
        double toolTarget,
        double bedActual,
        double bedTarget,
      ) {
        return PrinterStateSnapshot(
          connectionPhase: ConnectionPhase.connected,
          stateText: 'Operational',
          flags: const PrinterFlags(operational: true),
          currentTemps: TemperatureSample(
            timestamp: DateTime.utc(2026, 12, 12, 12),
            tool0: TemperatureReading(actual: toolActual, target: toolTarget),
            bed: TemperatureReading(actual: bedActual, target: bedTarget),
          ),
        );
      }

      // Plateau chaud, mais buse encore en chauffe -> pas encore notifié.
      await monitor.onStateUpdate(
        stateWithTemps(160, 205, 60, 60),
        settings: defaultSettings,
      );
      expect(sink.alertCalls, isEmpty);

      // Buse et plateau atteignent la consigne -> notification unique.
      await monitor.onStateUpdate(
        stateWithTemps(204.2, 205, 59.5, 60),
        settings: defaultSettings,
      );
      expect(sink.alertCalls, hasLength(1));
      expect(sink.alertCalls.first.kind, PrintAlertKind.heatingReached);
      expect(sink.alertCalls.first.title, 'Objectifs de chauffe atteints');

      // Oscillations suivantes autour de la consigne -> pas de doublon.
      await monitor.onStateUpdate(
        stateWithTemps(205.5, 205, 60.2, 60),
        settings: defaultSettings,
      );
      expect(sink.alertCalls, hasLength(1));

      // Nouvelle consigne (ex. PETG 235°C) -> réarmement automatique.
      await monitor.onStateUpdate(
        stateWithTemps(206, 235, 60, 60),
        settings: defaultSettings,
      );
      expect(sink.alertCalls, hasLength(1));

      await monitor.onStateUpdate(
        stateWithTemps(234.0, 235, 60, 60),
        settings: defaultSettings,
      );
      expect(sink.alertCalls, hasLength(2));
      expect(sink.alertCalls[1].kind, PrintAlertKind.heatingReached);
    });

    test('triggers printDone even if operational state resets completion to 0 after reaching 99%', () async {
      await monitor.onStateUpdate(
        _printingState(completion: 99.5),
        settings: defaultSettings,
      );
      await monitor.onStateUpdate(
        _operationalState(completion: 0.0),
        settings: defaultSettings,
      );

      expect(sink.alertCalls, hasLength(1));
      expect(sink.alertCalls.first.kind, PrintAlertKind.printDone);
    });

    test('formatEstimatedEndTimeFr and NotificationService.formatEstimatedEndTime format same-day and next-day times', () {
      final now = DateTime(2026, 12, 12, 12, 20);
      expect(
        formatEstimatedEndTimeFr(3 * 3600 + 52 * 60, now: now),
        '16:12',
      );
      expect(
        NotificationService.formatEstimatedEndTime(3 * 3600 + 52 * 60, now: now),
        '16:12',
      );
      expect(
        formatEstimatedEndTimeFr(14 * 3600, now: now),
        'dem. 02:20',
      );
    });
  });
}
