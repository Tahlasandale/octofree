import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:octofree/core/api/mjpeg_stream_client.dart';
import 'package:octofree/core/models/models.dart';

class MjpegViewer extends StatefulWidget {
  const MjpegViewer({
    super.key,
    required this.streamUrl,
    this.snapshotUrl,
    this.headers = const {},
    this.allowSelfSignedCert = false,
    this.webcamConfig = const WebcamConfig(),
    this.aspectRatio = 16 / 9,
    this.enableFullscreenButton = true,
    this.demoFrameBytes,
  });

  final String? streamUrl;
  final String? snapshotUrl;
  final Map<String, String> headers;
  final bool allowSelfSignedCert;
  final WebcamConfig webcamConfig;
  final double aspectRatio;
  final bool enableFullscreenButton;

  /// Optional static JPEG/PNG bytes for tests & golden screenshots (no network).
  final Uint8List? demoFrameBytes;

  @override
  State<MjpegViewer> createState() => _MjpegViewerState();
}

class _MjpegViewerState extends State<MjpegViewer> with WidgetsBindingObserver {
  MjpegStreamClient? _client;
  StreamSubscription<Uint8List>? _sub;
  Uint8List? _currentFrame;
  String? _error;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentFrame = widget.demoFrameBytes;
    if (widget.demoFrameBytes == null) {
      _startStream();
    }
  }

  @override
  void didUpdateWidget(covariant MjpegViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.demoFrameBytes != oldWidget.demoFrameBytes) {
      _currentFrame = widget.demoFrameBytes;
    }
    if (widget.demoFrameBytes == null &&
        (widget.streamUrl != oldWidget.streamUrl ||
            widget.webcamConfig.snapshotFallbackOnly !=
                oldWidget.webcamConfig.snapshotFallbackOnly)) {
      _startStream();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.demoFrameBytes != null) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _stopStream();
    } else if (state == AppLifecycleState.resumed && !_paused) {
      _startStream();
    }
  }

  void _startStream() {
    _stopStream();
    final url = widget.streamUrl;
    if (url == null || url.isEmpty) {
      setState(() => _error = null);
      return;
    }
    final client = MjpegStreamClient();
    _client = client;
    setState(() => _error = null);
    _sub = client
        .connect(
          url,
          headers: widget.headers,
          allowSelfSignedCert: widget.allowSelfSignedCert,
        )
        .listen(
          (frame) {
            if (!mounted) return;
            setState(() {
              _currentFrame = frame;
              _error = null;
            });
          },
          onError: (Object err) {
            if (!mounted) return;
            setState(() => _error = 'Flux caméra indisponible');
          },
        );
  }

  void _stopStream() {
    _sub?.cancel();
    _sub = null;
    _client?.dispose();
    _client = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopStream();
    super.dispose();
  }

  Widget _buildTransformedImage(Uint8List bytes) {
    final cfg = widget.webcamConfig;
    Widget img = Image.memory(
      bytes,
      gaplessPlayback: true,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
    );
    if (cfg.flipHorizontal || cfg.flipVertical) {
      img = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(
          cfg.flipHorizontal ? -1.0 : 1.0,
          cfg.flipVertical ? -1.0 : 1.0,
          1.0,
        ),
        child: img,
      );
    }
    if (cfg.rotationDegrees % 360 != 0) {
      img = Transform.rotate(
        angle: (cfg.rotationDegrees % 360) * math.pi / 180,
        child: img,
      );
    }
    return img;
  }

  void _openFullscreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black87,
            foregroundColor: Colors.white,
            title: const Text('Caméra Live'),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: MjpegViewer(
                streamUrl: widget.streamUrl,
                snapshotUrl: widget.snapshotUrl,
                headers: widget.headers,
                allowSelfSignedCert: widget.allowSelfSignedCert,
                webcamConfig: widget.webcamConfig,
                enableFullscreenButton: false,
                demoFrameBytes: widget.demoFrameBytes,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasUrl = widget.streamUrl != null && widget.streamUrl!.isNotEmpty;

    return AspectRatio(
      aspectRatio: widget.aspectRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_currentFrame != null)
                _buildTransformedImage(_currentFrame!)
              else if (!hasUrl)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.videocam_off_outlined,
                        size: 36,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Aucune caméra configurée',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                )
              else if (_error != null)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.error_outline, size: 32, color: scheme.error),
                      const SizedBox(height: 8),
                      Text(_error!),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: _startStream,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Réessayer'),
                      ),
                    ],
                  ),
                )
              else
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Chargement du flux caméra…',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              Positioned(
                top: 8,
                right: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasUrl && widget.demoFrameBytes == null)
                      IconButton.filledTonal(
                        tooltip: _paused ? 'Reprendre le flux' : 'Mettre en pause',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setState(() => _paused = !_paused);
                          if (_paused) {
                            _stopStream();
                          } else {
                            _startStream();
                          }
                        },
                        icon: Icon(
                          _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                          size: 18,
                        ),
                      ),
                    if (widget.enableFullscreenButton &&
                        (hasUrl || _currentFrame != null)) ...[
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        tooltip: 'Plein écran',
                        visualDensity: VisualDensity.compact,
                        onPressed: _openFullscreen,
                        icon: const Icon(Icons.fullscreen_rounded, size: 18),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
