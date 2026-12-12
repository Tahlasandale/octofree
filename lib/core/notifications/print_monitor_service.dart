import 'dart:typed_data';

import '../models/models.dart';

enum PrintAlertKind {
  heatingReached,
  layerMilestone,
  printDone,
  printPaused,
  printError,
}

/// Interface de sortie pour l'émission des notifications de progression et
/// d'alertes jalons (implémentée par [NotificationService] ou un mock en test).
abstract class NotificationSink {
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
  });

  Future<void> cancelProgress();

  Future<void> showMilestoneAlert({
    required PrintAlertKind kind,
    required String title,
    required String body,
    Uint8List? snapshotBytes,
  });
}

/// Implémentation silencieuse (no-op) utile pour les tests widgets.
class NoopNotificationSink implements NotificationSink {
  const NoopNotificationSink();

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
  }) async {}

  @override
  Future<void> cancelProgress() async {}

  @override
  Future<void> showMilestoneAlert({
    required PrintAlertKind kind,
    required String title,
    required String body,
    Uint8List? snapshotBytes,
  }) async {}
}

/// Logique pure de surveillance d'impression 3D :
/// - Barre de progression persistante tant que l'impression est active
/// - Jalons de couches (fin 1re couche, fin 3e couche, jalons personnalisés N)
/// - Fin d'impression (transition `printing -> operational` >= 98 % ou événement `PrintDone`)
/// - Pause / Erreur (`paused`, `error`, `PrintFailed`)
/// - Anti-doublon strict par `jobKey`, réinitialisé au démarrage d'un nouveau job.
class PrintMonitorService {
  PrintMonitorService({
    required this.sink,
    this.snapshotFetcher,
  });

  final NotificationSink sink;
  final Future<Uint8List?> Function()? snapshotFetcher;

  String? _activeJobKey;
  String? _lastFileName;
  bool _wasJobActive = false;
  bool _wasPrinting = false;
  bool _progressVisible = false;
  double _lastCompletion = 0;
  int _highestLayerSeen = 0;

  final Set<int> _notifiedLayers = <int>{};
  bool _notifiedDone = false;
  bool _notifiedPaused = false;
  bool _notifiedError = false;
  double _lastNotifiedToolTarget = 0;
  double _lastNotifiedBedTarget = 0;
  bool _sawBelowTarget = false;
  bool _heatingAlertSent = false;

  void reset() {
    _resetJobState(null);
    _lastFileName = null;
    _wasJobActive = false;
    _wasPrinting = false;
    _progressVisible = false;
    _lastNotifiedToolTarget = 0;
    _lastNotifiedBedTarget = 0;
    _sawBelowTarget = false;
    _heatingAlertSent = false;
  }

  void _resetJobState(String? newJobKey) {
    _activeJobKey = newJobKey;
    _lastCompletion = 0;
    _highestLayerSeen = 0;
    _notifiedLayers.clear();
    _notifiedDone = false;
    _notifiedPaused = false;
    _notifiedError = false;
  }

  /// Traite un instantané de l'état de l'imprimante et émet les actions
  /// correspondantes vers [sink].
  Future<void> onStateUpdate(
    PrinterStateSnapshot state, {
    int? currentLayer,
    int? totalLayers,
    required NotificationSettings settings,
  }) async {
    final jobKey = state.job.jobKey ?? state.job.fileName;
    final isJobActive = state.flags.isJobActive;
    final isPrinting = state.flags.printing;
    final isPaused = state.flags.paused;
    final isError = state.flags.error;

    // Détection d'un nouveau job : réinitialise tous les jalons anti-doublon.
    if (isJobActive) {
      if (jobKey != null && jobKey != _activeJobKey) {
        _resetJobState(jobKey);
      } else if (!_wasJobActive && (_notifiedDone || _notifiedError)) {
        _resetJobState(jobKey);
      }
      if (state.job.fileName != null && state.job.fileName!.isNotEmpty) {
        _lastFileName = state.job.fileName;
      }
    }

    final fileName =
        (state.job.fileName != null && state.job.fileName!.isNotEmpty)
            ? state.job.fileName!
            : (_lastFileName ?? 'Impression');

    // 1. Barre de progression persistante.
    if (isJobActive && settings.enabled && settings.persistentProgressBar) {
      final percent = (state.job.completion ?? 0).round().clamp(0, 100);
      await sink.showOrUpdateProgress(
        fileName: fileName,
        progressPercent: percent,
        currentLayer: currentLayer,
        totalLayers: totalLayers,
        nozzleActual: state.currentTemps?.tool0.actual,
        nozzleTarget: state.currentTemps?.tool0.target,
        bedActual: state.currentTemps?.bed.actual,
        bedTarget: state.currentTemps?.bed.target,
        printTimeLeftSeconds: state.job.printTimeLeftSeconds,
      );
      _progressVisible = true;
    } else if (_progressVisible &&
        (!isJobActive || !settings.enabled || !settings.persistentProgressBar)) {
      await sink.cancelProgress();
      _progressVisible = false;
    }

    // 2. Jalons de couches (uniquement si impression active et notifications activées).
    if (isJobActive &&
        settings.enabled &&
        currentLayer != null &&
        currentLayer > 0) {
      final prevHighest = _highestLayerSeen;
      if (currentLayer > _highestLayerSeen) {
        _highestLayerSeen = currentLayer;
      }

      final milestones = settings.activeLayerMilestones.toList()..sort();
      for (final milestone in milestones) {
        if (currentLayer > milestone &&
            prevHighest <= milestone &&
            _notifiedLayers.add(milestone)) {
          final layerInfo = totalLayers != null
              ? '$currentLayer/$totalLayers'
              : '$currentLayer';
          final title = _layerMilestoneTitle(milestone);
          final body = '$fileName — Passage à la couche $layerInfo.';
          await _emitAlert(
            kind: PrintAlertKind.layerMilestone,
            title: title,
            body: body,
          );
        }
      }
    }

    // 3. Alerte objectifs de chauffe atteints (buse et/ou plateau).
    await _checkHeatingReached(state, settings);

    // 4. Alertes Pause et Erreur.
    if (settings.enabled && settings.notifyPauseOrError) {
      if (isPaused && !_notifiedPaused) {
        _notifiedPaused = true;
        await _emitAlert(
          kind: PrintAlertKind.printPaused,
          title: 'Impression en pause',
          body: '$fileName — L\'impression a été mise en pause.',
        );
      }
      if (isError && !_notifiedError) {
        _notifiedError = true;
        final details = state.errorMessage ?? state.stateText;
        await _emitAlert(
          kind: PrintAlertKind.printError,
          title: 'Erreur d\'impression',
          body: '$fileName — $details',
        );
      }
    }

    // 4. Fin d'impression par transition d'état (printing -> operational >= 98 %).
    final rawCompletion = state.job.completion;
    final effectiveCompletion =
        (rawCompletion != null && rawCompletion > 0) ? rawCompletion : _lastCompletion;
    if (_wasPrinting &&
        !isJobActive &&
        state.flags.operational &&
        effectiveCompletion >= 98.0) {
      if (settings.enabled && settings.notifyPrintDone && !_notifiedDone) {
        _notifiedDone = true;
        await _emitAlert(
          kind: PrintAlertKind.printDone,
          title: 'Impression terminée',
          body: '$fileName — Impression terminée avec succès.',
        );
      }
    }

    if (isJobActive && state.job.completion != null) {
      _lastCompletion = state.job.completion!;
    }
    _wasJobActive = isJobActive;
    _wasPrinting = isPrinting || (_wasPrinting && isPaused);
  }

  /// Traite un événement explicite du flux WebSocket OctoPrint
  /// (`PrintStarted`, `PrintDone`, `PrintFailed`, `PrintCancelled`, `PrintPaused`, `Error`).
  Future<void> onOctoEvent(
    String eventType, {
    Map<String, dynamic>? payload,
    required NotificationSettings settings,
  }) async {
    final payloadName = payload?['name'] as String?;
    final payloadPath = payload?['path'] as String?;
    final payloadOrigin = payload?['origin'] as String?;
    final fileName = (payloadName != null && payloadName.isNotEmpty)
        ? payloadName
        : (_lastFileName ?? 'Impression');

    switch (eventType) {
      case 'PrintStarted':
        final jobKey = (payloadOrigin != null && payloadPath != null)
            ? '$payloadOrigin/$payloadPath'
            : (payloadName ?? _activeJobKey);
        _resetJobState(jobKey);
        if (payloadName != null && payloadName.isNotEmpty) {
          _lastFileName = payloadName;
        }
        break;

      case 'PrintDone':
        if (_progressVisible) {
          await sink.cancelProgress();
          _progressVisible = false;
        }
        _wasJobActive = false;
        _wasPrinting = false;
        if (settings.enabled && settings.notifyPrintDone && !_notifiedDone) {
          _notifiedDone = true;
          await _emitAlert(
            kind: PrintAlertKind.printDone,
            title: 'Impression terminée',
            body: '$fileName — Impression terminée avec succès.',
          );
        }
        break;

      case 'PrintFailed':
      case 'Error':
        if (_progressVisible) {
          await sink.cancelProgress();
          _progressVisible = false;
        }
        _wasJobActive = false;
        _wasPrinting = false;
        if (settings.enabled && settings.notifyPauseOrError && !_notifiedError) {
          _notifiedError = true;
          final reason = payload?['reason'] as String? ??
              payload?['error'] as String? ??
              'L\'impression s\'est interrompue.';
          await _emitAlert(
            kind: PrintAlertKind.printError,
            title: 'Impression échouée',
            body: '$fileName — $reason',
          );
        }
        break;

      case 'PrintCancelled':
        if (_progressVisible) {
          await sink.cancelProgress();
          _progressVisible = false;
        }
        _wasJobActive = false;
        _wasPrinting = false;
        break;

      case 'PrintPaused':
        if (settings.enabled && settings.notifyPauseOrError && !_notifiedPaused) {
          _notifiedPaused = true;
          await _emitAlert(
            kind: PrintAlertKind.printPaused,
            title: 'Impression en pause',
            body: '$fileName — L\'impression a été mise en pause.',
          );
        }
        break;

      default:
        break;
    }
  }

  Future<void> _checkHeatingReached(
    PrinterStateSnapshot state,
    NotificationSettings settings,
  ) async {
    final temps = state.currentTemps;
    if (temps == null) return;

    final toolTarget = temps.tool0.target;
    final bedTarget = temps.bed.target;

    // Aucune consigne active : on réinitialise l'état de chauffe.
    if (toolTarget <= 0 && bedTarget <= 0) {
      _lastNotifiedToolTarget = 0;
      _lastNotifiedBedTarget = 0;
      _sawBelowTarget = false;
      _heatingAlertSent = false;
      return;
    }

    // Si une consigne a changé, on autorise une nouvelle notification.
    if ((toolTarget - _lastNotifiedToolTarget).abs() >= 1.0 ||
        (bedTarget - _lastNotifiedBedTarget).abs() >= 1.0) {
      _lastNotifiedToolTarget = toolTarget;
      _lastNotifiedBedTarget = bedTarget;
      _sawBelowTarget = false;
      _heatingAlertSent = false;
    }

    const tolerance = 1.5;
    final toolReady = toolTarget <= 0 || temps.tool0.actual >= toolTarget - tolerance;
    final bedReady = bedTarget <= 0 || temps.bed.actual >= bedTarget - tolerance;

    if (!toolReady || !bedReady) {
      _sawBelowTarget = true;
      return;
    }

    if (!settings.enabled ||
        !settings.notifyHeatingReached ||
        !_sawBelowTarget ||
        _heatingAlertSent) {
      return;
    }

    if (toolReady && bedReady) {
      _heatingAlertSent = true;
      final parts = <String>[];
      if (toolTarget > 0) {
        parts.add('Buse ${temps.tool0.actual.round()}°/${toolTarget.round()}°C');
      }
      if (bedTarget > 0) {
        parts.add('Plateau ${temps.bed.actual.round()}°/${bedTarget.round()}°C');
      }
      await _emitAlert(
        kind: PrintAlertKind.heatingReached,
        title: 'Objectifs de chauffe atteints',
        body: parts.join(' • '),
      );
    }
  }

  String _layerMilestoneTitle(int milestone) {
    if (milestone == 1) return '1re couche terminée';
    if (milestone == 3) return '3e couche terminée';
    return 'Couche $milestone terminée';
  }

  Future<void> _emitAlert({
    required PrintAlertKind kind,
    required String title,
    required String body,
  }) async {
    Uint8List? snapshot;
    final fetcher = snapshotFetcher;
    if (fetcher != null) {
      try {
        snapshot = await fetcher();
      } catch (_) {
        snapshot = null;
      }
    }

    await sink.showMilestoneAlert(
      kind: kind,
      title: title,
      body: body,
      snapshotBytes: snapshot,
    );
  }
}
