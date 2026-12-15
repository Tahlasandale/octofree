import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/gcode/gcode_3d_painter.dart';
import 'package:octofree/core/gcode/gcode_parser.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/core/notifications/print_monitor_service.dart';
import 'package:octofree/core/storage/atomic_json_store.dart';
import 'package:octofree/core/storage/secret_store.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/widgets/dashboard/dashboard_widgets.dart';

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

Future<void> _pumpCard(
  WidgetTester tester, {
  OctoSessionState sessionState = const OctoSessionState(),
}) async {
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
            initialState: sessionState,
            autoConnect: false,
          ),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(body: Gcode3dPreviewDashboardCard()),
      ),
    ),
  );
  await tester.pump();
}

Gcode3dPainter? _findPreviewPainter(WidgetTester tester) {
  for (final widget in tester.widgetList<CustomPaint>(
    find.byType(CustomPaint),
  )) {
    final painter = widget.painter;
    if (painter is Gcode3dPainter) return painter;
  }
  return null;
}

void main() {
  group('Gcode3dPreviewDashboardCard', () {
    testWidgets('affiche un aperçu 3D et pivote au glisser', (tester) async {
      await _pumpCard(
        tester,
        sessionState: OctoSessionState(
          gcodeIndex: GcodeParser.parseString(_sampleGcode),
        ),
      );

      final before = _findPreviewPainter(tester);
      expect(before, isNotNull);
      expect(before!.yawRad, Gcode3dPainter.defaultYawRad);
      expect(before.segments, isNotEmpty);

      await tester.drag(
        find.byKey(const Key('gcode3d-preview-gesture')),
        const Offset(120, 40),
      );
      await tester.pump();

      final after = _findPreviewPainter(tester);
      expect(after, isNotNull);
      expect(after!.yawRad, isNot(closeTo(before.yawRad, 1e-9)));

      // Le bouton de recentrage apparaît dès que la vue est personnalisée.
      expect(find.byTooltip('Recentrer la vue'), findsOneWidget);
      await tester.tap(find.byTooltip('Recentrer la vue'));
      await tester.pump();

      final reset = _findPreviewPainter(tester);
      expect(reset!.yawRad, Gcode3dPainter.defaultYawRad);
      expect(reset.pitchRad, Gcode3dPainter.defaultPitchRad);
      expect(reset.zoom, 1.0);

      // Vide le timer du recognizer double-tap avant la fin du test.
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('ouvre la vue 3D plein écran au clic sur le bouton dédié',
        (tester) async {
      await _pumpCard(
        tester,
        sessionState: OctoSessionState(
          gcodeIndex: GcodeParser.parseString(_sampleGcode),
        ),
      );

      expect(find.byTooltip('Plein écran 3D'), findsOneWidget);
      await tester.tap(find.byTooltip('Plein écran 3D'));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Aperçu 3D'), findsOneWidget);
    });

    testWidgets('affiche le placeholder sans G-code chargé', (tester) async {
      await _pumpCard(tester);

      expect(
        find.text('Lancez ou sélectionnez un G-code pour afficher les couches.'),
        findsOneWidget,
      );
      expect(_findPreviewPainter(tester), isNull);
    });
  });
}
