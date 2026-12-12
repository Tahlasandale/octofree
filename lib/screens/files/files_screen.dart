import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/core/gcode/gcode_layer_index.dart';
import 'package:octofree/core/gcode/gcode_layer_painter.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/theme/app_theme.dart';
import 'package:octofree/widgets/common/confirm_dialog.dart';

enum _FileSortMode { dateDesc, nameAsc, sizeDesc }

class FilesScreen extends ConsumerStatefulWidget {
  const FilesScreen({super.key});

  @override
  ConsumerState<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends ConsumerState<FilesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _FileSortMode _sortMode = _FileSortMode.dateDesc;
  bool _isUploading = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<OctoFile> _flattenFiles(List<OctoFile> roots) {
    final result = <OctoFile>[];
    void walk(List<OctoFile> list) {
      for (final f in list) {
        if (f.isFolder) {
          walk(f.children);
        } else {
          result.add(f);
        }
      }
    }

    walk(roots);
    return result;
  }

  Future<void> _pickAndUpload() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gcode', 'gco', 'g'],
    );
    if (picked.isEmpty) return;
    final file = picked.first;
    if (file.path == null) return;

    setState(() => _isUploading = true);
    try {
      await ref
          .read(octoSessionProvider.notifier)
          .uploadGcodeFile(file.path!, file.name);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fichier « ${file.name} » envoyé.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _openGcodePreview(OctoFile file) async {
    final profile = ref.read(profilesProvider).activeProfile;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _FileGcodePreviewSheet(
        file: file,
        bedWidthMm: profile?.bedWidthMm ?? 220,
        bedDepthMm: profile?.bedDepthMm ?? 220,
        bedOriginCenter: profile?.bedOriginCenter ?? false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(octoSessionProvider);
    final notifier = ref.read(octoSessionProvider.notifier);
    final allFiles = _flattenFiles(session.files);

    final filtered = allFiles.where((f) {
      if (_query.isEmpty) return true;
      return f.name.toLowerCase().contains(_query.toLowerCase()) ||
          f.path.toLowerCase().contains(_query.toLowerCase());
    }).toList();

    filtered.sort((a, b) {
      switch (_sortMode) {
        case _FileSortMode.dateDesc:
          return (b.dateEpochSeconds ?? 0).compareTo(a.dateEpochSeconds ?? 0);
        case _FileSortMode.nameAsc:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case _FileSortMode.sizeDesc:
          return (b.size ?? 0).compareTo(a.size ?? 0);
      }
    });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Rechercher un fichier G-code…',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<_FileSortMode>(
                tooltip: 'Trier',
                initialValue: _sortMode,
                onSelected: (m) => setState(() => _sortMode = m),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _FileSortMode.dateDesc,
                    child: Text('Plus récents'),
                  ),
                  PopupMenuItem(
                    value: _FileSortMode.nameAsc,
                    child: Text('Nom (A → Z)'),
                  ),
                  PopupMenuItem(
                    value: _FileSortMode.sizeDesc,
                    child: Text('Taille décroissante'),
                  ),
                ],
                icon: const Icon(Icons.sort_rounded),
              ),
              IconButton.filledTonal(
                tooltip: 'Envoyer un G-code',
                onPressed: _isUploading ? null : _pickAndUpload,
                icon: _isUploading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: notifier.refreshFiles,
            child: session.isLoadingFiles && filtered.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 80),
                          Center(child: Text('Aucun fichier G-code trouvé.')),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final file = filtered[i];
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                child: Icon(
                                  file.origin == 'sdcard'
                                      ? Icons.sd_card_outlined
                                      : Icons.description_outlined,
                                ),
                              ),
                              title: Text(
                                file.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${formatBytesFr(file.size)} • Est. ${formatDurationFr(file.estimatedPrintTimeSeconds?.round())}',
                                style: AppTheme.tabularStyle,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Aperçu couches',
                                    onPressed: () => _openGcodePreview(file),
                                    icon: const Icon(Icons.layers_outlined),
                                  ),
                                  IconButton.filledTonal(
                                    tooltip: 'Imprimer',
                                    onPressed: () => notifier
                                        .selectAndPrintFile(file, print: true),
                                    icon: const Icon(Icons.play_arrow_rounded),
                                  ),
                                  IconButton(
                                    tooltip: 'Supprimer',
                                    onPressed: () async {
                                      final ok = await showSafetyConfirmDialog(
                                        context,
                                        title: 'Supprimer ce fichier ?',
                                        message:
                                            '« ${file.name} » sera définitivement supprimé d\'OctoPrint.',
                                        confirmLabel: 'Supprimer',
                                      );
                                      if (ok) {
                                        await notifier.deleteFile(file);
                                      }
                                    },
                                    icon: const Icon(Icons.delete_outline_rounded),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}

class _FileGcodePreviewSheet extends ConsumerStatefulWidget {
  const _FileGcodePreviewSheet({
    required this.file,
    required this.bedWidthMm,
    required this.bedDepthMm,
    required this.bedOriginCenter,
  });

  final OctoFile file;
  final double bedWidthMm;
  final double bedDepthMm;
  final bool bedOriginCenter;

  @override
  ConsumerState<_FileGcodePreviewSheet> createState() =>
      _FileGcodePreviewSheetState();
}

class _FileGcodePreviewSheetState
    extends ConsumerState<_FileGcodePreviewSheet> {
  GcodeLayerIndex? _index;
  bool _loading = true;
  int _selectedLayer = 1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final idx = await ref
          .read(octoSessionProvider.notifier)
          .loadGcodePreviewForFile(widget.file);
      if (!mounted) return;
      setState(() {
        _index = idx;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final idx = _index;
    final layer = idx?.layerForNumber(_selectedLayer);
    final prev =
        _selectedLayer > 1 ? idx?.layerForNumber(_selectedLayer - 1) : null;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (idx != null && idx.isNotEmpty)
                Chip(
                  label: Text(
                    'Couche $_selectedLayer / ${idx.totalLayers}',
                    style: AppTheme.tabularStyle,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 280,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(child: Text('Erreur : $_error'))
                        : (idx == null || idx.isEmpty)
                            ? const Center(
                                child: Text('Aucune couche extrudée détectée.'),
                              )
                            : CustomPaint(
                                painter: GcodeLayerPainter(
                                  currentLayer: layer,
                                  previousLayer: prev,
                                  currentFilePos: null,
                                  bedWidthMm: widget.bedWidthMm,
                                  bedDepthMm: widget.bedDepthMm,
                                  bedOriginCenter: widget.bedOriginCenter,
                                  printedColor: scheme.primary,
                                  remainingColor: scheme.outlineVariant,
                                  previousLayerColor: scheme.onSurfaceVariant
                                      .withValues(alpha: 0.2),
                                  bedGridColor: scheme.outlineVariant
                                      .withValues(alpha: 0.4),
                                  nozzleColor: scheme.error,
                                  boundsMinX: idx.minX,
                                  boundsMaxX: idx.maxX,
                                  boundsMinY: idx.minY,
                                  boundsMaxY: idx.maxY,
                                ),
                              ),
              ),
            ),
          ),
          if (idx != null && idx.totalLayers > 1) ...[
            const SizedBox(height: 8),
            Slider(
              value: _selectedLayer.toDouble(),
              min: 1,
              max: idx.totalLayers.toDouble(),
              divisions: idx.totalLayers - 1,
              onChanged: (v) => setState(() => _selectedLayer = v.round()),
            ),
          ],
        ],
      ),
    );
  }
}
