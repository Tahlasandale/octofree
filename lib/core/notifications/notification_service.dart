import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'print_monitor_service.dart';

/// Service natif de notifications Android basé sur `flutter_local_notifications`
/// (v23.0.4), implémentant [NotificationSink].
class NotificationService implements NotificationSink {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String progressChannelId = 'octofree_progress';
  static const String progressChannelName = 'Progression d\'impression';
  static const String progressChannelDescription =
      'Barre de progression silencieuse pendant une impression 3D.';

  static const String alertsChannelId = 'octofree_alerts';
  static const String alertsChannelName = 'Alertes d\'impression';
  static const String alertsChannelDescription =
      'Alertes importantes : fin de couche, fin d\'impression, pause et erreurs.';

  static const int progressNotificationId = 1001;

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  int _nextAlertId = 2000;

  bool get isInitialized => _initialized;

  /// Initialise le plugin et crée les deux canaux Android en français.
  Future<bool> initialize() async {
    if (_initialized) return true;

    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );

    final result = await _plugin.initialize(settings: initSettings);

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      await androidImpl.createNotificationChannel(
        const AndroidNotificationChannel(
          progressChannelId,
          progressChannelName,
          description: progressChannelDescription,
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
          showBadge: false,
        ),
      );

      await androidImpl.createNotificationChannel(
        const AndroidNotificationChannel(
          alertsChannelId,
          alertsChannelName,
          description: alertsChannelDescription,
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
        ),
      );
    }

    _initialized = result ?? true;
    return _initialized;
  }

  /// Demande la permission `POST_NOTIFICATIONS` sur Android 13+ (API 33+).
  Future<bool> requestPermission() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl == null) return true;
    final granted = await androidImpl.requestNotificationsPermission();
    return granted ?? true;
  }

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
    if (!_initialized) {
      await initialize();
    }

    final clamped = progressPercent.clamp(0, 100);
    final title = '$fileName — $clamped %';

    final parts = <String>[];
    if (currentLayer != null) {
      parts.add(
        totalLayers != null
            ? 'Couche $currentLayer/$totalLayers'
            : 'Couche $currentLayer',
      );
    }
    if (nozzleActual != null) {
      final targetPart = (nozzleTarget != null && nozzleTarget > 0)
          ? '/${nozzleTarget.round()}°C'
          : '';
      parts.add('Buse ${nozzleActual.round()}°C$targetPart');
    }
    if (bedActual != null) {
      final targetPart = (bedTarget != null && bedTarget > 0)
          ? '/${bedTarget.round()}°C'
          : '';
      parts.add('Plateau ${bedActual.round()}°C$targetPart');
    }
    if (printTimeLeftSeconds != null && printTimeLeftSeconds > 0) {
      final endStr = formatEstimatedEndTime(printTimeLeftSeconds);
      parts.add('Reste ${_formatDurationShort(printTimeLeftSeconds)} (fin $endStr)');
    }

    final body = parts.isEmpty ? 'Impression en cours…' : parts.join(' • ');

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        progressChannelId,
        progressChannelName,
        channelDescription: progressChannelDescription,
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        onlyAlertOnce: true,
        autoCancel: false,
        silent: true,
        playSound: false,
        enableVibration: false,
        showProgress: true,
        maxProgress: 100,
        progress: clamped,
      ),
    );

    await _plugin.show(
      id: progressNotificationId,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  @override
  Future<void> cancelProgress() async {
    await _plugin.cancel(id: progressNotificationId);
  }

  @override
  Future<void> showMilestoneAlert({
    required PrintAlertKind kind,
    required String title,
    required String body,
    Uint8List? snapshotBytes,
  }) async {
    if (!_initialized) {
      await initialize();
    }

    final ByteArrayAndroidBitmap? bitmap =
        (snapshotBytes != null && snapshotBytes.isNotEmpty)
            ? ByteArrayAndroidBitmap(snapshotBytes)
            : null;

    final StyleInformation? style = bitmap != null
        ? BigPictureStyleInformation(
            bitmap,
            contentTitle: title,
            summaryText: body,
            hideExpandedLargeIcon: true,
          )
        : null;

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        alertsChannelId,
        alertsChannelName,
        channelDescription: alertsChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        largeIcon: bitmap,
        styleInformation: style,
      ),
    );

    final id = _nextAlertId++;
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  static String formatEstimatedEndTime(int secondsLeft, {DateTime? now}) {
    final base = now ?? DateTime.now();
    final end = base.add(Duration(seconds: secondsLeft));
    final hh = end.hour.toString().padLeft(2, '0');
    final mm = end.minute.toString().padLeft(2, '0');
    final baseDay = DateTime(base.year, base.month, base.day);
    final endDay = DateTime(end.year, end.month, end.day);
    final dayDiff = endDay.difference(baseDay).inDays;
    if (dayDiff == 1) return 'dem. $hh:$mm';
    if (dayDiff > 1) return '+${dayDiff}j $hh:$mm';
    return '$hh:$mm';
  }

  static String _formatDurationShort(int totalSeconds) {
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    if (hours > 0) {
      return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    }
    if (minutes > 0) {
      return '${minutes}m';
    }
    return '<1m';
  }
}
