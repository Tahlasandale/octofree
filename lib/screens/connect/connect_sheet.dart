import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/core/api/appkeys_service.dart';
import 'package:octofree/core/api/mdns_discovery_service.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/providers/app_providers.dart';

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

  Future<void> _pairWithAppKeys() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) return;

    setState(() {
      _isPairingAppKey = true;
      _cancelPairing = false;
      _statusMessage =
          'En attente d\'autorisation dans l\'interface web OctoPrint…';
    });

    try {
      final service = AppKeysService();
      final supported = await service.probe(
        url,
        allowSelfSignedCert: _allowSelfSigned,
      );
      if (!supported) {
        setState(() {
          _statusMessage =
              'Plugin Application Keys indisponible. Saisissez votre clé API manuellement.';
          _isPairingAppKey = false;
        });
        return;
      }

      final decisionUri = await service.requestKey(
        url,
        appName: 'OctoFree',
        allowSelfSignedCert: _allowSelfSigned,
      );
      final key = await service.pollForDecision(
        decisionUri,
        allowSelfSignedCert: _allowSelfSigned,
        isCancelled: () => _cancelPairing,
      );

      if (!mounted) return;
      _apiKeyController.text = key;
      setState(() {
        _statusMessage = 'Clé API récupérée automatiquement !';
        _isPairingAppKey = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Échec de l\'appairage : $e';
        _isPairingAppKey = false;
      });
    }
  }

  Future<void> _save() async {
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

    await ref.read(profilesProvider.notifier).addOrUpdateProfile(
          profile,
          apiKey: _apiKeyController.text.trim().isEmpty
              ? null
              : _apiKeyController.text.trim(),
          basicAuthPassword: _basicPassController.text.isEmpty
              ? null
              : _basicPassController.text,
        );

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  widget.existing == null
                      ? 'Ajouter une imprimante'
                      : 'Modifier l\'imprimante',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Spacer(),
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
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _apiKeyController,
                    decoration: InputDecoration(
                      labelText: widget.existing == null
                          ? 'Clé API OctoPrint'
                          : 'Clé API (laisser vide pour conserver)',
                      prefixIcon: const Icon(Icons.key_rounded),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _isPairingAppKey ? null : _pairWithAppKeys,
                  child: _isPairingAppKey
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Appairer'),
                ),
              ],
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusMessage!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
            ],
            const SizedBox(height: 10),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Options avancées (Plateau, Caméra, Auth)'),
              children: [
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
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Enregistrer et connecter'),
            ),
          ],
        ),
      ),
    );
  }
}
