import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:octofree/core/models/models.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

typedef OctoWebSocketFactory = WebSocketChannel Function(
  Uri uri,
  Map<String, dynamic> headers,
);

sealed class OctoSocketMessage {
  const OctoSocketMessage();
}

class CurrentStateMessage extends OctoSocketMessage {
  const CurrentStateMessage({
    required this.stateText,
    required this.flags,
    required this.job,
    this.currentTemps,
    this.currentZ,
    this.logs = const [],
    this.messages = const [],
  });

  final String stateText;
  final PrinterFlags flags;
  final JobState job;
  final TemperatureSample? currentTemps;
  final double? currentZ;
  final List<String> logs;
  final List<String> messages;
}

class HistoryStateMessage extends OctoSocketMessage {
  const HistoryStateMessage({
    required this.stateText,
    required this.flags,
    required this.job,
    this.tempHistory = const [],
    this.currentZ,
    this.logs = const [],
  });

  final String stateText;
  final PrinterFlags flags;
  final JobState job;
  final List<TemperatureSample> tempHistory;
  final double? currentZ;
  final List<String> logs;
}

class OctoEventMessage extends OctoSocketMessage {
  const OctoEventMessage({
    required this.type,
    this.payload = const {},
  });

  final String type;
  final Map<String, dynamic> payload;
}

class ConnectionStatusMessage extends OctoSocketMessage {
  const ConnectionStatusMessage({
    required this.phase,
    this.errorMessage,
  });

  final ConnectionPhase phase;
  final String? errorMessage;
}

class OctoPrintSocketClient {
  OctoPrintSocketClient({
    required this.baseUrl,
    this.headers = const {},
    this.allowSelfSignedCert = false,
    this.channelFactory,
    this.reconnectDelays = defaultReconnectDelays,
  });

  static const List<Duration> defaultReconnectDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
  ];

  final String baseUrl;
  final Map<String, dynamic> headers;
  final bool allowSelfSignedCert;
  final OctoWebSocketFactory? channelFactory;
  final List<Duration> reconnectDelays;

  final StreamController<OctoSocketMessage> _controller =
      StreamController<OctoSocketMessage>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;

  int _connectGeneration = 0;
  int _reconnectAttempt = 0;
  bool _disposed = false;
  bool _manuallyDisconnected = false;
  bool _pausedForBackground = false;

  String? _authUser;
  String? _authSession;

  Stream<OctoSocketMessage> get messages => _controller.stream;
  int get connectGeneration => _connectGeneration;
  bool get isDisposed => _disposed;

  static Uri buildSocketUri(String rawBaseUrl) {
    var trimmed = rawBaseUrl.trim();
    if (!trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://') &&
        !trimmed.startsWith('ws://') &&
        !trimmed.startsWith('wss://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }

    final parsed = Uri.parse(trimmed);
    final wsScheme = switch (parsed.scheme) {
      'https' || 'wss' => 'wss',
      _ => 'ws',
    };

    final basePath = parsed.path.endsWith('/')
        ? parsed.path.substring(0, parsed.path.length - 1)
        : parsed.path;
    final socketPath = '$basePath/sockjs/websocket';

    return parsed.replace(
      scheme: wsScheme,
      path: socketPath,
      query: null,
      fragment: null,
    );
  }

  Future<void> connect({String? authUser, String? authSession}) async {
    if (_disposed) return;

    _authUser = authUser ?? _authUser;
    _authSession = authSession ?? _authSession;
    _manuallyDisconnected = false;
    _pausedForBackground = false;
    _reconnectAttempt = 0;

    await _openConnection(isReconnect: false);
  }

  /// Met en pause proprement le WebSocket lorsque l'application passe en
  /// arrière-plan ou que l'écran est verrouillé, évitant les boucles de
  /// reconnexion inutiles sous Android Doze.
  Future<void> pauseForBackground() async {
    if (_disposed || _manuallyDisconnected || _pausedForBackground) return;
    _pausedForBackground = true;
    _connectGeneration++;
    _cancelReconnectTimer();
    await _closeActiveChannel();
  }

  /// Reprend immédiatement la connexion WebSocket au déverrouillage / retour
  /// au premier plan, sans attendre un backoff exponentiel résiduel.
  Future<void> resumeFromBackground({String? authUser, String? authSession}) async {
    if (_disposed || _manuallyDisconnected || !_pausedForBackground) return;
    _pausedForBackground = false;
    _authUser = authUser ?? _authUser;
    _authSession = authSession ?? _authSession;
    _reconnectAttempt = 0;
    await _openConnection(isReconnect: true);
  }

  Future<void> _openConnection({required bool isReconnect}) async {
    if (_disposed || _manuallyDisconnected) return;

    final generation = ++_connectGeneration;
    _cancelReconnectTimer();
    await _closeActiveChannel();

    _emit(
      ConnectionStatusMessage(
        phase: isReconnect
            ? ConnectionPhase.reconnecting
            : ConnectionPhase.connecting,
      ),
    );

    final uri = buildSocketUri(baseUrl);
    WebSocketChannel channel;
    try {
      channel = _createChannel(uri);
    } catch (e) {
      if (generation != _connectGeneration || _disposed) return;
      _scheduleReconnect(generation, errorMessage: e.toString());
      return;
    }

    try {
      await channel.ready;
    } catch (e) {
      await _safeCloseChannel(channel);
      if (generation != _connectGeneration || _disposed) return;
      _scheduleReconnect(generation, errorMessage: e.toString());
      return;
    }

    if (generation != _connectGeneration || _disposed || _manuallyDisconnected) {
      await _safeCloseChannel(channel);
      return;
    }

    _channel = channel;
    _reconnectAttempt = 0;
    _emit(const ConnectionStatusMessage(phase: ConnectionPhase.connected));

    if (_authUser != null &&
        _authUser!.isNotEmpty &&
        _authSession != null &&
        _authSession!.isNotEmpty) {
      try {
        channel.sink.add(jsonEncode({'auth': '$_authUser:$_authSession'}));
      } catch (_) {
        // If sink fails immediately, stream error/done will trigger reconnect.
      }
    }

    _subscription = channel.stream.listen(
      (dynamic raw) {
        if (generation != _connectGeneration || _disposed) return;
        _handleRawMessage(raw);
      },
      onError: (Object error) {
        if (generation != _connectGeneration || _disposed) return;
        _scheduleReconnect(generation, errorMessage: error.toString());
      },
      onDone: () {
        if (generation != _connectGeneration ||
            _disposed ||
            _manuallyDisconnected) {
          return;
        }
        _scheduleReconnect(generation);
      },
      cancelOnError: false,
    );
  }

  WebSocketChannel _createChannel(Uri uri) {
    final factory = channelFactory;
    if (factory != null) {
      return factory(uri, headers);
    }
    HttpClient? customClient;
    if (allowSelfSignedCert) {
      customClient = HttpClient()
        ..badCertificateCallback = (_, _, _) => true;
    }
    return IOWebSocketChannel.connect(
      uri,
      headers: headers.isEmpty ? null : headers,
      pingInterval: const Duration(seconds: 15),
      customClient: customClient,
    );
  }

  void _handleRawMessage(dynamic raw) {
    if (raw is! String || raw.isEmpty) return;

    dynamic decoded;
    try {
      // Handle optional SockJS array framing ("a[...]") if ever encountered.
      if (raw.startsWith('a[')) {
        final list = jsonDecode(raw.substring(1));
        if (list is List) {
          for (final item in list) {
            if (item is String) {
              _handleRawMessage(item);
            }
          }
        }
        return;
      }
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }

    if (decoded is! Map<String, dynamic>) return;

    final current = decoded['current'];
    if (current is Map<String, dynamic>) {
      _emit(_parseCurrentMessage(current));
    }

    final history = decoded['history'];
    if (history is Map<String, dynamic>) {
      _emit(_parseHistoryMessage(history));
    }

    final event = decoded['event'];
    if (event is Map<String, dynamic>) {
      final type = event['type'] as String?;
      if (type != null && type.isNotEmpty) {
        final rawPayload = event['payload'];
        _emit(
          OctoEventMessage(
            type: type,
            payload: rawPayload is Map<String, dynamic>
                ? rawPayload
                : const {},
          ),
        );
      }
    }
  }

  CurrentStateMessage _parseCurrentMessage(Map<String, dynamic> map) {
    final stateMap = map['state'] as Map<String, dynamic>? ?? const {};
    final tempsList = map['temps'] as List?;
    TemperatureSample? latestTemp;
    if (tempsList != null && tempsList.isNotEmpty) {
      final last = tempsList.last;
      if (last is Map<String, dynamic>) {
        latestTemp = TemperatureSample.fromOctoPrintMap(last);
      }
    }

    return CurrentStateMessage(
      stateText: (stateMap['text'] as String?) ?? 'Inconnu',
      flags: PrinterFlags.fromJson(
        stateMap['flags'] as Map<String, dynamic>?,
      ),
      job: JobState.fromJson(
        map['job'] as Map<String, dynamic>?,
        map['progress'] as Map<String, dynamic>?,
      ),
      currentTemps: latestTemp,
      currentZ: (map['currentZ'] as num?)?.toDouble(),
      logs: _toStringList(map['logs']),
      messages: _toStringList(map['messages']),
    );
  }

  HistoryStateMessage _parseHistoryMessage(Map<String, dynamic> map) {
    final stateMap = map['state'] as Map<String, dynamic>? ?? const {};
    final tempsList = map['temps'] as List? ?? const [];
    final history = tempsList
        .whereType<Map<String, dynamic>>()
        .map(TemperatureSample.fromOctoPrintMap)
        .toList();

    return HistoryStateMessage(
      stateText: (stateMap['text'] as String?) ?? 'Inconnu',
      flags: PrinterFlags.fromJson(
        stateMap['flags'] as Map<String, dynamic>?,
      ),
      job: JobState.fromJson(
        map['job'] as Map<String, dynamic>?,
        map['progress'] as Map<String, dynamic>?,
      ),
      tempHistory: history,
      currentZ: (map['currentZ'] as num?)?.toDouble(),
      logs: _toStringList(map['logs']),
    );
  }

  List<String> _toStringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).toList();
  }

  void _scheduleReconnect(int generation, {String? errorMessage}) {
    if (generation != _connectGeneration ||
        _disposed ||
        _manuallyDisconnected ||
        _pausedForBackground) {
      return;
    }

    _emit(
      ConnectionStatusMessage(
        phase: ConnectionPhase.reconnecting,
        errorMessage: errorMessage,
      ),
    );

    _cancelReconnectTimer();
    final delays = reconnectDelays.isEmpty
        ? defaultReconnectDelays
        : reconnectDelays;
    final idx = _reconnectAttempt < delays.length
        ? _reconnectAttempt
        : delays.length - 1;
    final delay = delays[idx];
    _reconnectAttempt++;

    _reconnectTimer = Timer(delay, () {
      if (generation != _connectGeneration ||
          _disposed ||
          _manuallyDisconnected) {
        return;
      }
      unawaited(_openConnection(isReconnect: true));
    });
  }

  Future<void> disconnect() async {
    _manuallyDisconnected = true;
    _connectGeneration++;
    _cancelReconnectTimer();
    await _closeActiveChannel();
    if (!_disposed) {
      _emit(const ConnectionStatusMessage(phase: ConnectionPhase.disconnected));
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _manuallyDisconnected = true;
    _connectGeneration++;
    _cancelReconnectTimer();
    await _closeActiveChannel();
    await _controller.close();
  }

  void _emit(OctoSocketMessage message) {
    if (!_disposed && !_controller.isClosed) {
      _controller.add(message);
    }
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<void> _closeActiveChannel() async {
    final sub = _subscription;
    _subscription = null;
    if (sub != null) {
      await sub.cancel();
    }
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      await _safeCloseChannel(ch);
    }
  }

  Future<void> _safeCloseChannel(WebSocketChannel channel) async {
    try {
      await channel.sink.close();
    } catch (_) {
      // Ignore errors while closing stale/broken channels.
    }
  }
}
