import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/screens/connect/connect_sheet.dart';
import 'package:octofree/screens/control/control_screen.dart';
import 'package:octofree/screens/dashboard/dashboard_screen.dart';
import 'package:octofree/screens/files/files_screen.dart';
import 'package:octofree/screens/settings/settings_screen.dart';
import 'package:octofree/screens/terminal/terminal_screen.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    setState(() => _currentIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  Color _statusDotColor(ConnectionPhase phase, ColorScheme scheme) {
    switch (phase) {
      case ConnectionPhase.connected:
        return Colors.green;
      case ConnectionPhase.connecting:
      case ConnectionPhase.reconnecting:
        return Colors.orange;
      case ConnectionPhase.error:
        return scheme.error;
      case ConnectionPhase.disconnected:
        return scheme.outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final profilesState = ref.watch(profilesProvider);
    final activeProfile = profilesState.activeProfile;
    final session = ref.watch(octoSessionProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            if (profilesState.profiles.isEmpty) {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => const PrinterFormSheet(),
              );
              return;
            }
            showModalBottomSheet<void>(
              context: context,
              useSafeArea: true,
              builder: (ctx) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final p in profilesState.profiles)
                      ListTile(
                        leading: Icon(
                          p.id == activeProfile?.id
                              ? Icons.check_circle_rounded
                              : Icons.print_outlined,
                          color: scheme.primary,
                        ),
                        title: Text(p.name),
                        subtitle: Text(p.baseUrl),
                        onTap: () {
                          ref
                              .read(profilesProvider.notifier)
                              .selectProfile(p.id);
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ListTile(
                      leading: const Icon(Icons.add_rounded),
                      title: const Text('Ajouter une imprimante'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          builder: (_) => const PrinterFormSheet(),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _statusDotColor(
                      session.printer.connectionPhase,
                      scheme,
                    ),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    activeProfile?.name ?? 'OctoFree',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_drop_down_rounded),
              ],
            ),
          ),
        ),
        actions: [
          if (activeProfile != null)
            IconButton(
              tooltip: 'Reconnecter',
              onPressed: () => ref
                  .read(octoSessionProvider.notifier)
                  .connectToProfile(activeProfile),
              icon: const Icon(Icons.refresh_rounded),
            ),
          IconButton(
            tooltip: 'Paramètres',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          if (activeProfile != null &&
              session.printer.connectionPhase != ConnectionPhase.connected)
            MaterialBanner(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              content: Text(
                session.printer.connectionPhase == ConnectionPhase.reconnecting
                    ? 'Reconnexion au serveur OctoPrint…'
                    : (session.printer.errorMessage ??
                        'Hors ligne — données temps réel indisponibles'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => PrinterFormSheet(existing: activeProfile),
                  ),
                  child: const Text('Configurer'),
                ),
                TextButton(
                  onPressed: () => ref
                      .read(octoSessionProvider.notifier)
                      .connectToProfile(activeProfile),
                  child: const Text('Réessayer'),
                ),
              ],
            ),
          Expanded(
            child: activeProfile == null && profilesState.isLoaded
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.print_rounded,
                            size: 64,
                            color: scheme.primary,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Bienvenue sur OctoFree',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Ajoutez votre serveur OctoPrint (réseau local ou Tailscale) pour piloter votre imprimante 3D.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (_) => const PrinterFormSheet(),
                            ),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Connecter une imprimante'),
                          ),
                        ],
                      ),
                    ),
                  )
                : PageView(
                    controller: _pageController,
                    onPageChanged: (idx) => setState(() => _currentIndex = idx),
                    children: const [
                      DashboardScreen(),
                      ControlScreen(),
                      FilesScreen(),
                      TerminalScreen(),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _goToPage,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Tableau de bord',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: 'Contrôle',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder_rounded),
            label: 'Fichiers',
          ),
          NavigationDestination(
            icon: Icon(Icons.terminal_outlined),
            selectedIcon: Icon(Icons.terminal_rounded),
            label: 'Terminal',
          ),
        ],
      ),
    );
  }
}
