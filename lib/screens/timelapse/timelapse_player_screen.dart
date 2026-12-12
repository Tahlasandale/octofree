import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Fabrique de contrôleur vidéo du lecteur de timelapse, injectable en test.
typedef TimelapseVideoControllerFactory = VideoPlayerController Function(
  Uri url,
  Map<String, String> headers,
);

/// Lecteur vidéo plein écran d'un timelapse téléchargé depuis OctoPrint.
///
/// Les en-têtes d'authentification OctoPrint (`X-Api-Key`, Basic Auth,
/// en-têtes personnalisés) sont transmis à ExoPlayer via `httpHeaders`,
/// car les URLs de téléchargement de timelapses exigent une session valide.
class TimelapsePlayerScreen extends StatefulWidget {
  const TimelapsePlayerScreen({
    super.key,
    required this.title,
    required this.url,
    this.headers = const {},
    this.controllerFactory,
  });

  final String title;
  final String url;
  final Map<String, String> headers;
  final TimelapseVideoControllerFactory? controllerFactory;

  @override
  State<TimelapsePlayerScreen> createState() => _TimelapsePlayerScreenState();
}

class _TimelapsePlayerScreenState extends State<TimelapsePlayerScreen> {
  late VideoPlayerController _controller;
  late Future<void> _initializeFuture;
  bool _showControls = true;

  @override
  void initState() {
    super.initState();
    _controller = _createController();
    _initializeFuture = _initialize();
  }

  VideoPlayerController _createController() {
    final uri = Uri.parse(widget.url);
    final factory = widget.controllerFactory;
    if (factory != null) {
      return factory(uri, widget.headers);
    }
    return VideoPlayerController.networkUrl(uri, httpHeaders: widget.headers);
  }

  Future<void> _initialize() async {
    await _controller.initialize();
    await _controller.play();
  }

  void _retry() {
    final previous = _controller;
    unawaited(previous.dispose());
    setState(() {
      _controller = _createController();
      _initializeFuture = _initialize();
      _showControls = true;
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
  }

  void _togglePlayPause() {
    if (_controller.value.isPlaying) {
      unawaited(_controller.pause());
    } else {
      unawaited(_controller.play());
    }
    setState(() => _showControls = true);
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: FutureBuilder<void>(
        future: _initializeFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _buildError();
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.white),
            );
          }
          return _buildPlayer();
        },
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.videocam_off_outlined,
              color: Colors.white70,
              size: 48,
            ),
            const SizedBox(height: 16),
            const Text(
              'Impossible de lire ce timelapse.',
              style: TextStyle(color: Colors.white, fontSize: 16),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Vérifiez la connexion au serveur OctoPrint puis réessayez.',
              style: TextStyle(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: _retry,
              child: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlayer() {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        final aspectRatio = value.aspectRatio > 0 ? value.aspectRatio : 16 / 9;
        return Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: aspectRatio,
                child: VideoPlayer(_controller),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleControls,
              child: _showControls
                  ? Center(
                      child: IconButton(
                        onPressed: _togglePlayPause,
                        iconSize: 72,
                        color: Colors.white,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                        ),
                        icon: Icon(
                          value.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (_showControls)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: VideoProgressIndicator(
                    _controller,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    colors: const VideoProgressColors(
                      playedColor: Colors.white,
                      bufferedColor: Colors.white24,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
