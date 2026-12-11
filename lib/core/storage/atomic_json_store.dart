import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/models.dart';

/// Persistance JSON atomique zéro-perte avec file sérialisée par fichier,
/// sauvegarde `.prev.json` et Bouclier Anti-Écrasement (*Anti-Wipe Shield*).
class AtomicJsonStore {
  AtomicJsonStore({Future<Directory> Function()? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _directoryProvider;
  final Map<String, Future<void>> _writeQueues = <String, Future<void>>{};

  /// Écrit [data] dans [fileName] de manière atomique via `<fileName>.tmp`
  /// puis `rename()`, tout en préservant l'ancienne version valide dans
  /// `<fileName>.prev.json`.
  ///
  /// Retourne `false` si le Bouclier Anti-Écrasement bloque l'écriture d'une
  /// collection vide sur un fichier existant non vide.
  Future<bool> writeJson(
    String fileName,
    Map<String, dynamic> data, {
    bool isEmptyCollection = false,
    bool allowEmptyOverwrite = false,
  }) {
    return _enqueue(fileName, () async {
      final dir = await _directoryProvider();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final targetFile = File('${dir.path}/$fileName');
      final tmpFile = File('${dir.path}/$fileName.tmp');
      final prevFile = File('${dir.path}/$fileName.prev.json');

      final targetExists = await targetFile.exists();

      // Anti-Wipe Shield : interdit d'écraser un fichier existant non vide par
      // une collection vide sans confirmation explicite.
      if (isEmptyCollection && !allowEmptyOverwrite && targetExists) {
        final existingLength = await targetFile.length();
        if (existingLength > 0) {
          return false;
        }
      }

      // Conserve l'ancienne version valide dans .prev.json avant remplacement.
      if (targetExists) {
        try {
          final existingRaw = await targetFile.readAsString();
          final decoded = jsonDecode(existingRaw);
          if (decoded is Map<String, dynamic>) {
            final prevTmp = File('${dir.path}/$fileName.prev.tmp');
            await prevTmp.writeAsString(existingRaw, flush: true);
            await prevTmp.rename(prevFile.path);
          }
        } catch (_) {
          // Ne jamais écraser un .prev.json sain par un fichier principal corrompu.
        }
      }

      final encoded = jsonEncode(data);
      await tmpFile.writeAsString(encoded, flush: true);
      await tmpFile.rename(targetFile.path);
      return true;
    });
  }

  /// Lit et décode [fileName]. Si le fichier est absent, illisible ou corrompu,
  /// tente automatiquement la récupération depuis `<fileName>.prev.json`.
  Future<Map<String, dynamic>?> readJson(String fileName) async {
    final pending = _writeQueues[fileName];
    if (pending != null) {
      await pending.catchError((_) {});
    }

    final dir = await _directoryProvider();
    final targetFile = File('${dir.path}/$fileName');
    final prevFile = File('${dir.path}/$fileName.prev.json');

    final primary = await _tryReadMap(targetFile);
    if (primary != null) {
      return primary;
    }

    return _tryReadMap(prevFile);
  }

  /// Attend la fin de toutes les écritures en file (utile lors de la mise en
  /// arrière-plan de l'application).
  Future<void> flush() async {
    final futures = List<Future<void>>.from(_writeQueues.values);
    if (futures.isEmpty) return;
    await Future.wait(futures.map((f) => f.catchError((_) {})));
  }

  Future<Map<String, dynamic>?> _tryReadMap(File file) async {
    try {
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;
      final decoded = jsonDecode(content);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<T> _enqueue<T>(String key, Future<T> Function() action) {
    final previous = _writeQueues[key] ?? Future<void>.value();
    final completer = Completer<T>();

    final next = previous.catchError((_) {}).then((_) async {
      try {
        final result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });

    _writeQueues[key] = next;
    next.whenComplete(() {
      if (identical(_writeQueues[key], next)) {
        _writeQueues.remove(key);
      }
    });

    return completer.future;
  }
}

/// Implémentation en mémoire de [AtomicJsonStore] destinée aux tests widgets
/// (`testWidgets` / `FakeAsync`) sans accès disque `dart:io`.
class InMemoryAtomicJsonStore extends AtomicJsonStore {
  InMemoryAtomicJsonStore() : super(directoryProvider: _unusedDirectory);

  static Future<Directory> _unusedDirectory() {
    throw UnsupportedError('InMemoryAtomicJsonStore n\'utilise pas le disque.');
  }

  final Map<String, String> _files = <String, String>{};
  final Map<String, String> _prevFiles = <String, String>{};

  @override
  Future<bool> writeJson(
    String fileName,
    Map<String, dynamic> data, {
    bool isEmptyCollection = false,
    bool allowEmptyOverwrite = false,
  }) async {
    final existing = _files[fileName];
    if (isEmptyCollection &&
        !allowEmptyOverwrite &&
        existing != null &&
        existing.isNotEmpty) {
      return false;
    }
    if (existing != null) {
      _prevFiles[fileName] = existing;
    }
    _files[fileName] = jsonEncode(data);
    return true;
  }

  @override
  Future<Map<String, dynamic>?> readJson(String fileName) async {
    final raw = _files[fileName] ?? _prevFiles[fileName];
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      final backup = _prevFiles[fileName];
      if (backup == null) return null;
      final decoded = jsonDecode(backup);
      return decoded is Map<String, dynamic> ? decoded : null;
    }
  }

  @override
  Future<void> flush() async {}
}

/// Couche typée de haut niveau pour la persistance des profils d'imprimantes
/// et des réglages d'OctoFree.
class OctoFreePersistence {
  const OctoFreePersistence(this.store);

  static const String profilesFileName = 'profiles.json';
  static const String settingsFileName = 'app_settings.json';
  static const int currentSchemaVersion = 1;

  final AtomicJsonStore store;

  Future<List<PrinterProfile>> loadProfiles() async {
    final json = await store.readJson(profilesFileName);
    if (json == null) return const [];
    final rawProfiles = json['profiles'];
    if (rawProfiles is! List) return const [];
    return rawProfiles
        .whereType<Map<String, dynamic>>()
        .map(PrinterProfile.fromJson)
        .toList();
  }

  Future<bool> saveProfiles(
    List<PrinterProfile> profiles, {
    bool allowEmptyOverwrite = false,
  }) {
    return store.writeJson(
      profilesFileName,
      {
        'schemaVersion': currentSchemaVersion,
        'profiles': profiles.map((p) => p.toJson()).toList(),
      },
      isEmptyCollection: profiles.isEmpty,
      allowEmptyOverwrite: allowEmptyOverwrite,
    );
  }

  Future<AppSettings> loadSettings() async {
    final json = await store.readJson(settingsFileName);
    return AppSettings.fromJson(json);
  }

  Future<bool> saveSettings(AppSettings settings) {
    return store.writeJson(settingsFileName, settings.toJson());
  }
}
