import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/core/api/octoprint_rest_client.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/screens/connect/connect_sheet.dart';
import 'package:octofree/widgets/common/confirm_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final profilesState = ref.watch(profilesProvider);
    final profilesNotifier = ref.read(profilesProvider.notifier);
    final notifs = settings.notifications;

    return Scaffold(
      appBar: AppBar(title: const Text('Paramètres')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _SettingsHeader('Imprimantes OctoPrint'),
          Card(
            child: Column(
              children: [
                for (final p in profilesState.profiles)
                  ListTile(
                    leading: Icon(
                      p.id == profilesState.activeProfileId
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(p.name),
                    subtitle: Text(p.baseUrl),
                    onTap: () => profilesNotifier.selectProfile(p.id),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Modifier',
                          onPressed: () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            builder: (_) => PrinterFormSheet(existing: p),
                          ),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Supprimer',
                          onPressed: () async {
                            final ok = await showSafetyConfirmDialog(
                              context,
                              title: 'Supprimer « ${p.name} » ?',
                              message:
                                  'Le profil et sa clé API stockée localement seront supprimés.',
                              confirmLabel: 'Supprimer',
                            );
                            if (ok) {
                              await profilesNotifier.deleteProfile(p.id);
                            }
                          },
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      ],
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.add_circle_outline_rounded),
                  title: const Text('Ajouter une imprimante'),
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => const PrinterFormSheet(),
                  ),
                ),
                if (profilesState.activeProfile != null)
                  ListTile(
                    leading: Icon(
                      Icons.open_in_browser_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: const Text('Ouvrir la Web UI'),
                    subtitle: Text(
                      profilesState.activeProfile!.normalizedBaseUrl,
                    ),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () async {
                      final uri = Uri.tryParse(
                        profilesState.activeProfile!.normalizedBaseUrl,
                      );
                      if (uri != null) {
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                  ),
                if (profilesState.activeProfile != null)
                  ListTile(
                    leading: Icon(
                      Icons.power_settings_new_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      'Éteindre le serveur (Shutdown)',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    subtitle: const Text(
                      'Confirmation par mot de passe OctoPrint requise',
                    ),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => _ShutdownServerDialog(
                        defaultUsername:
                            ref.read(octoSessionProvider).connectedUsername ??
                                '',
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SettingsHeader('Apparence (Material 3 / Pixel)'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: Icon(Icons.brightness_auto_rounded, size: 18),
                        label: Text('Système'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(Icons.light_mode_rounded, size: 18),
                        label: Text('Clair'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(Icons.dark_mode_rounded, size: 18),
                        label: Text('Sombre'),
                      ),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (s) =>
                        settingsNotifier.setThemeMode(s.first),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Couleurs dynamiques (Material You)'),
                    subtitle: const Text(
                      'Adapte les couleurs à votre fond d\'écran Pixel (Android 12+)',
                    ),
                    value: settings.useDynamicColor,
                    onChanged: settingsNotifier.setUseDynamicColor,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Couleur d\'accent de secours',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in AccentSeedPreset.values)
                        ChoiceChip(
                          avatar: CircleAvatar(
                            backgroundColor: preset.color,
                            radius: 8,
                          ),
                          label: Text(preset.labelFr),
                          selected: settings.accentSeed == preset,
                          onSelected: (_) =>
                              settingsNotifier.setAccentSeed(preset),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _SettingsHeader('Notifications d\'impression (Sans plugin)'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Activer les notifications'),
                  value: notifs.enabled,
                  onChanged: (v) => settingsNotifier
                      .setNotifications(notifs.copyWith(enabled: v)),
                ),
                SwitchListTile(
                  title: const Text('Barre de progression persistante'),
                  subtitle: const Text(
                    'Affiche %, couche, ETA et températures dans la zone de notifications',
                  ),
                  value: notifs.persistentProgressBar,
                  onChanged: notifs.enabled
                      ? (v) => settingsNotifier.setNotifications(
                            notifs.copyWith(persistentProgressBar: v),
                          )
                      : null,
                ),
                SwitchListTile(
                  title: const Text('Alerte objectifs de chauffe atteints'),
                  subtitle: const Text(
                    'Notifie dès que la buse et le plateau atteignent leur consigne',
                  ),
                  value: notifs.notifyHeatingReached,
                  onChanged: notifs.enabled
                      ? (v) => settingsNotifier.setNotifications(
                            notifs.copyWith(notifyHeatingReached: v),
                          )
                      : null,
                ),
                SwitchListTile(
                  title: const Text('Alerte fin de la 1re couche'),
                  value: notifs.notifyLayer1,
                  onChanged: notifs.enabled
                      ? (v) => settingsNotifier.setNotifications(
                            notifs.copyWith(notifyLayer1: v),
                          )
                      : null,
                ),
                SwitchListTile(
                  title: const Text('Alerte fin de la 3e couche'),
                  value: notifs.notifyLayer3,
                  onChanged: notifs.enabled
                      ? (v) => settingsNotifier.setNotifications(
                            notifs.copyWith(notifyLayer3: v),
                          )
                      : null,
                ),
                SwitchListTile(
                  title: const Text('Alerte fin d\'impression (avec snapshot)'),
                  value: notifs.notifyPrintDone,
                  onChanged: notifs.enabled
                      ? (v) => settingsNotifier.setNotifications(
                            notifs.copyWith(notifyPrintDone: v),
                          )
                      : null,
                ),
                SwitchListTile(
                  title: const Text('Alerte pause ou erreur'),
                  value: notifs.notifyPauseOrError,
                  onChanged: notifs.enabled
                      ? (v) => settingsNotifier.setNotifications(
                            notifs.copyWith(notifyPauseOrError: v),
                          )
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SettingsHeader('Firmware Marlin'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pas du Babystepping Z (M290)',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<double>(
                    segments: const [
                      ButtonSegment(value: 0.01, label: Text('0.01')),
                      ButtonSegment(value: 0.02, label: Text('0.02')),
                      ButtonSegment(value: 0.05, label: Text('0.05')),
                      ButtonSegment(value: 0.10, label: Text('0.10')),
                    ],
                    selected: {settings.babystepStepMm},
                    onSelectionChanged: (s) =>
                        settingsNotifier.setBabystepStepMm(s.first),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _ShutdownServerDialog extends ConsumerStatefulWidget {
  const _ShutdownServerDialog({required this.defaultUsername});

  final String defaultUsername;

  @override
  ConsumerState<_ShutdownServerDialog> createState() =>
      _ShutdownServerDialogState();
}

class _ShutdownServerDialogState
    extends ConsumerState<_ShutdownServerDialog> {
  late final TextEditingController _userController;
  final TextEditingController _passController = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _userController = TextEditingController(text: widget.defaultUsername);
  }

  @override
  void dispose() {
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final user = _userController.text.trim();
    final pass = _passController.text;
    if (user.isEmpty || pass.isEmpty) {
      setState(() {
        _error = 'Renseignez votre identifiant et mot de passe OctoPrint.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await ref
          .read(octoSessionProvider.notifier)
          .shutdownServerWithPassword(username: user, password: pass);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Commande d\'extinction envoyée au serveur OctoPrint.'),
        ),
      );
    } on OctoPrintApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.isAuthError
            ? 'Identifiant ou mot de passe OctoPrint incorrect (ou droit SYSTEM manquant).'
            : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.power_settings_new_rounded, color: scheme.error),
      title: const Text('Éteindre le serveur OctoPrint ?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Le Raspberry Pi / serveur hôte va s\'éteindre immédiatement. Confirmez avec votre mot de passe OctoPrint.',
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _userController,
            enabled: !_submitting,
            decoration: const InputDecoration(
              labelText: 'Utilisateur OctoPrint',
              prefixIcon: Icon(Icons.person_outline_rounded),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _passController,
            enabled: !_submitting,
            obscureText: _obscure,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Mot de passe OctoPrint',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              isDense: true,
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Éteindre'),
        ),
      ],
    );
  }
}
