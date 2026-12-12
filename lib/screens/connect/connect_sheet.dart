import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/core/api/appkeys_service.dart';
import 'package:octofree/core/api/mdns_discovery_service.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:url_launcher/url_launcher.dart';

class PrinterFormSheet extends ConsumerStatefulWidget {
  const PrinterFormSheet({super.key, this.existing});

  final PrinterProfile? existing;

  @override
  ConsumerState<PrinterFormSheet> createState() => _PrinterFormSheetState();
}

class _PrinterFormSheetState extends ConsumerState<PrinterFormSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _basicUserController;
  late final TextEditingController _basicPassController;
  late final TextEditingController _webcamUrlController;
  late final TextEditingController _bedWController;
  late final TextEditingController _bedDController;

  bool _allowSelfSigned = false;
  int _webcamRotation = 0;
  bool _flipH = false;
  bool _flipV = false;

  bool _isPairingAppKey = false;
  bool _cancelPairing = false;
  String? _statusMessage;
  bool _statusIsError = false;

  MdnsDiscoveryService? _mdns;
  StreamSubscription<List<DiscoveredOctoPrint>>? _mdnsSub;
  List<DiscoveredOctoPrint> _discovered = const [];
  bool _isScanning = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameController = TextEditingController(text: e?.name ?? 'Mon Imprimante 3D');
    _urlController = TextEditingController(text: e?.baseUrl ?? 'http://100.92.29.40');
    _apiKeyController = TextEditingController();
    _basicUserController = TextEditingController(text: e?.basicAuthUsername ?? '');
    _basicPassController = TextEditingController();
    _webcamUrlController =
        TextEditingController(text: e?.webcam.streamUrlOverride ?? '');
    _bedWController =
        TextEditingController(text: (e?.bedWidthMm ?? 220).toStringAsFixed(0));
    _bedDController =
        TextEditingController(text: (e?.bedDepthMm ?? 220).toStringAsFixed(0));
    _allowSelfSigned = e?.allowSelfSignedCert ?? false;
    _webcamRotation = e?.webcam.rotationDegrees ?? 0;
    _flipH = e?.webcam.flipHorizontal ?? false;
    _flipV = e?.webcam.flipVertical ?? false;

    if (e == null) {
      Future.microtask(() {
        if (mounted && !_isScanning) {
          _toggleMdnsScan();
        }
      });
    }
  }

  @override
  void dispose() {
    _cancelPairing = true;
    _mdnsSub?.cancel();
    _mdns?.dispose();
    _nameController.dispose();
    _urlController.dispose();
    _apiKeyController.dispose();
    _basicUserController.dispose();
    _basicPassController.dispose();
    _webcamUrlController.dispose();
    _bedWController.dispose();
    _bedDController.dispose();
    super.dispose();
  }

  String _normalizedUrl() {
    var trimmed = _urlController.text.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Future<void> _openWebUi() async {
    final url = _normalizedUrl();
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _toggleMdnsScan() {
    if (_isScanning) {
      _mdnsSub?.cancel();
      _mdns?.stop();
      setState(() => _isScanning = false);
      return;
    }
    _mdns ??= MdnsDiscoveryService();
    setState(() {
      _isScanning = true;
      _discovered = const [];
    });
    _mdnsSub = _mdns!.discover().listen(
      (list) {
        if (!mounted) return;
        setState(() => _discovered = list);
      },
      onError: (_) {
        if (!mounted) return;
        setState(() => _isScanning = false);
      },
    );
  }

  /// Appairage fluide façon OctoApp :
  /// 1. Envoie la demande Application Keys à OctoPrint
  /// 2. Ouvre automatiquement la Web UI pour que l'utilisateur clique sur « Autoriser »
  /// 3. Récupère la clé automatiquement, sauvegarde le profil et ferme la feuille.
  Future<void> _pairAutomaticallyAndConnect() async {
    final url = _normalizedUrl();
    if (url.isEmpty) return;

    setState(() {
      _isPairingAppKey = true;
      _cancelPairing = false;
      _statusIsError = false;
      _statusMessage = 'Connexion à OctoPrint…';
    });

    try {
      final service = AppKeysService();
      final supported = await service.probe(
        url,
        allowSelfSignedCert: _allowSelfSigned,
      );
      if (!supported) {
        if (!mounted) return;
        setState(() {
          _statusIsError = true;
          _statusMessage =
              'Application Keys non activé sur cet OctoPrint. Saisissez votre clé API ci-dessous.';
          _isPairingAppKey = false;
        });
        return;
      }

      final decisionUri = await service.requestKey(
        url,
        appName: 'OctoFree',
        allowSelfSignedCert: _allowSelfSigned,
      );

      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Validez « OctoFree » dans OctoPrint (ouverture du navigateur…) puis revenez ici.';
      });

      // Ouvre automatiquement l'interface web OctoPrint pour valider en 1 tap
      unawaited(_openWebUi());

      final key = await service.pollForDecision(
        decisionUri,
        allowSelfSignedCert: _allowSelfSigned,
        isCancelled: () => _cancelPairing,
      );

      if (!mounted) return;
      _apiKeyController.text = key;
      setState(() {
        _statusIsError = false;
        _statusMessage = 'Autorisé ! Connexion en cours…';
        _isPairingAppKey = false;
      });

      await _saveProfile(overrideApiKey: key);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Appairage interrompu : $e';
        _isPairingAppKey = false;
      });
    }
  }

  Future<void> _saveProfile({String? overrideApiKey}) async {
    final name = _nameController.text.trim();
    final url = _urlController.text.trim();
    if (name.isEmpty || url.isEmpty) return;

    final id = widget.existing?.id ??
        'printer_${DateTime.now().millisecondsSinceEpoch}';
    final profile = PrinterProfile(
      id: id,
      name: name,
      baseUrl: url,
      basicAuthUsername: _basicUserController.text.trim().isEmpty
          ? null
          : _basicUserController.text.trim(),
      allowSelfSignedCert: _allowSelfSigned,
      bedWidthMm: double.tryParse(_bedWController.text.trim()) ?? 220,
      bedDepthMm: double.tryParse(_bedDController.text.trim()) ?? 220,
      webcam: WebcamConfig(
        streamUrlOverride: _webcamUrlController.text.trim().isEmpty
            ? null
            : _webcamUrlController.text.trim(),
        rotationDegrees: _webcamRotation,
        flipHorizontal: _flipH,
        flipVertical: _flipV,
      ),
    );

    final keyToSave = overrideApiKey ?? _apiKeyController.text.trim();

    await ref.read(profilesProvider.notifier).addOrUpdateProfile(
          profile,
          apiKey: keyToSave.isEmpty ? null : keyToSave,
          basicAuthPassword: _basicPassController.text.isEmpty
              ? null
              : _basicPassController.text,
        );

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.existing == null
                        ? 'Connecter une imprimante'
                        : 'Modifier l\'imprimante',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                TextButton.icon(
                  onPressed: _toggleMdnsScan,
                  icon: Icon(_isScanning ? Icons.stop_rounded : Icons.radar_rounded),
                  label: Text(_isScanning ? 'Arrêter' : 'Scanner LAN'),
                ),
              ],
            ),
            if (_discovered.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in _discovered)
                    ActionChip(
                      avatar: const Icon(Icons.dns_rounded, size: 18),
                      label: Text('${d.name} (${d.host})'),
                      onPressed: () {
                        _nameController.text = d.name;
                        _urlController.text = d.url;
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Nom de l\'imprimante',
                prefixIcon: Icon(Icons.label_outline_rounded),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _urlController,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'URL OctoPrint (LAN, Tailscale, HTTPS)',
                hintText: 'http://100.92.29.40',
                prefixIcon: Icon(Icons.link_rounded),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _isPairingAppKey ? null : _pairAutomaticallyAndConnect,
              icon: _isPairingAppKey
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.bolt_rounded),
              label: Text(
                _isPairingAppKey
                    ? 'En attente de validation dans OctoPrint…'
                    : 'Connecter automatiquement (sans clé API)',
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 10),
              Card(
                color: _statusIsError
                    ? scheme.errorContainer
                    : scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _statusMessage!,
                        style: TextStyle(
                          color: _statusIsError
                              ? scheme.onErrorContainer
                              : scheme.onSecondaryContainer,
                        ),
                      ),
                      if (_isPairingAppKey) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            TextButton.icon(
                              onPressed: _openWebUi,
                              icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                              label: const Text('Rouvrir OctoPrint'),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: () {
                                _cancelPairing = true;
                                setState(() => _isPairingAppKey = false);
                              },
                              child: const Text('Annuler'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Clé API manuelle, Caméra, Plateau & Auth'),
              children: [
                TextField(
                  controller: _apiKeyController,
                  decoration: InputDecoration(
                    labelText: widget.existing == null
                        ? 'Clé API OctoPrint (optionnel si appairé)'
                        : 'Clé API (laisser vide pour conserver)',
                    prefixIcon: const Icon(Icons.key_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _bedWController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Largeur plateau (mm)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _bedDController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Profondeur plateau (mm)',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _webcamUrlController,
                  decoration: const InputDecoration(
                    labelText: 'URL Caméra MJPEG personnalisée (optionnel)',
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('Rotation caméra :'),
                    const Spacer(),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('0°')),
                        ButtonSegment(value: 90, label: Text('90°')),
                        ButtonSegment(value: 180, label: Text('180°')),
                        ButtonSegment(value: 270, label: Text('270°')),
                      ],
                      selected: {_webcamRotation},
                      onSelectionChanged: (s) =>
                          setState(() => _webcamRotation = s.first),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Miroir horizontal'),
                  value: _flipH,
                  onChanged: (v) => setState(() => _flipH = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Miroir vertical'),
                  value: _flipV,
                  onChanged: (v) => setState(() => _flipV = v),
                ),
                TextField(
                  controller: _basicUserController,
                  decoration: const InputDecoration(
                    labelText: 'Utilisateur Basic Auth (optionnel)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _basicPassController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Mot de passe Basic Auth (optionnel)',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Accepter les certificats HTTPS auto-signés'),
                  value: _allowSelfSigned,
                  onChanged: (v) => setState(() => _allowSelfSigned = v),
                ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _isPairingAppKey ? null : () => _saveProfile(),
              icon: const Icon(Icons.save_outlined),
              label: const Text('Enregistrer manuellement'),
            ),
          ],
        ),
      ),
    );
  }
}
