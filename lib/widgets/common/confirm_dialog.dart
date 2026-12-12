import 'package:flutter/material.dart';

Future<bool> showSafetyConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirmer',
  bool isDestructive = true,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(
        isDestructive ? Icons.warning_amber_rounded : Icons.help_outline_rounded,
        color: isDestructive ? scheme.error : scheme.primary,
      ),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          style: isDestructive
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

String formatDurationFr(int? seconds) {
  if (seconds == null || seconds < 0) return '--:--';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  if (h > 0) {
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }
  return '${m.toString().padLeft(2, '0')}m ${s.toString().padLeft(2, '0')}s';
}

String formatEstimatedEndTimeFr(int? secondsLeft, {DateTime? now}) {
  if (secondsLeft == null || secondsLeft <= 0) return '--:--';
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

String formatBytesFr(int? bytes) {
  if (bytes == null || bytes < 0) return '--';
  if (bytes < 1024) return '$bytes o';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} Ko';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
}
