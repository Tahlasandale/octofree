import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/widgets/common/confirm_dialog.dart';

class TerminalScreen extends ConsumerStatefulWidget {
  const TerminalScreen({super.key});

  @override
  ConsumerState<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends ConsumerState<TerminalScreen> {
  final TextEditingController _cmdController = TextEditingController();

  @override
  void dispose() {
    _cmdController.dispose();
    super.dispose();
  }

  Future<void> _sendCommand() async {
    final text = _cmdController.text.trim();
    if (text.isEmpty) return;
    _cmdController.clear();
    await ref.read(octoSessionProvider.notifier).sendGcode([text.toUpperCase()]);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(octoSessionProvider);
    final hideNoise = ref.watch(settingsProvider).hideTerminalNoise;
    final scheme = Theme.of(context).colorScheme;

    final visibleLines = hideNoise
        ? session.terminalLines.where((l) => !l.isTemperatureNoise).toList()
        : session.terminalLines;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              FilterChip(
                label: const Text('Masquer M105 / wait'),
                selected: hideNoise,
                onSelected: (v) => ref
                    .read(settingsProvider.notifier)
                    .setHideTerminalNoise(v),
              ),
              const Spacer(),
              if (session.systemCommands.isNotEmpty)
                PopupMenuButton<int>(
                  tooltip: 'Commandes système',
                  icon: const Icon(Icons.power_settings_new_rounded),
                  onSelected: (idx) async {
                    final cmd = session.systemCommands[idx];
                    final ok = await showSafetyConfirmDialog(
                      context,
                      title: 'Exécuter « ${cmd.name} » ?',
                      message:
                          cmd.confirm ?? 'Action système sur le serveur OctoPrint.',
                      confirmLabel: 'Exécuter',
                    );
                    if (ok) {
                      await ref
                          .read(octoSessionProvider.notifier)
                          .executeSystemCommand(cmd);
                    }
                  },
                  itemBuilder: (_) => [
                    for (var i = 0; i < session.systemCommands.length; i++)
                      PopupMenuItem(
                        value: i,
                        child: Text(session.systemCommands[i].name),
                      ),
                  ],
                ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(16),
            ),
            child: visibleLines.isEmpty
                ? Center(
                    child: Text(
                      'Aucune sortie terminal pour le moment.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    itemCount: visibleLines.length,
                    itemBuilder: (ctx, idx) {
                      final line = visibleLines[visibleLines.length - 1 - idx];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: SelectableText(
                          line.text,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                            color: line.isOutgoing
                                ? scheme.primary
                                : scheme.onSurface,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cmdController,
                  textCapitalization: TextCapitalization.characters,
                  onSubmitted: (_) => _sendCommand(),
                  decoration: const InputDecoration(
                    hintText: 'Envoyer un G-code (ex. M503, G28)…',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _sendCommand,
                icon: const Icon(Icons.send_rounded, size: 18),
                label: const Text('Envoyer'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
