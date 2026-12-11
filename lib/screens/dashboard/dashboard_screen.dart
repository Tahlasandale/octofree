import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/widgets/dashboard/dashboard_widgets.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  Widget _buildWidget(DashboardWidgetConfig cfg) {
    switch (cfg.type) {
      case DashboardWidgetType.webcam:
        return WebcamDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.gcodePreview:
        return GcodePreviewDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.jobStatus:
        return JobStatusDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.temperatures:
        return TemperaturesDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.liveTuning:
        return LiveTuningDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.jogControl:
        return JogControlDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.extruderControl:
        return ExtruderControlDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.preheatPresets:
        return PreheatPresetsDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.macros:
        return MacrosDashboardCard(compact: cfg.compact);
      case DashboardWidgetType.printerConnection:
        return PrinterConnectionDashboardCard(compact: cfg.compact);
    }
  }

  Future<void> _openLayoutEditor(
    BuildContext context,
    WidgetRef ref,
    bool editingPrintMode,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _DashboardLayoutEditorSheet(
        initialEditPrintMode: editingPrintMode,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final session = ref.watch(octoSessionProvider);
    final layout = settings.effectiveDashboardLayout;
    final isPrintMode = session.isPrintWorkspaceActive(layout.autoSwitchWorkspace);
    final widgets = isPrintMode ? layout.printWidgets : layout.prepareWidgets;
    final visibleWidgets = widgets.where((w) => w.visible).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(
                    value: false,
                    icon: Icon(Icons.build_circle_outlined, size: 18),
                    label: Text('Préparation'),
                  ),
                  ButtonSegment<bool>(
                    value: true,
                    icon: Icon(Icons.print_outlined, size: 18),
                    label: Text('Impression'),
                  ),
                ],
                selected: {isPrintMode},
                onSelectionChanged: (selection) {
                  final target = selection.first;
                  ref
                      .read(octoSessionProvider.notifier)
                      .setManualWorkspaceMode(target);
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Personnaliser les widgets',
              onPressed: () => _openLayoutEditor(context, ref, isPrintMode),
              icon: const Icon(Icons.dashboard_customize_outlined),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (visibleWidgets.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Text('Aucun widget visible pour cet espace.'),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () =>
                        _openLayoutEditor(context, ref, isPrintMode),
                    child: const Text('Configurer les widgets'),
                  ),
                ],
              ),
            ),
          )
        else
          for (var i = 0; i < visibleWidgets.length; i++) ...[
            _buildWidget(visibleWidgets[i]),
            if (i < visibleWidgets.length - 1) const SizedBox(height: 12),
          ],
      ],
    );
  }
}

class _DashboardLayoutEditorSheet extends ConsumerStatefulWidget {
  const _DashboardLayoutEditorSheet({required this.initialEditPrintMode});

  final bool initialEditPrintMode;

  @override
  ConsumerState<_DashboardLayoutEditorSheet> createState() =>
      _DashboardLayoutEditorSheetState();
}

class _DashboardLayoutEditorSheetState
    extends ConsumerState<_DashboardLayoutEditorSheet> {
  late bool _editPrintMode;

  @override
  void initState() {
    super.initState();
    _editPrintMode = widget.initialEditPrintMode;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final layout = settings.effectiveDashboardLayout;
    final list =
        _editPrintMode ? [...layout.printWidgets] : [...layout.prepareWidgets];

    void saveList(List<DashboardWidgetConfig> nextList) {
      final updated = _editPrintMode
          ? layout.copyWith(printWidgets: nextList)
          : layout.copyWith(prepareWidgets: nextList);
      ref.read(settingsProvider.notifier).setDashboardLayout(updated);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'Widgets du Tableau de bord',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Spacer(),
              TextButton(
                onPressed: () => ref
                    .read(settingsProvider.notifier)
                    .setDashboardLayout(DashboardLayout.defaults()),
                child: const Text('Réinitialiser'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Basculement automatique'),
            subtitle: const Text(
              'Passe automatiquement en mode Impression dès qu\'un print démarre',
            ),
            value: layout.autoSwitchWorkspace,
            onChanged: (v) {
              ref
                  .read(settingsProvider.notifier)
                  .setDashboardLayout(layout.copyWith(autoSwitchWorkspace: v));
            },
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment<bool>(value: false, label: Text('Mode Préparation')),
              ButtonSegment<bool>(value: true, label: Text('Mode Impression')),
            ],
            selected: {_editPrintMode},
            onSelectionChanged: (s) => setState(() => _editPrintMode = s.first),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ReorderableListView.builder(
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              itemCount: list.length,
              onReorderItem: (oldIndex, newIndex) {
                final item = list.removeAt(oldIndex);
                list.insert(newIndex, item);
                saveList(list);
              },
              itemBuilder: (ctx, i) {
                final cfg = list[i];
                return ReorderableDelayedDragStartListener(
                  key: ValueKey(cfg.type.id),
                  index: i,
                  child: ListTile(
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: const Icon(Icons.drag_handle_rounded),
                    ),
                    title: Text(cfg.type.labelFr),
                    subtitle: Text(
                      cfg.compact
                          ? 'Compact • Appui long pour déplacer'
                          : 'Complet • Appui long pour déplacer',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Basculer compact / complet',
                          onPressed: () {
                            list[i] = cfg.copyWith(compact: !cfg.compact);
                            saveList(list);
                          },
                          icon: Icon(
                            cfg.compact
                                ? Icons.unfold_more_rounded
                                : Icons.unfold_less_rounded,
                          ),
                        ),
                        Switch(
                          value: cfg.visible,
                          onChanged: (v) {
                            list[i] = cfg.copyWith(visible: v);
                            saveList(list);
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
