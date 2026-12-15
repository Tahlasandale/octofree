import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/app.dart';
import 'package:octofree/core/gcode/gcode_parser.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/core/notifications/print_monitor_service.dart';
import 'package:octofree/core/storage/atomic_json_store.dart';
import 'package:octofree/core/storage/secret_store.dart';
import 'package:octofree/providers/app_providers.dart';

const _sampleGcode = '''
;LAYER:0
G90
M82
G1 Z0.2 F1200
G1 X60 Y60 F3000
G1 X160 Y60 E5.0
G1 X160 Y160 E10.0
G1 X60 Y160 E15.0
G1 X60 Y60 E20.0
;LAYER:1
G1 Z0.4 F1200
G1 X70 Y70 F3000
G1 X150 Y70 E25.0
G1 X150 Y150 E30.0
G1 X70 Y150 E35.0
G1 X70 Y70 E40.0
''';

Widget _buildTestApp({
  ProfilesState? profilesState,
  OctoSessionState? sessionState,
  AppSettings? settings,
  int initialTab = 0,
}) {
  return ProviderScope(
    overrides: [
      persistenceProvider
          .overrideWithValue(OctoFreePersistence(InMemoryAtomicJsonStore())),
      secretStoreProvider.overrideWithValue(InMemorySecretStore()),
      notificationSinkProvider.overrideWithValue(const NoopNotificationSink()),
      profilesProvider.overrideWith(
        () => ProfilesNotifier(
          initialState: profilesState ??
              const ProfilesState(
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
        () => SettingsNotifier(initialSettings: settings ?? const AppSettings()),
      ),
      octoSessionProvider.overrideWith(
        () => OctoSessionNotifier(
          initialState: sessionState ??
              OctoSessionState(
                printer: PrinterStateSnapshot(
                  connectionPhase: ConnectionPhase.connected,
                  stateText: 'Impression',
                  flags: const PrinterFlags(operational: true, printing: true),
                  job: const JobState(
                    fileName: 'benchy_0.2mm_PLA.gcode',
                    fileOrigin: 'local',
                    filePath: 'benchy_0.2mm_PLA.gcode',
                    completion: 42.5,
                    filePos: 145,
                    printTimeSeconds: 1800,
                    printTimeLeftSeconds: 2400,
                  ),
                  currentTemps: TemperatureSample(
                    timestamp: DateTime.utc(2026, 12, 11, 22),
                    tool0: const TemperatureReading(actual: 204.8, target: 205),
                    bed: const TemperatureReading(actual: 60.1, target: 60),
                  ),
                ),
                gcodeIndex: GcodeParser.parseString(_sampleGcode),
                loadedGcodeKey: 'local/benchy_0.2mm_PLA.gcode',
              ),
          autoConnect: false,
        ),
      ),
    ],
    child: OctoFreeApp(initialTab: initialTab),
  );
}

void main() {
  testWidgets('Affiche l\'écran d\'accueil quand aucune imprimante n\'est configurée',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        profilesState: const ProfilesState(profiles: [], isLoaded: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bienvenue sur OctoFree'), findsOneWidget);
    expect(find.text('Connecter une imprimante'), findsOneWidget);
  });

  testWidgets('Navigation par swipe entre Accueil, Fichiers et Terminal (3 onglets)',
      (tester) async {
    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    expect(find.text('Statut & Impression'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Rechercher un fichier G-code…'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Masquer M105 / wait'), findsOneWidget);
  });

  testWidgets('Demande une confirmation avant Annuler l\'impression et M112 dans Accueil',
      (tester) async {
    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    // En mode Impression active : pas de switch manuel, bascule auto en Impression
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.text('Impression en cours'), findsOneWidget);
    expect(find.text('Fin estimée'), findsOneWidget);

    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(find.text('Annuler l\'impression ?'), findsOneWidget);

    await tester.tap(find.text('Annuler').last);
    await tester.pumpAndSettle();
  });

  testWidgets('Bascule automatiquement en Préparation si idle (M112, Perso extrusion/chauffe, Timelapses)',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        sessionState: const OctoSessionState(
          printer: PrinterStateSnapshot(
            connectionPhase: ConnectionPhase.connected,
            stateText: 'Prête',
            flags: PrinterFlags(operational: true, printing: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Préparation'), findsOneWidget);

    final listScrollable = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );

    await tester.scrollUntilVisible(
      find.text('M112'),
      300,
      scrollable: listScrollable,
    );
    await tester.tap(find.text('M112'));
    await tester.pumpAndSettle();
    expect(find.text('Arrêt d\'urgence (M112) ?'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Timelapses'),
      300,
      scrollable: listScrollable,
    );
    expect(find.text('Timelapses'), findsOneWidget);
  });

  testWidgets('Affiche la bannière hors ligne si déconnecté avec bouton Configurer',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        sessionState: const OctoSessionState(
          printer: PrinterStateSnapshot(
            connectionPhase: ConnectionPhase.disconnected,
            stateText: 'Hors ligne',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Hors ligne'), findsWidgets);
    expect(find.text('Configurer'), findsOneWidget);
  });

  testWidgets('Ouvre les Paramètres avec bouton Ouvrir la Web UI et jalons couches 1/3',
      (tester) async {
    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Paramètres'));
    await tester.pumpAndSettle();

    expect(find.text('Ouvrir la Web UI'), findsOneWidget);
    expect(find.text('Éteindre le serveur (Shutdown)'), findsOneWidget);
    expect(find.text('Apparence (Material 3 / Pixel)'), findsOneWidget);

    await tester.tap(find.text('Éteindre le serveur (Shutdown)'));
    await tester.pumpAndSettle();
    expect(find.text('Éteindre le serveur OctoPrint ?'), findsOneWidget);
    expect(find.text('Mot de passe OctoPrint'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Alerte fin de la 3e couche'),
      300,
    );
    expect(find.text('Alerte fin de la 1re couche'), findsOneWidget);
    expect(find.text('Alerte fin de la 3e couche'), findsOneWidget);
  });

  testWidgets('Permet de configurer une longueur d\'extrusion et des températures personnalisées',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        sessionState: const OctoSessionState(
          printer: PrinterStateSnapshot(
            connectionPhase: ConnectionPhase.connected,
            stateText: 'Prête',
            flags: PrinterFlags(operational: true, printing: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final listScrollable = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );

    // 1. Extrusion personnalisée
    await tester.scrollUntilVisible(
      find.text('Perso (15 mm)'),
      300,
      scrollable: listScrollable,
    );
    await tester.ensureVisible(find.text('Perso (15 mm)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perso (15 mm)'));
    await tester.pumpAndSettle();

    expect(find.text('Longueur d\'extrusion personnalisée'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '75');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(find.text('Extruder (75 mm)'), findsOneWidget);
    expect(find.text('Rétracter (75 mm)'), findsOneWidget);

    // 2. Températures personnalisées
    await tester.scrollUntilVisible(
      find.text('Perso • 215°/65°'),
      300,
      scrollable: listScrollable,
    );
    await tester.ensureVisible(find.text('Perso • 215°/65°'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perso • 215°/65°'));
    await tester.pumpAndSettle();

    expect(find.text('Températures personnalisées'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '240');
    await tester.enterText(fields.at(1), '85');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(find.text('Perso • 240°/85°'), findsOneWidget);
  });

  testWidgets('Onglet Fichiers affiche le bouton Aperçu 3D / Couches et ouvre la preview',
      (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        initialTab: 1,
        sessionState: const OctoSessionState(
          printer: PrinterStateSnapshot(
            connectionPhase: ConnectionPhase.connected,
            stateText: 'Prête',
            flags: PrinterFlags(operational: true),
          ),
          files: [
            OctoFile(
              name: 'benchy.gcode',
              path: 'benchy.gcode',
              origin: 'local',
              type: 'machinecode',
              size: 102400,
              estimatedPrintTimeSeconds: 1800,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('benchy.gcode'), findsOneWidget);
    expect(find.byTooltip('Aperçu 3D / Couches'), findsOneWidget);

    await tester.tap(find.byTooltip('Aperçu 3D / Couches'));
    await tester.pumpAndSettle();
    expect(find.text('Aucune couche extrudée détectée.'), findsOneWidget);
  });
}
