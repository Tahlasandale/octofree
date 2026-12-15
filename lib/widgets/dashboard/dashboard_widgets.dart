import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octofree/core/api/octoprint_rest_client.dart';
import 'package:octofree/core/gcode/gcode_3d_painter.dart';
import 'package:octofree/core/gcode/gcode_layer_index.dart';
import 'package:octofree/core/gcode/gcode_layer_painter.dart';
import 'package:octofree/core/models/models.dart';
import 'package:octofree/providers/app_providers.dart';
import 'package:octofree/screens/timelapse/timelapse_player_screen.dart';
import 'package:octofree/theme/app_theme.dart';
import 'package:octofree/widgets/common/confirm_dialog.dart';
import 'package:octofree/widgets/webcam/mjpeg_viewer.dart';
import 'package:url_launcher/url_launcher.dart';

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class WebcamDashboardCard extends ConsumerWidget {
  const WebcamDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(octoSessionProvider);
    final profile = ref.watch(profilesProvider).activeProfile;
    final webcamCfg = profile?.webcam ?? const WebcamConfig();

    return _SectionCard(
      title: 'Caméra Live',
      icon: Icons.videocam_rounded,
      child: MjpegViewer(
        streamUrl: session.printer.webcamStreamUrl,
        snapshotUrl: session.printer.webcamSnapshotUrl,
        headers: session.authHeaders,
        allowSelfSignedCert: profile?.allowSelfSignedCert ?? false,
        webcamConfig: webcamCfg,
        aspectRatio: compact ? 21 / 9 : 16 / 9,
      ),
    );
  }
}

class GcodePreviewDashboardCard extends ConsumerWidget {
  const GcodePreviewDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(octoSessionProvider);
    final profile = ref.watch(profilesProvider).activeProfile;
    final scheme = Theme.of(context).colorScheme;
    final index = session.gcodeIndex;
    final liveLayer = session.currentLiveLayer;
    final displayedLayerNum = session.inspectedLayer ?? liveLayer ?? 1;

    final currentLayer = index?.layerForNumber(displayedLayerNum);
    final previousLayer = displayedLayerNum > 1
        ? index?.layerForNumber(displayedLayerNum - 1)
        : null;
    final isFollowingLive = session.inspectedLayer == null;

    return _SectionCard(
      title: 'Aperçu G-code',
      icon: Icons.layers_rounded,
      trailing: index != null && index.isNotEmpty
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isFollowingLive)
                  TextButton(
                    onPressed: () => ref
                        .read(octoSessionProvider.notifier)
                        .setInspectedLayer(null),
                    child: const Text('Direct'),
                  ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    'Couche $displayedLayerNum / ${index.totalLayers}',
                    style: AppTheme.tabularStyle,
                  ),
                ),
              ],
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: compact ? 150 : 220,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ColoredBox(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                child: session.isLoadingGcode
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(strokeWidth: 2.5),
                            SizedBox(height: 8),
                            Text('Analyse des couches G-code…'),
                          ],
                        ),
                      )
                    : (index == null || index.isEmpty)
                        ? Center(
                            child: Text(
                              'Lancez ou sélectionnez un G-code pour afficher les couches.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          )
                        : CustomPaint(
                            painter: GcodeLayerPainter(
                              currentLayer: currentLayer,
                              previousLayer: previousLayer,
                              currentFilePos: isFollowingLive
                                  ? session.printer.job.filePos
                                  : null,
                              bedWidthMm: profile?.bedWidthMm ?? 220,
                              bedDepthMm: profile?.bedDepthMm ?? 220,
                              bedOriginCenter:
                                  profile?.bedOriginCenter ?? false,
                              printedColor: scheme.primary,
                              remainingColor: scheme.outlineVariant,
                              previousLayerColor:
                                  scheme.onSurfaceVariant.withValues(alpha: 0.2),
                              bedGridColor:
                                  scheme.outlineVariant.withValues(alpha: 0.4),
                              nozzleColor: scheme.error,
                              boundsMinX: index.minX,
                              boundsMaxX: index.maxX,
                              boundsMinY: index.minY,
                              boundsMaxY: index.maxY,
                            ),
                            child: const SizedBox.expand(),
                          ),
              ),
            ),
          ),
          if (index != null && index.totalLayers > 1) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  'Z: ${currentLayer?.zHeight.toStringAsFixed(2) ?? "--"} mm',
                  style: Theme.of(context)
                      .textTheme
                      .labelMedium
                      ?.merge(AppTheme.tabularStyle),
                ),
                Expanded(
                  child: Slider(
                    value: displayedLayerNum
                        .clamp(1, index.totalLayers)
                        .toDouble(),
                    min: 1,
                    max: index.totalLayers.toDouble(),
                    divisions: index.totalLayers - 1,
                    onChanged: (v) {
                      ref
                          .read(octoSessionProvider.notifier)
                          .setInspectedLayer(v.round());
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Scale recognizer prioritaire : gagne la Gesture Arena immédiatement face au
/// `ListView` vertical et au `PageView` horizontal pour que la rotation 3D au
/// doigt réponde sans jamais scroller ni changer d'onglet par erreur.
class _EagerScaleGestureRecognizer extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class Gcode3dPreviewDashboardCard extends ConsumerStatefulWidget {
  const Gcode3dPreviewDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<Gcode3dPreviewDashboardCard> createState() =>
      _Gcode3dPreviewDashboardCardState();
}

class _Gcode3dPreviewDashboardCardState
    extends ConsumerState<Gcode3dPreviewDashboardCard> {
  double _yawRad = Gcode3dPainter.defaultYawRad;
  double _pitchRad = Gcode3dPainter.defaultPitchRad;
  double _zoom = 1.0;
  double _startZoom = 1.0;
  Offset? _lastFocalPoint;

  GcodeLayerIndex? _cachedIndex;
  List<GcodeSegment3d> _segments = const [];
  double _zMax = 0;

  bool get _isDefaultView =>
      (_yawRad - Gcode3dPainter.defaultYawRad).abs() < 1e-9 &&
      (_pitchRad - Gcode3dPainter.defaultPitchRad).abs() < 1e-9 &&
      (_zoom - 1.0).abs() < 1e-9;

  List<GcodeSegment3d> _segmentsFor(GcodeLayerIndex index) {
    if (!identical(_cachedIndex, index)) {
      _cachedIndex = index;
      _segments = Gcode3dPainter.sampleExtrusionSegments(index);
      var maxZ = 0.0;
      for (final layer in index.layers) {
        if (layer.zHeight > maxZ) maxZ = layer.zHeight;
      }
      _zMax = maxZ;
    }
    return _segments;
  }

  void _resetView() {
    setState(() {
      _yawRad = Gcode3dPainter.defaultYawRad;
      _pitchRad = Gcode3dPainter.defaultPitchRad;
      _zoom = 1.0;
    });
  }

  void _onScaleStart(ScaleStartDetails details) {
    _startZoom = _zoom;
    _lastFocalPoint = details.focalPoint;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final lastFocalPoint = _lastFocalPoint;
    setState(() {
      if (details.pointerCount >= 2) {
        _zoom = (_startZoom * details.scale).clamp(0.4, 5.0).toDouble();
      } else if (lastFocalPoint != null) {
        final delta = details.focalPoint - lastFocalPoint;
        _yawRad += delta.dx * 0.0085;
        _pitchRad = (_pitchRad + delta.dy * 0.0085)
            .clamp(Gcode3dPainter.minPitchRad, Gcode3dPainter.maxPitchRad)
            .toDouble();
      }
      _lastFocalPoint = details.focalPoint;
    });
  }

  void _openFullscreen({
    required GcodeLayerIndex index,
    required List<GcodeSegment3d> segments,
    required PrinterProfile? profile,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _FullscreenGcode3dScreen(
          index: index,
          segments: segments,
          zMax: _zMax,
          bedWidthMm: profile?.bedWidthMm ?? 220,
          bedDepthMm: profile?.bedDepthMm ?? 220,
          bedOriginCenter: profile?.bedOriginCenter ?? false,
          initialYawRad: _yawRad,
          initialPitchRad: _pitchRad,
          initialZoom: _zoom,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(octoSessionProvider);
    final profile = ref.watch(profilesProvider).activeProfile;
    final scheme = Theme.of(context).colorScheme;
    final index = session.gcodeIndex;
    final segments = index == null
        ? const <GcodeSegment3d>[]
        : _segmentsFor(index);
    final hasPreview =
        index != null && index.isNotEmpty && segments.isNotEmpty;

    return _SectionCard(
      title: 'Aperçu 3D',
      icon: Icons.view_in_ar_rounded,
      trailing: hasPreview
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_isDefaultView)
                  IconButton(
                    tooltip: 'Recentrer la vue',
                    visualDensity: VisualDensity.compact,
                    onPressed: _resetView,
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  ),
                IconButton(
                  tooltip: 'Plein écran 3D',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _openFullscreen(
                    index: index,
                    segments: segments,
                    profile: profile,
                  ),
                  icon: const Icon(Icons.fullscreen_rounded, size: 18),
                ),
              ],
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: widget.compact ? 150 : 220,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ColoredBox(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                child: index == null || index.isEmpty || segments.isEmpty
                    ? Center(
                        child: Text(
                          'Lancez ou sélectionnez un G-code pour afficher les couches.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : RawGestureDetector(
                        key: const Key('gcode3d-preview-gesture'),
                        behavior: HitTestBehavior.opaque,
                        gestures: <Type, GestureRecognizerFactory>{
                          _EagerScaleGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                  _EagerScaleGestureRecognizer>(
                            _EagerScaleGestureRecognizer.new,
                            (instance) {
                              instance
                                ..onStart = _onScaleStart
                                ..onUpdate = _onScaleUpdate;
                            },
                          ),
                          DoubleTapGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                  DoubleTapGestureRecognizer>(
                            DoubleTapGestureRecognizer.new,
                            (instance) {
                              instance.onDoubleTap = _resetView;
                            },
                          ),
                        },
                        child: CustomPaint(
                          painter: Gcode3dPainter(
                            segments: segments,
                            minX: index.minX,
                            maxX: index.maxX,
                            minY: index.minY,
                            maxY: index.maxY,
                            zMax: _zMax,
                            bedWidthMm: profile?.bedWidthMm ?? 220,
                            bedDepthMm: profile?.bedDepthMm ?? 220,
                            bedOriginCenter:
                                profile?.bedOriginCenter ?? false,
                            yawRad: _yawRad,
                            pitchRad: _pitchRad,
                            zoom: _zoom,
                            lineColor: scheme.primary,
                            bedColor: scheme.outlineVariant
                                .withValues(alpha: 0.45),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
              ),
            ),
          ),
          if (hasPreview) ...[
            const SizedBox(height: 6),
            Text(
              '1 doigt : pivoter • 2 doigts : zoomer • Double-tap : recentrer',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FullscreenGcode3dScreen extends StatefulWidget {
  const _FullscreenGcode3dScreen({
    required this.index,
    required this.segments,
    required this.zMax,
    required this.bedWidthMm,
    required this.bedDepthMm,
    required this.bedOriginCenter,
    required this.initialYawRad,
    required this.initialPitchRad,
    required this.initialZoom,
  });

  final GcodeLayerIndex index;
  final List<GcodeSegment3d> segments;
  final double zMax;
  final double bedWidthMm;
  final double bedDepthMm;
  final bool bedOriginCenter;
  final double initialYawRad;
  final double initialPitchRad;
  final double initialZoom;

  @override
  State<_FullscreenGcode3dScreen> createState() =>
      _FullscreenGcode3dScreenState();
}

class _FullscreenGcode3dScreenState extends State<_FullscreenGcode3dScreen> {
  late double _yawRad;
  late double _pitchRad;
  late double _zoom;
  double _startZoom = 1.0;
  Offset? _lastFocalPoint;

  @override
  void initState() {
    super.initState();
    _yawRad = widget.initialYawRad;
    _pitchRad = widget.initialPitchRad;
    _zoom = widget.initialZoom;
  }

  void _resetView() {
    setState(() {
      _yawRad = Gcode3dPainter.defaultYawRad;
      _pitchRad = Gcode3dPainter.defaultPitchRad;
      _zoom = 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Aperçu 3D'),
        actions: [
          IconButton(
            tooltip: 'Recentrer la vue',
            onPressed: _resetView,
            icon: const Icon(Icons.restart_alt_rounded),
          ),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: _resetView,
        onScaleStart: (details) {
          _startZoom = _zoom;
          _lastFocalPoint = details.focalPoint;
        },
        onScaleUpdate: (details) {
          final last = _lastFocalPoint;
          setState(() {
            if (details.pointerCount >= 2) {
              _zoom = (_startZoom * details.scale).clamp(0.4, 6.0).toDouble();
            } else if (last != null) {
              final delta = details.focalPoint - last;
              _yawRad += delta.dx * 0.0085;
              _pitchRad = (_pitchRad + delta.dy * 0.0085)
                  .clamp(
                    Gcode3dPainter.minPitchRad,
                    Gcode3dPainter.maxPitchRad,
                  )
                  .toDouble();
            }
            _lastFocalPoint = details.focalPoint;
          });
        },
        child: CustomPaint(
          painter: Gcode3dPainter(
            segments: widget.segments,
            minX: widget.index.minX,
            maxX: widget.index.maxX,
            minY: widget.index.minY,
            maxY: widget.index.maxY,
            zMax: widget.zMax,
            bedWidthMm: widget.bedWidthMm,
            bedDepthMm: widget.bedDepthMm,
            bedOriginCenter: widget.bedOriginCenter,
            yawRad: _yawRad,
            pitchRad: _pitchRad,
            zoom: _zoom,
            lineColor: scheme.primary,
            bedColor: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class JobStatusDashboardCard extends ConsumerWidget {
  const JobStatusDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(octoSessionProvider);
    final printer = session.printer;
    final job = printer.job;
    final flags = printer.flags;
    final completion = (job.completion ?? 0).clamp(0.0, 100.0);
    final scheme = Theme.of(context).colorScheme;

    return _SectionCard(
      title: 'Statut & Impression',
      icon: Icons.print_rounded,
      trailing: Chip(
        visualDensity: VisualDensity.compact,
        backgroundColor: flags.printing
            ? scheme.primaryContainer
            : (flags.paused
                ? scheme.tertiaryContainer
                : scheme.surfaceContainerHighest),
        label: Text(printer.stateText),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            job.hasFile ? job.fileName! : 'Aucun fichier sélectionné',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: completion / 100.0,
            minHeight: 10,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _MetricPill(
                label: 'Progression',
                value: '${completion.toStringAsFixed(1)} %',
              ),
              _MetricPill(
                label: 'Couche',
                value: session.currentLiveLayer != null &&
                        session.totalLayers != null
                    ? '${session.currentLiveLayer} / ${session.totalLayers}'
                    : '--',
              ),
              _MetricPill(
                label: 'Restant',
                value: formatDurationFr(job.printTimeLeftSeconds),
              ),
              _MetricPill(
                label: 'Fin estimée',
                value: formatEstimatedEndTimeFr(
                  job.printTimeLeftSeconds,
                  now: ref.read(clockProvider)(),
                ),
              ),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                if (!flags.isJobActive)
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: job.hasFile && flags.operational
                          ? () =>
                              ref.read(octoSessionProvider.notifier).startJob()
                          : null,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Imprimer'),
                    ),
                  )
                else ...[
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () =>
                          ref.read(octoSessionProvider.notifier).togglePause(),
                      icon: Icon(
                        flags.paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                      ),
                      label: Text(flags.paused ? 'Reprendre' : 'Pause'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: scheme.error,
                      ),
                      onPressed: () async {
                        final ok = await showSafetyConfirmDialog(
                          context,
                          title: 'Annuler l\'impression ?',
                          message:
                              'L\'impression en cours sera immédiatement arrêtée et ne pourra pas être reprise.',
                          confirmLabel: 'Annuler le print',
                        );
                        if (ok) {
                          await ref
                              .read(octoSessionProvider.notifier)
                              .cancelJob();
                        }
                      },
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('Annuler'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        Text(
          value,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w600)
              .merge(AppTheme.tabularStyle),
        ),
      ],
    );
  }
}

class TemperaturesDashboardCard extends ConsumerWidget {
  const TemperaturesDashboardCard({super.key, this.compact = false});

  final bool compact;

  Future<void> _showTempDialog(
    BuildContext context,
    String label,
    double currentTarget,
    ValueChanged<double> onSubmit,
  ) async {
    final controller = TextEditingController(
      text: currentTarget.toStringAsFixed(0),
    );
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Consigne $label'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            suffixText: '°C',
            hintText: '0 à 280',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(0.0),
            child: const Text('Éteindre (0°C)'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = double.tryParse(controller.text.trim());
              Navigator.of(ctx).pop(parsed);
            },
            child: const Text('Appliquer'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);

    if (value != null && value >= 0 && value <= 320) {
      onSubmit(value);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(octoSessionProvider);
    final temps = session.printer.currentTemps;
    final history = session.printer.tempHistory;
    final scheme = Theme.of(context).colorScheme;

    final nozzleActual = temps?.tool0.actual ?? 0;
    final nozzleTarget = temps?.tool0.target ?? 0;
    final bedActual = temps?.bed.actual ?? 0;
    final bedTarget = temps?.bed.target ?? 0;

    return _SectionCard(
      title: 'Températures',
      icon: Icons.thermostat_rounded,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _TempTile(
                  label: 'Buse',
                  actual: nozzleActual,
                  target: nozzleTarget,
                  color: scheme.error,
                  onTap: () => _showTempDialog(
                    context,
                    'Buse',
                    nozzleTarget,
                    (v) => ref.read(octoSessionProvider.notifier).setToolTarget(v),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _TempTile(
                  label: 'Plateau',
                  actual: bedActual,
                  target: bedTarget,
                  color: scheme.primary,
                  onTap: () => _showTempDialog(
                    context,
                    'Plateau',
                    bedTarget,
                    (v) => ref.read(octoSessionProvider.notifier).setBedTarget(v),
                  ),
                ),
              ),
            ],
          ),
          if (!compact && history.length >= 2) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 120,
              child: LineChart(
                LineChartData(
                  minY: 0,
                  maxY: 260,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: 50,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: scheme.outlineVariant.withValues(alpha: 0.35),
                      strokeWidth: 1,
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 34,
                        interval: 100,
                        getTitlesWidget: (v, _) => Text(
                          '${v.toInt()}°',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.merge(AppTheme.tabularStyle),
                        ),
                      ),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  lineBarsData: [
                    LineChartBarData(
                      isCurved: true,
                      dotData: const FlDotData(show: false),
                      color: scheme.error,
                      barWidth: 2.5,
                      spots: [
                        for (var i = 0; i < history.length; i++)
                          FlSpot(i.toDouble(), history[i].tool0.actual),
                      ],
                    ),
                    LineChartBarData(
                      isCurved: true,
                      dotData: const FlDotData(show: false),
                      color: scheme.primary,
                      barWidth: 2.5,
                      spots: [
                        for (var i = 0; i < history.length; i++)
                          FlSpot(i.toDouble(), history[i].bed.actual),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TempTile extends StatelessWidget {
  const _TempTile({
    required this.label,
    required this.actual,
    required this.target,
    required this.color,
    required this.onTap,
  });

  final String label;
  final double actual;
  final double target;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(label, style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${actual.toStringAsFixed(1)}° / ${target.toStringAsFixed(0)}°C',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600)
                  .merge(AppTheme.tabularStyle),
            ),
          ],
        ),
      ),
    );
  }
}

class LiveTuningDashboardCard extends ConsumerWidget {
  const LiveTuningDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(octoSessionProvider);
    final step = ref.watch(settingsProvider).babystepStepMm;
    final notifier = ref.read(octoSessionProvider.notifier);

    return _SectionCard(
      title: 'Réglages Live',
      icon: Icons.tune_rounded,
      child: Column(
        children: [
          _TuningRow(
            label: 'Vitesse (Feedrate)',
            valueText: '${session.feedratePercent} %',
            onMinus: () =>
                notifier.setFeedrate((session.feedratePercent - 10).clamp(20, 300)),
            onPlus: () =>
                notifier.setFeedrate((session.feedratePercent + 10).clamp(20, 300)),
          ),
          _TuningRow(
            label: 'Débit (Flowrate)',
            valueText: '${session.flowratePercent} %',
            onMinus: () =>
                notifier.setFlowrate((session.flowratePercent - 5).clamp(50, 200)),
            onPlus: () =>
                notifier.setFlowrate((session.flowratePercent + 5).clamp(50, 200)),
          ),
          _TuningRow(
            label: 'Ventilateur',
            valueText: '${session.fanPercent} %',
            onMinus: () =>
                notifier.setFanPercent((session.fanPercent - 25).clamp(0, 100)),
            onPlus: () =>
                notifier.setFanPercent((session.fanPercent + 25).clamp(0, 100)),
          ),
          _TuningRow(
            label: 'Babystep Z (M290)',
            valueText:
                '${session.babystepOffsetMm >= 0 ? "+" : ""}${session.babystepOffsetMm.toStringAsFixed(2)} mm',
            onMinus: () => notifier.babystepZ(-step),
            onPlus: () => notifier.babystepZ(step),
          ),
        ],
      ),
    );
  }
}

class _TuningRow extends StatelessWidget {
  const _TuningRow({
    required this.label,
    required this.valueText,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final String valueText;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          IconButton.filledTonal(
            visualDensity: VisualDensity.compact,
            onPressed: onMinus,
            icon: const Icon(Icons.remove, size: 18),
          ),
          SizedBox(
            width: 76,
            child: Text(
              valueText,
              textAlign: TextAlign.center,
              style: AppTheme.tabularStyle.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          IconButton.filledTonal(
            visualDensity: VisualDensity.compact,
            onPressed: onPlus,
            icon: const Icon(Icons.add, size: 18),
          ),
        ],
      ),
    );
  }
}

class JogControlDashboardCard extends ConsumerStatefulWidget {
  const JogControlDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<JogControlDashboardCard> createState() =>
      _JogControlDashboardCardState();
}

class _JogControlDashboardCardState
    extends ConsumerState<JogControlDashboardCard> {
  double _jogStepMm = 10.0;

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(octoSessionProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    return _SectionCard(
      title: 'Déplacements X / Y / Z',
      icon: Icons.open_with_rounded,
      trailing: FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.errorContainer,
          foregroundColor: scheme.onErrorContainer,
          visualDensity: VisualDensity.compact,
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
        icon: const Icon(Icons.emergency_rounded, size: 16),
        label: const Text('M112'),
      ),
      child: widget.compact
          ? Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.home_rounded, size: 18),
                  label: const Text('Origine XYZ'),
                  onPressed: () => notifier.home(['x', 'y', 'z']),
                ),
                ActionChip(
                  avatar: const Icon(Icons.power_settings_new_rounded, size: 18),
                  label: const Text('Moteurs OFF'),
                  onPressed: () => notifier.sendGcode(['M84']),
                ),
                ActionChip(
                  avatar: const Icon(Icons.arrow_upward_rounded, size: 18),
                  label: const Text('Z +10 mm'),
                  onPressed: () => notifier.jog(z: 10),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<double>(
                  segments: const [
                    ButtonSegment(value: 0.1, label: Text('0.1')),
                    ButtonSegment(value: 1.0, label: Text('1')),
                    ButtonSegment(value: 10.0, label: Text('10')),
                    ButtonSegment(value: 100.0, label: Text('100')),
                  ],
                  selected: {_jogStepMm},
                  onSelectionChanged: (s) =>
                      setState(() => _jogStepMm = s.first),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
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
                              icon:
                                  const Icon(Icons.keyboard_arrow_left_rounded),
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
                              icon: const Icon(
                                Icons.keyboard_arrow_right_rounded,
                              ),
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
                const SizedBox(height: 12),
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
                      icon: const Icon(
                        Icons.power_settings_new_rounded,
                        size: 18,
                      ),
                      label: const Text('Couper moteurs (M84)'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class ExtruderControlDashboardCard extends ConsumerStatefulWidget {
  const ExtruderControlDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<ExtruderControlDashboardCard> createState() =>
      _ExtruderControlDashboardCardState();
}

class _ExtruderControlDashboardCardState
    extends ConsumerState<ExtruderControlDashboardCard> {
  static const List<double> _presetLengths = [5.0, 10.0, 25.0, 50.0];
  double _selectedPresetMm = 10.0;
  bool _useCustom = false;

  String _formatMm(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  Future<void> _openCustomExtrudeDialog(double currentCustom) async {
    final parsed = await showDialog<double>(
      context: context,
      builder: (_) => _CustomExtrudeDialog(
        initialText: _formatMm(currentCustom),
      ),
    );

    if (parsed != null && parsed > 0 && parsed <= 500) {
      await ref.read(settingsProvider.notifier).setCustomExtrudeMm(parsed);
      if (mounted) {
        setState(() => _useCustom = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(octoSessionProvider.notifier);
    final customMm = ref.watch(settingsProvider).customExtrudeMm;
    final activeMm = _useCustom ? customMm : _selectedPresetMm;

    return _SectionCard(
      title: 'Extrudeur & Filament',
      icon: Icons.cable_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.compact) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final len in _presetLengths)
                  ChoiceChip(
                    label: Text('${len.toInt()} mm', style: AppTheme.tabularStyle),
                    selected: !_useCustom && _selectedPresetMm == len,
                    onSelected: (_) => setState(() {
                      _useCustom = false;
                      _selectedPresetMm = len;
                    }),
                  ),
                ChoiceChip(
                  avatar: const Icon(Icons.edit_rounded, size: 16),
                  label: Text(
                    'Perso (${_formatMm(customMm)} mm)',
                    style: AppTheme.tabularStyle,
                  ),
                  selected: _useCustom,
                  onSelected: (_) => _openCustomExtrudeDialog(customMm),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => notifier.extrude(-activeMm),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  label: Text(
                    'Rétracter (${_formatMm(activeMm)} mm)',
                    style: AppTheme.tabularStyle,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => notifier.extrude(activeMm),
                  icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                  label: Text(
                    'Extruder (${_formatMm(activeMm)} mm)',
                    style: AppTheme.tabularStyle,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PreheatPresetsDashboardCard extends ConsumerWidget {
  const PreheatPresetsDashboardCard({super.key, this.compact = false});

  final bool compact;

  Future<void> _openCustomPreheatDialog(
    BuildContext context,
    WidgetRef ref,
    double currentNozzle,
    double currentBed,
  ) async {
    final result = await showDialog<({double nozzle, double bed, bool heat})>(
      context: context,
      builder: (_) => _CustomPreheatDialog(
        initialNozzle: currentNozzle,
        initialBed: currentBed,
      ),
    );

    if (result == null) return;
    final n = result.nozzle.clamp(0.0, 320.0);
    final b = result.bed.clamp(0.0, 130.0);
    await ref.read(settingsProvider.notifier).setCustomPreheat(
          nozzle: n,
          bed: b,
        );
    if (result.heat) {
      final session = ref.read(octoSessionProvider.notifier);
      await session.setToolTarget(n);
      await session.setBedTarget(b);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final presets = settings.temperaturePresets;
    final notifier = ref.read(octoSessionProvider.notifier);

    return _SectionCard(
      title: 'Presets de Préchauffage',
      icon: Icons.local_fire_department_rounded,
      child: Wrap(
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
                compact
                    ? p.name
                    : '${p.name} • ${p.nozzle.toInt()}°/${p.bed.toInt()}°',
                style: AppTheme.tabularStyle,
              ),
            ),
          FilledButton.tonalIcon(
            onPressed: () => _openCustomPreheatDialog(
              context,
              ref,
              settings.customPreheatNozzle,
              settings.customPreheatBed,
            ),
            icon: const Icon(Icons.edit_rounded, size: 16),
            label: Text(
              compact
                  ? 'Perso'
                  : 'Perso • ${settings.customPreheatNozzle.toInt()}°/${settings.customPreheatBed.toInt()}°',
              style: AppTheme.tabularStyle,
            ),
          ),
        ],
      ),
    );
  }
}

class MacrosDashboardCard extends ConsumerWidget {
  const MacrosDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final macros = ref.watch(settingsProvider).macros;
    final notifier = ref.read(octoSessionProvider.notifier);

    return _SectionCard(
      title: 'Macros G-code',
      icon: Icons.bolt_rounded,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final macro in macros)
            FilledButton.tonal(
              onPressed: () async {
                if (macro.confirmBeforeRun) {
                  final ok = await showSafetyConfirmDialog(
                    context,
                    title: 'Exécuter « ${macro.name} » ?',
                    message: 'Commandes : ${macro.commands.join(", ")}',
                    confirmLabel: 'Exécuter',
                    isDestructive: false,
                  );
                  if (!ok) return;
                }
                await notifier.sendGcode(macro.commands);
              },
              child: Text(macro.name),
            ),
        ],
      ),
    );
  }
}

class TimelapsesDashboardCard extends ConsumerStatefulWidget {
  const TimelapsesDashboardCard({
    super.key,
    this.compact = false,
    this.controllerFactory,
  });

  final bool compact;
  final TimelapseVideoControllerFactory? controllerFactory;

  @override
  ConsumerState<TimelapsesDashboardCard> createState() =>
      _TimelapsesDashboardCardState();
}

class _TimelapsesDashboardCardState
    extends ConsumerState<TimelapsesDashboardCard> {
  TimelapseSortBy _sortBy = TimelapseSortBy.date;
  bool _descending = true;

  void _selectSort(TimelapseSortBy target) {
    setState(() {
      if (_sortBy == target) {
        _descending = !_descending;
      } else {
        _sortBy = target;
        _descending = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(octoSessionProvider);
    final notifier = ref.read(octoSessionProvider.notifier);
    final data = session.timelapseData;
    final files = sortTimelapseFiles(
      data.files,
      sortBy: _sortBy,
      descending: _descending,
    );

    return _SectionCard(
      title: files.isEmpty ? 'Timelapses' : 'Timelapses (${files.length})',
      icon: Icons.movie_creation_outlined,
      trailing: IconButton(
        tooltip: 'Actualiser les timelapses',
        visualDensity: VisualDensity.compact,
        onPressed: session.isLoadingTimelapses
            ? null
            : () => notifier.refreshTimelapses(),
        icon: session.isLoadingTimelapses
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh_rounded, size: 18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'off', label: Text('Désactivé')),
              ButtonSegment(value: 'zchange', label: Text('Couche Z')),
              ButtonSegment(value: 'timed', label: Text('Intervalle')),
            ],
            selected: {
              const {'off', 'zchange', 'timed'}.contains(data.type)
                  ? data.type
                  : 'off',
            },
            onSelectionChanged: (s) => notifier.setTimelapseMode(s.first),
          ),
          if (files.length > 1) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  'Trier :',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(
                    _sortBy == TimelapseSortBy.date
                        ? 'Date ${_descending ? '↓' : '↑'}'
                        : 'Date',
                  ),
                  selected: _sortBy == TimelapseSortBy.date,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _selectSort(TimelapseSortBy.date),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Durée (estimée via la taille du fichier)',
                  child: ChoiceChip(
                    label: Text(
                      _sortBy == TimelapseSortBy.duration
                          ? 'Durée ${_descending ? '↓' : '↑'}'
                          : 'Durée',
                    ),
                    selected: _sortBy == TimelapseSortBy.duration,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _selectSort(TimelapseSortBy.duration),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: _descending
                      ? 'Ordre décroissant (inverser)'
                      : 'Ordre croissant (inverser)',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _descending = !_descending),
                  icon: Icon(
                    _descending
                        ? Icons.arrow_downward_rounded
                        : Icons.arrow_upward_rounded,
                    size: 18,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          if (files.isEmpty)
            Text(
              'Aucun timelapse enregistré pour le moment.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            )
          else
            for (final f in files)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                onTap: f.url == null
                    ? null
                    : () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (ctx) => TimelapsePlayerScreen(
                              title: f.name,
                              url: f.url!,
                              headers: session.authHeaders,
                              controllerFactory: widget.controllerFactory,
                            ),
                          ),
                        );
                      },
                leading: const Icon(Icons.video_file_outlined),
                title: Text(
                  f.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (f.sizeText != null) f.sizeText!,
                    if (f.dateText != null) f.dateText!,
                  ].join(' • '),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (f.url != null)
                      IconButton(
                        tooltip: 'Ouvrir / Télécharger',
                        onPressed: () async {
                          final uri = Uri.tryParse(f.url!);
                          if (uri != null) {
                            await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          }
                        },
                        icon: const Icon(Icons.download_rounded, size: 18),
                      ),
                    IconButton(
                      tooltip: 'Supprimer',
                      onPressed: () async {
                        final ok = await showSafetyConfirmDialog(
                          context,
                          title: 'Supprimer ce timelapse ?',
                          message:
                              '« ${f.name} » sera définitivement supprimé du serveur.',
                          confirmLabel: 'Supprimer',
                        );
                        if (ok) {
                          await notifier.deleteTimelapse(f.name);
                        }
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class PrinterConnectionDashboardCard extends ConsumerWidget {
  const PrinterConnectionDashboardCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(octoSessionProvider);
    final serial = session.printer.serialInfo;
    final isOpen = session.printer.flags.operational;
    final notifier = ref.read(octoSessionProvider.notifier);

    return _SectionCard(
      title: 'Connexion Série Imprimante',
      icon: Icons.usb_rounded,
      trailing: Chip(
        visualDensity: VisualDensity.compact,
        label: Text(serial.state),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Port : ${serial.port ?? "AUTO"} • ${serial.baudrate ?? "AUTO"} bps',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            onPressed: isOpen
                ? () => notifier.disconnectSerial()
                : () => notifier.connectSerial(),
            child: Text(isOpen ? 'Déconnecter' : 'Connecter'),
          ),
        ],
      ),
    );
  }
}

class _CustomExtrudeDialog extends StatefulWidget {
  const _CustomExtrudeDialog({required this.initialText});

  final String initialText;

  @override
  State<_CustomExtrudeDialog> createState() => _CustomExtrudeDialogState();
}

class _CustomExtrudeDialogState extends State<_CustomExtrudeDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Longueur d\'extrusion personnalisée'),
      content: TextField(
        controller: _controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Longueur (mm)',
          suffixText: 'mm',
          hintText: 'Ex : 15 ou 100',
        ),
        onSubmitted: (val) {
          final v = double.tryParse(val.trim().replaceAll(',', '.'));
          Navigator.of(context).pop(v);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () {
            final v = double.tryParse(
              _controller.text.trim().replaceAll(',', '.'),
            );
            Navigator.of(context).pop(v);
          },
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

class _CustomPreheatDialog extends StatefulWidget {
  const _CustomPreheatDialog({
    required this.initialNozzle,
    required this.initialBed,
  });

  final double initialNozzle;
  final double initialBed;

  @override
  State<_CustomPreheatDialog> createState() => _CustomPreheatDialogState();
}

class _CustomPreheatDialogState extends State<_CustomPreheatDialog> {
  late final TextEditingController _nozzleCtrl;
  late final TextEditingController _bedCtrl;

  @override
  void initState() {
    super.initState();
    _nozzleCtrl = TextEditingController(
      text: widget.initialNozzle.toStringAsFixed(0),
    );
    _bedCtrl = TextEditingController(
      text: widget.initialBed.toStringAsFixed(0),
    );
  }

  @override
  void dispose() {
    _nozzleCtrl.dispose();
    _bedCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Températures personnalisées'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nozzleCtrl,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Buse (°C)',
              suffixText: '°C',
              hintText: '0 à 320',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _bedCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Plateau (°C)',
              suffixText: '°C',
              hintText: '0 à 130',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        OutlinedButton(
          onPressed: () {
            final n = double.tryParse(_nozzleCtrl.text.trim());
            final b = double.tryParse(_bedCtrl.text.trim());
            if (n != null && b != null) {
              Navigator.of(context).pop((nozzle: n, bed: b, heat: false));
            }
          },
          child: const Text('Enregistrer'),
        ),
        FilledButton(
          onPressed: () {
            final n = double.tryParse(_nozzleCtrl.text.trim());
            final b = double.tryParse(_bedCtrl.text.trim());
            if (n != null && b != null) {
              Navigator.of(context).pop((nozzle: n, bed: b, heat: true));
            }
          },
          child: const Text('Chauffer'),
        ),
      ],
    );
  }
}
