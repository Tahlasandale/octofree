import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/theme/app_theme.dart';
import 'package:octofree/widgets/common/confirm_dialog.dart';
import 'package:octofree/widgets/dashboard/dashboard_widgets.dart';

class ControlScreen extends ConsumerStatefulWidget {
  const ControlScreen({super.key});

  @override
  ConsumerState<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends ConsumerState<ControlScreen> {
  double _jogStepMm = 10.0;
  double _extrudeMm = 10.0;

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(octoSessionProvider.notifier);
    final presets = ref.watch(settingsProvider).temperaturePresets;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.open_with_rounded, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Déplacements X / Y / Z',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.errorContainer,
                        foregroundColor: scheme.onErrorContainer,
                      ),
                      onPressed: () async {
                        final ok = await showSafetyConfirmDialog(
                          context,
                          title: 'Arrêt d\'urgence (M112) ?',
                          message:
                              'Coupe immédiatement les moteurs et les chauffes de l\'imprimante. Un redémarrage firmware sera requis.',
                          confirmLabel: 'ARRÊT M112',
                        );
                        if (ok) {
                          await notifier.emergencyStop();
                        }
                      },
                      icon: const Icon(Icons.emergency_rounded, size: 18),
                      label: const Text('M112'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SegmentedButton<double>(
                  segments: const [
                    ButtonSegment(value: 0.1, label: Text('0.1')),
                    ButtonSegment(value: 1.0, label: Text('1')),
                    ButtonSegment(value: 10.0, label: Text('10')),
                    ButtonSegment(value: 100.0, label: Text('100')),
                  ],
                  selected: {_jogStepMm},
                  onSelectionChanged: (s) => setState(() => _jogStepMm = s.first),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // Pad X / Y
                    Column(
                      children: [
                        IconButton.filledTonal(
                          tooltip: 'Y+',
                          onPressed: () => notifier.jog(y: _jogStepMm),
                          icon: const Icon(Icons.keyboard_arrow_up_rounded),
                        ),
                        Row(
                          children: [
                            IconButton.filledTonal(
                              tooltip: 'X-',
                              onPressed: () => notifier.jog(x: -_jogStepMm),
                              icon: const Icon(Icons.keyboard_arrow_left_rounded),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              tooltip: 'Home XY',
                              onPressed: () => notifier.home(['x', 'y']),
                              icon: const Icon(Icons.home_rounded),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              tooltip: 'X+',
                              onPressed: () => notifier.jog(x: _jogStepMm),
                              icon: const Icon(Icons.keyboard_arrow_right_rounded),
                            ),
                          ],
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Y-',
                          onPressed: () => notifier.jog(y: -_jogStepMm),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                      ],
                    ),
                    // Colonne Z
                    Column(
                      children: [
                        IconButton.filledTonal(
                          tooltip: 'Z+',
                          onPressed: () => notifier.jog(z: _jogStepMm),
                          icon: const Icon(Icons.arrow_upward_rounded),
                        ),
                        const SizedBox(height: 8),
                        IconButton.filled(
                          tooltip: 'Home Z',
                          onPressed: () => notifier.home(['z']),
                          icon: const Text(
                            'Z',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(height: 8),
                        IconButton.filledTonal(
                          tooltip: 'Z-',
                          onPressed: () => notifier.jog(z: -_jogStepMm),
                          icon: const Icon(Icons.arrow_downward_rounded),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => notifier.home(['x', 'y', 'z']),
                      icon: const Icon(Icons.home_outlined, size: 18),
                      label: const Text('Origine XYZ'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => notifier.sendGcode(['M84']),
                      icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                      label: const Text('Couper moteurs (M84)'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cable_rounded, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Extrudeur & Filament',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<double>(
                  segments: const [
                    ButtonSegment(value: 5.0, label: Text('5 mm')),
                    ButtonSegment(value: 10.0, label: Text('10 mm')),
                    ButtonSegment(value: 25.0, label: Text('25 mm')),
                    ButtonSegment(value: 50.0, label: Text('50 mm')),
                  ],
                  selected: {_extrudeMm},
                  onSelectionChanged: (s) => setState(() => _extrudeMm = s.first),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => notifier.extrude(-_extrudeMm),
                        icon: const Icon(Icons.arrow_upward_rounded),
                        label: const Text('Rétracter'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => notifier.extrude(_extrudeMm),
                        icon: const Icon(Icons.arrow_downward_rounded),
                        label: const Text('Extruder'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.local_fire_department_rounded, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Presets de Préchauffage',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in presets)
                      FilledButton.tonal(
                        onPressed: () {
                          notifier.setToolTarget(p.nozzle);
                          notifier.setBedTarget(p.bed);
                        },
                        child: Text(
                          '${p.name} • ${p.nozzle.toInt()}°/${p.bed.toInt()}°',
                          style: AppTheme.tabularStyle,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const LiveTuningDashboardCard(),
        const SizedBox(height: 12),
        const MacrosDashboardCard(),
      ],
    );
  }
}
