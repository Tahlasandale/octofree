import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/gcode/gcode_parser.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/core/notifications/print_monitor_service.dart';
import 'package:octofree/core/storage/atomic_json_store.dart';
import 'package:octofree/core/storage/secret_store.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/screens/home_shell.dart';
import 'package:octofree/screens/settings/settings_screen.dart';
import 'package:octofree/theme/app_theme.dart';

const _demoGcode = '''
;LAYER:0
G90
M82
G1 Z0.2 F1200
G1 X50 Y50 F3000
G1 X170 Y50 E6.0
G1 X170 Y170 E12.0
G1 X50 Y170 E18.0
G1 X50 Y50 E24.0
;LAYER:1
G1 Z0.4 F1200
G1 X65 Y65 F3000
G1 X155 Y65 E30.0
G1 X155 Y155 E36.0
G1 X65 Y155 E42.0
G1 X65 Y65 E48.0
;LAYER:2
G1 Z0.6 F1200
G1 X80 Y80 F3000
G1 X140 Y80 E54.0
G1 X140 Y140 E60.0
G1 X80 Y140 E66.0
G1 X80 Y80 E72.0
''';

Future<void> _loadFontFamily(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var loadedAny = false;
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = file.readAsBytesSync();
    loader.addFont(
      Future.value(
        ByteData.view(bytes.buffer, bytes.offsetInBytes, bytes.lengthInBytes),
      ),
    );
    loadedAny = true;
  }
  if (loadedAny) {
    await loader.load();
  }
}

OctoSessionState _buildDemoSession() {
  final baseTime = DateTime.utc(2026, 12, 11, 21, 0);
  final history = List.generate(
    24,
    (i) => TemperatureSample(
      timestamp: baseTime.add(Duration(seconds: i * 10)),
      tool0: TemperatureReading(
        actual: (170 + i * 1.5).clamp(170, 205),
        target: 205,
      ),
      bed: TemperatureReading(
        actual: (48 + i * 0.6).clamp(48, 60),
        target: 60,
      ),
    ),
  );

  final index = GcodeParser.parseString(_demoGcode);

  return OctoSessionState(
    printer: PrinterStateSnapshot(
      connectionPhase: ConnectionPhase.connected,
      stateText: 'Impression',
      flags: const PrinterFlags(operational: true, printing: true),
      job: const JobState(
        fileName: '3DBenchy_0.2mm_PLA.gcode',
        fileOrigin: 'local',
        filePath: '3DBenchy_0.2mm_PLA.gcode',
        completion: 64.2,
        filePos: 260,
        printTimeSeconds: 2940,
        printTimeLeftSeconds: 1620,
      ),
      currentTemps: history.last,
      tempHistory: history,
      serverVersion: 'OctoPrint 1.10.3',
    ),
    gcodeIndex: index,
    loadedGcodeKey: 'local/3DBenchy_0.2mm_PLA.gcode',
    feedratePercent: 100,
    flowratePercent: 100,
    fanPercent: 100,
    babystepOffsetMm: -0.04,
    files: const [
      OctoFile(
        name: '3DBenchy_0.2mm_PLA.gcode',
        path: '3DBenchy_0.2mm_PLA.gcode',
        origin: 'local',
        type: 'machinecode',
        size: 3420120,
        dateEpochSeconds: 1765480000,
        estimatedPrintTimeSeconds: 4560,
      ),
      OctoFile(
        name: 'Support_Casque_PETG.gcode',
        path: 'Support_Casque_PETG.gcode',
        origin: 'local',
        type: 'machinecode',
        size: 8912400,
        dateEpochSeconds: 1765400000,
        estimatedPrintTimeSeconds: 11200,
      ),
      OctoFile(
        name: 'Calibration_Cube_20mm.gcode',
        path: 'Calibration_Cube_20mm.gcode',
        origin: 'sdcard',
        type: 'machinecode',
        size: 482100,
        dateEpochSeconds: 1765300000,
        estimatedPrintTimeSeconds: 1320,
      ),
    ],
    terminalLines: [
      TerminalLine(
        timestamp: baseTime,
        text: 'Send: G28',
        isOutgoing: true,
      ),
      TerminalLine(
        timestamp: baseTime,
        text: 'Recv: echo:Homing XYZ complete',
      ),
      TerminalLine(
        timestamp: baseTime,
        text: 'Send: M290 Z-0.04',
        isOutgoing: true,
      ),
      TerminalLine(
        timestamp: baseTime,
        text: 'Recv: echo:Babystepping Z -0.04mm',
      ),
    ],
  );
}

Widget _wrapDemo({
  int initialTab = 0,
  Widget? overrideHome,
  OctoSessionState? overrideSession,
}) {
  const settings = AppSettings(
    themeMode: ThemeMode.dark,
    useDynamicColor: false,
    accentSeed: AccentSeedPreset.octoprintGreen,
  );
  final baseDark = AppTheme.build(
    brightness: Brightness.dark,
    fallbackSeed: AccentSeedPreset.octoprintGreen.color,
  );
  final goldenTheme = baseDark.copyWith(
    textTheme: baseDark.textTheme.apply(fontFamily: 'Roboto'),
    primaryTextTheme: baseDark.primaryTextTheme.apply(fontFamily: 'Roboto'),
  );

  return ProviderScope(
    overrides: [
      persistenceProvider
          .overrideWithValue(OctoFreePersistence(InMemoryAtomicJsonStore())),
      secretStoreProvider.overrideWithValue(InMemorySecretStore()),
      notificationSinkProvider.overrideWithValue(const NoopNotificationSink()),
      clockProvider.overrideWithValue(() => DateTime(2026, 12, 11, 21, 0)),
      profilesProvider.overrideWith(
        () => ProfilesNotifier(
          initialState: const ProfilesState(
            profiles: [
              PrinterProfile(
                id: 'demo_1',
                name: 'Ender 3 Pro (Atelier)',
                baseUrl: 'http://100.92.29.40',
              ),
            ],
            activeProfileId: 'demo_1',
            isLoaded: true,
          ),
        ),
      ),
      settingsProvider.overrideWith(
        () => SettingsNotifier(initialSettings: settings),
      ),
      octoSessionProvider.overrideWith(
        () => OctoSessionNotifier(
          initialState: overrideSession ?? _buildDemoSession(),
          autoConnect: false,
        ),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: goldenTheme,
      home: overrideHome ?? HomeShell(initialIndex: initialTab),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFontFamily('Roboto', [
      'test/assets/fonts/Roboto-Regular.ttf',
      'test/assets/fonts/Roboto-Medium.ttf',
      'test/assets/fonts/Roboto-Bold.ttf',
    ]);
    await _loadFontFamily('MaterialIcons', [
      'test/assets/fonts/MaterialIcons-Regular.otf',
    ]);
  });

  void setPixelView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Golden: dashboard_print', (tester) async {
    setPixelView(tester);
    await tester.pumpWidget(_wrapDemo(initialTab: 0));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/dashboard_print.png'),
    );
  });

  testWidgets('Golden: control', (tester) async {
    setPixelView(tester);
    final baseDemo = _buildDemoSession();
    final prepSession = baseDemo.copyWith(
      printer: baseDemo.printer.copyWith(
        stateText: 'Prête',
        flags: const PrinterFlags(operational: true, printing: false),
      ),
    );
    await tester.pumpWidget(
      _wrapDemo(initialTab: 0, overrideSession: prepSession),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/control.png'),
    );
  });

  testWidgets('Golden: files', (tester) async {
    setPixelView(tester);
    await tester.pumpWidget(_wrapDemo(initialTab: 1));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/files.png'),
    );
  });

  testWidgets('Golden: settings', (tester) async {
    setPixelView(tester);
    await tester.pumpWidget(_wrapDemo(overrideHome: const SettingsScreen()));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/settings.png'),
    );
  });
}
