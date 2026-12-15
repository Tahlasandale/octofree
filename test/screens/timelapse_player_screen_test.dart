import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/api/octoprint_rest_client.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/core/notifications/print_monitor_service.dart';
import 'package:octofree/core/storage/atomic_json_store.dart';
import 'package:octofree/core/storage/secret_store.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/screens/timelapse/timelapse_player_screen.dart';
import 'package:octofree/widgets/dashboard/dashboard_widgets.dart';
import 'package:video_player/video_player.dart';

class _PendingVideoController extends VideoPlayerController {
  _PendingVideoController()
    : super.networkUrl(
        Uri.parse('http://octopi.local:5000/downloads/timelapse/benchy.mp4'),
      );

  @override
  Future<void> initialize() => Completer<void>().future;
}

class _FailingVideoController extends VideoPlayerController {
  _FailingVideoController()
    : super.networkUrl(
        Uri.parse('http://octopi.local:5000/downloads/timelapse/benchy.mp4'),
      );

  @override
  Future<void> initialize() => Future<void>.error(Exception('boom'));
}

VideoPlayerController _pendingFactory(Uri url, Map<String, String> headers) =>
    _PendingVideoController();

VideoPlayerController _failingFactory(Uri url, Map<String, String> headers) =>
    _FailingVideoController();

void main() {
  group('TimelapsePlayerScreen', () {
    testWidgets('affiche le titre et un indicateur pendant le chargement', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TimelapsePlayerScreen(
            title: 'benchy.mp4',
            url: 'http://octopi.local:5000/downloads/timelapse/benchy.mp4',
            headers: const {'X-Api-Key': 'test-key'},
            controllerFactory: _pendingFactory,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('benchy.mp4'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('affiche un message clair quand la lecture échoue', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TimelapsePlayerScreen(
            title: 'benchy.mp4',
            url: 'http://octopi.local:5000/downloads/timelapse/benchy.mp4',
            headers: const {'X-Api-Key': 'test-key'},
            controllerFactory: _failingFactory,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Impossible de lire ce timelapse.'), findsOneWidget);
    });
  });

  group('TimelapsesDashboardCard', () {
    testWidgets('le tap sur un timelapse ouvre le lecteur plein écran', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            persistenceProvider.overrideWithValue(
              OctoFreePersistence(InMemoryAtomicJsonStore()),
            ),
            secretStoreProvider.overrideWithValue(InMemorySecretStore()),
            notificationSinkProvider.overrideWithValue(
              const NoopNotificationSink(),
            ),
            profilesProvider.overrideWith(
              () => ProfilesNotifier(
                initialState: const ProfilesState(
                  profiles: [
                    PrinterProfile(
                      id: 'p1',
                      name: 'Ender 3 Pro',
                      baseUrl: 'http://100.92.29.40',
                    ),
                  ],
                  activeProfileId: 'p1',
                  isLoaded: true,
                ),
              ),
            ),
            settingsProvider.overrideWith(
              () => SettingsNotifier(initialSettings: const AppSettings()),
            ),
            octoSessionProvider.overrideWith(
              () => OctoSessionNotifier(
                initialState: const OctoSessionState(
                  authHeaders: {'X-Api-Key': 'test-key'},
                  timelapseData: OctoTimelapseData(
                    type: 'zchange',
                    files: [
                      OctoTimelapseFile(
                        name: 'benchy_20261212.mp4',
                        url: 'http://octopi.local:5000/downloads/timelapse/benchy_20261212.mp4',
                      ),
                    ],
                  ),
                ),
                autoConnect: false,
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: TimelapsesDashboardCard(controllerFactory: _pendingFactory),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('benchy_20261212.mp4'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(TimelapsePlayerScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TimelapsePlayerScreen),
          matching: find.text('benchy_20261212.mp4'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byIcon(Icons.arrow_back));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.byType(TimelapsesDashboardCard), findsOneWidget);
      expect(find.byType(TimelapsePlayerScreen), findsNothing);
    });

    testWidgets('affiche tous les timelapses sans limite même en mode compact', (
      tester,
    ) async {
      final allFiles = List.generate(
        6,
        (i) => OctoTimelapseFile(
          name: 'timelapse_${i + 1}.mp4',
          url: 'http://octopi.local:5000/downloads/timelapse/timelapse_${i + 1}.mp4',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            persistenceProvider.overrideWithValue(
              OctoFreePersistence(InMemoryAtomicJsonStore()),
            ),
            secretStoreProvider.overrideWithValue(InMemorySecretStore()),
            notificationSinkProvider.overrideWithValue(
              const NoopNotificationSink(),
            ),
            profilesProvider.overrideWith(
              () => ProfilesNotifier(
                initialState: const ProfilesState(
                  profiles: [
                    PrinterProfile(
                      id: 'p1',
                      name: 'Ender 3 Pro',
                      baseUrl: 'http://100.92.29.40',
                    ),
                  ],
                  activeProfileId: 'p1',
                  isLoaded: true,
                ),
              ),
            ),
            settingsProvider.overrideWith(
              () => SettingsNotifier(initialSettings: const AppSettings()),
            ),
            octoSessionProvider.overrideWith(
              () => OctoSessionNotifier(
                initialState: OctoSessionState(
                  timelapseData: OctoTimelapseData(
                    type: 'zchange',
                    files: allFiles,
                  ),
                ),
                autoConnect: false,
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: TimelapsesDashboardCard(
                  compact: true,
                  controllerFactory: _pendingFactory,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Timelapses (6)'), findsOneWidget);
      for (var i = 1; i <= 6; i++) {
        expect(find.text('timelapse_$i.mp4'), findsOneWidget);
      }
    });
  });
}
