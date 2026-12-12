import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/core/storage/atomic_json_store.dart';
import 'package:octofree/core/storage/secret_store.dart';

void main() {
  group('AtomicJsonStore', () {
    late Directory tempDir;
    late AtomicJsonStore store;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('octofree_store_test_');
      store = AtomicJsonStore(directoryProvider: () async => tempDir);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('writeJson and readJson round-trip without leaving .tmp file', () async {
      final written = await store.writeJson('data.json', {
        'schemaVersion': 1,
        'value': 'ok',
        'count': 42,
      });

      expect(written, isTrue);
      expect(File('${tempDir.path}/data.json').existsSync(), isTrue);
      expect(File('${tempDir.path}/data.json.tmp').existsSync(), isFalse);

      final loaded = await store.readJson('data.json');
      expect(loaded, isNotNull);
      expect(loaded!['value'], 'ok');
      expect(loaded['count'], 42);
    });

    test('preserves previous valid version in .prev.json and recovers on corruption', () async {
      await store.writeJson('config.json', {'version': 1, 'name': 'v1'});
      await store.writeJson('config.json', {'version': 2, 'name': 'v2'});

      final prevFile = File('${tempDir.path}/config.json.prev.json');
      expect(prevFile.existsSync(), isTrue);

      // Corrupt the primary file.
      File('${tempDir.path}/config.json').writeAsStringSync('{corrupted json!!!');

      final recovered = await store.readJson('config.json');
      expect(recovered, isNotNull);
      expect(recovered!['version'], 1);
      expect(recovered['name'], 'v1');
    });

    test('recovers from .prev.json if primary file is missing', () async {
      await store.writeJson('config.json', {'name': 'first'});
      await store.writeJson('config.json', {'name': 'second'});

      File('${tempDir.path}/config.json').deleteSync();

      final recovered = await store.readJson('config.json');
      expect(recovered, isNotNull);
      expect(recovered!['name'], 'first');
    });

    test('Anti-Wipe Shield blocks empty overwrite on existing non-empty file', () async {
      await store.writeJson('profiles.json', {
        'schemaVersion': 1,
        'profiles': [
          {'id': 'p1', 'name': 'Prusa MK4'},
        ],
      });

      final result = await store.writeJson(
        'profiles.json',
        {'schemaVersion': 1, 'profiles': []},
        isEmptyCollection: true,
        allowEmptyOverwrite: false,
      );

      expect(result, isFalse);

      final loaded = await store.readJson('profiles.json');
      expect(loaded, isNotNull);
      expect((loaded!['profiles'] as List).length, 1);
    });

    test('Anti-Wipe Shield allows empty write when file does not exist yet', () async {
      final result = await store.writeJson(
        'profiles.json',
        {'schemaVersion': 1, 'profiles': []},
        isEmptyCollection: true,
      );

      expect(result, isTrue);
      final loaded = await store.readJson('profiles.json');
      expect(loaded, isNotNull);
      expect((loaded!['profiles'] as List), isEmpty);
    });

    test('Anti-Wipe Shield allows empty overwrite when allowEmptyOverwrite is true', () async {
      await store.writeJson('profiles.json', {
        'schemaVersion': 1,
        'profiles': [
          {'id': 'p1', 'name': 'Prusa MK4'},
        ],
      });

      final result = await store.writeJson(
        'profiles.json',
        {'schemaVersion': 1, 'profiles': []},
        isEmptyCollection: true,
        allowEmptyOverwrite: true,
      );

      expect(result, isTrue);
      final loaded = await store.readJson('profiles.json');
      expect(loaded, isNotNull);
      expect((loaded!['profiles'] as List), isEmpty);
    });

    test('serializes 25 parallel writes without race condition or corruption', () async {
      final futures = <Future<bool>>[];
      for (var i = 1; i <= 25; i++) {
        futures.add(
          store.writeJson('concurrent.json', {
            'seq': i,
            'payload': 'entry_$i',
          }),
        );
      }

      final results = await Future.wait(futures);
      expect(results.every((r) => r), isTrue);
      expect(File('${tempDir.path}/concurrent.json.tmp').existsSync(), isFalse);

      final finalData = await store.readJson('concurrent.json');
      expect(finalData, isNotNull);
      expect(finalData!['seq'], 25);
      expect(finalData['payload'], 'entry_25');
    });
  });

  group('OctoFreePersistence', () {
    late Directory tempDir;
    late OctoFreePersistence persistence;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('octofree_persist_test_');
      final store = AtomicJsonStore(directoryProvider: () async => tempDir);
      persistence = OctoFreePersistence(store);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('profiles round-trip and Anti-Wipe Shield', () async {
      const profile = PrinterProfile(
        id: 'mk4',
        name: 'Prusa MK4',
        baseUrl: 'http://192.168.1.42:5000',
        basicAuthUsername: 'admin',
        customHeaders: {'X-Tailscale': '1'},
        allowSelfSignedCert: true,
        webcam: WebcamConfig(
          streamUrlOverride: 'http://192.168.1.42:8080/?action=stream',
          rotationDegrees: 90,
          flipHorizontal: true,
        ),
        bedWidthMm: 250,
        bedDepthMm: 210,
      );

      final saved = await persistence.saveProfiles([profile]);
      expect(saved, isTrue);

      final loaded = await persistence.loadProfiles();
      expect(loaded, hasLength(1));
      expect(loaded.first, equals(profile));
      expect(loaded.first.customHeaders['X-Tailscale'], '1');

      // Attempt accidental wipe -> blocked.
      final blocked = await persistence.saveProfiles([]);
      expect(blocked, isFalse);
      expect(await persistence.loadProfiles(), hasLength(1));

      // Explicit wipe -> allowed.
      final wiped = await persistence.saveProfiles([], allowEmptyOverwrite: true);
      expect(wiped, isTrue);
      expect(await persistence.loadProfiles(), isEmpty);
    });

    test('settings round-trip and backward compatibility with partial JSON', () async {
      final customSettings = AppSettings(
        themeMode: ThemeMode.dark,
        useDynamicColor: false,
        accentSeed: AccentSeedPreset.pixelBlue,
        notifications: const NotificationSettings(
          enabled: true,
          persistentProgressBar: true,
          notifyLayer1: true,
          notifyLayer3: false,
          customLayerMilestones: [5, 10],
          notifyPrintDone: true,
          notifyPauseOrError: true,
        ),
        babystepStepMm: 0.05,
        hideTerminalNoise: false,
        customExtrudeMm: 42.5,
        customPreheatNozzle: 225,
        customPreheatBed: 70,
      );

      await persistence.saveSettings(customSettings);
      final loaded = await persistence.loadSettings();

      expect(loaded.themeMode, ThemeMode.dark);
      expect(loaded.useDynamicColor, isFalse);
      expect(loaded.accentSeed, AccentSeedPreset.pixelBlue);
      expect(loaded.notifications.notifyLayer3, isFalse);
      expect(loaded.notifications.customLayerMilestones, [5, 10]);
      expect(loaded.babystepStepMm, 0.05);
      expect(loaded.hideTerminalNoise, isFalse);
      expect(loaded.customExtrudeMm, 42.5);
      expect(loaded.customPreheatNozzle, 225);
      expect(loaded.customPreheatBed, 70);

      // Simulate legacy JSON missing newer fields.
      File('${tempDir.path}/app_settings.json').writeAsStringSync(
        '{"schemaVersion": 1, "themeMode": "light"}',
      );
      final legacyLoaded = await persistence.loadSettings();
      expect(legacyLoaded.themeMode, ThemeMode.light);
      expect(legacyLoaded.useDynamicColor, isTrue);
      expect(legacyLoaded.notifications.enabled, isTrue);
      expect(legacyLoaded.temperaturePresets, isNotEmpty);
      expect(legacyLoaded.macros, isNotEmpty);
      expect(legacyLoaded.customExtrudeMm, 15.0);
      expect(legacyLoaded.customPreheatNozzle, 215.0);
      expect(legacyLoaded.customPreheatBed, 65.0);
    });
  });

  group('InMemorySecretStore', () {
    test('stores, reads, and deletes secrets isolated per profile', () async {
      final secrets = InMemorySecretStore();

      await secrets.writeApiKey('p1', 'API_KEY_1');
      await secrets.writeBasicAuthPassword('p1', 'SECRET_PWD_1');
      await secrets.writeApiKey('p2', 'API_KEY_2');

      expect(await secrets.readApiKey('p1'), 'API_KEY_1');
      expect(await secrets.readBasicAuthPassword('p1'), 'SECRET_PWD_1');
      expect(await secrets.readApiKey('p2'), 'API_KEY_2');
      expect(await secrets.readBasicAuthPassword('p2'), isNull);

      await secrets.deleteSecretsForProfile('p1');

      expect(await secrets.readApiKey('p1'), isNull);
      expect(await secrets.readBasicAuthPassword('p1'), isNull);
      expect(await secrets.readApiKey('p2'), 'API_KEY_2');
    });
  });
}
