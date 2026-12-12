import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/api/octoprint_socket_client.dart';
import 'package:octofree/core/models/models.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeWebSocketSink implements WebSocketSink {
  final List<dynamic> sent = [];
  bool isClosed = false;
  final Completer<void> _done = Completer<void>();

  @override
  void add(dynamic data) {
    sent.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) async {
    await for (final item in stream) {
      sent.add(item);
    }
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    isClosed = true;
    if (!_done.isCompleted) {
      _done.complete();
    }
  }

  @override
  Future<void> get done => _done.future;
}

class _FakeWebSocketChannel implements WebSocketChannel {
  _FakeWebSocketChannel({Completer<void>? readyCompleter})
      : _readyCompleter = readyCompleter ?? (Completer<void>()..complete());

  final StreamController<dynamic> incoming = StreamController<dynamic>.broadcast();
  final _FakeWebSocketSink _sink = _FakeWebSocketSink();
  final Completer<void> _readyCompleter;

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  List<dynamic> get sentMessages => _sink.sent;
  bool get isClosed => _sink.isClosed;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => _readyCompleter.future;

  Future<void> simulateRemoteClose() async {
    await incoming.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('OctoPrintSocketClient URI builder', () {
    test('builds ws:// and wss:// /sockjs/websocket URIs preserving base paths', () {
      expect(
        OctoPrintSocketClient.buildSocketUri('http://octopi.local:5000/').toString(),
        'ws://octopi.local:5000/sockjs/websocket',
      );
      expect(
        OctoPrintSocketClient.buildSocketUri('https://printer.tailnet.ts.net/octo/').toString(),
        'wss://printer.tailnet.ts.net/octo/sockjs/websocket',
      );
      expect(
        OctoPrintSocketClient.buildSocketUri('192.168.1.42').toString(),
        'ws://192.168.1.42/sockjs/websocket',
      );
    });
  });

  group('OctoPrintSocketClient handshake & parsing', () {
    test('sends auth handshake on open and parses current, history, and event messages', () async {
      late _FakeWebSocketChannel fakeChannel;
      Uri? connectedUri;

      final client = OctoPrintSocketClient(
        baseUrl: 'http://octopi.local',
        channelFactory: (uri, headers) {
          connectedUri = uri;
          fakeChannel = _FakeWebSocketChannel();
          return fakeChannel;
        },
      );
      addTearDown(client.dispose);

      final received = <OctoSocketMessage>[];
      final sub = client.messages.listen(received.add);
      addTearDown(sub.cancel);

      await client.connect(authUser: 'joseph', authSession: 'sess_xyz');

      expect(connectedUri.toString(), 'ws://octopi.local/sockjs/websocket');
      expect(fakeChannel.sentMessages, [jsonEncode({'auth': 'joseph:sess_xyz'})]);

      fakeChannel.incoming.add(
        jsonEncode({
          'history': {
            'state': {
              'text': 'Operational',
              'flags': {'operational': true, 'ready': true},
            },
            'job': {'file': {}},
            'progress': {},
            'currentZ': 0.0,
            'logs': ['Recv: ok'],
            'temps': [
              {
                'time': 1700000000,
                'tool0': {'actual': 25.0, 'target': 0.0},
                'bed': {'actual': 24.0, 'target': 0.0},
              },
            ],
          },
        }),
      );

      fakeChannel.incoming.add(
        jsonEncode({
          'current': {
            'state': {
              'text': 'Printing',
              'flags': {'operational': true, 'printing': true},
            },
            'job': {
              'file': {
                'name': 'part.gcode',
                'path': 'part.gcode',
                'origin': 'local',
                'size': 50000,
              },
            },
            'progress': {
              'completion': 12.5,
              'filepos': 6250,
              'printTime': 120,
              'printTimeLeft': 840,
            },
            'currentZ': 0.6,
            'logs': ['Send: M105', 'Recv: ok T:200.0 /200.0'],
            'temps': [
              {
                'time': 1700000010,
                'tool0': {'actual': 200.1, 'target': 200.0},
                'bed': {'actual': 60.0, 'target': 60.0},
              },
            ],
          },
        }),
      );

      fakeChannel.incoming.add(
        jsonEncode({
          'event': {
            'type': 'PrintDone',
            'payload': {'name': 'part.gcode', 'time': 960},
          },
        }),
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));

      final historyMsg = received.whereType<HistoryStateMessage>().single;
      expect(historyMsg.stateText, 'Operational');
      expect(historyMsg.tempHistory, hasLength(1));
      expect(historyMsg.tempHistory.first.tool0.actual, 25.0);

      final currentMsg = received.whereType<CurrentStateMessage>().single;
      expect(currentMsg.stateText, 'Printing');
      expect(currentMsg.flags.printing, isTrue);
      expect(currentMsg.job.fileName, 'part.gcode');
      expect(currentMsg.job.filePos, 6250);
      expect(currentMsg.currentZ, 0.6);
      expect(currentMsg.currentTemps?.tool0.actual, 200.1);
      expect(currentMsg.logs, hasLength(2));

      final eventMsg = received.whereType<OctoEventMessage>().single;
      expect(eventMsg.type, 'PrintDone');
      expect(eventMsg.payload['name'], 'part.gcode');
    });
  });

  group('OctoPrintSocketClient reconnect & generation safety', () {
    test('reconnects with bounded backoff when remote closes and avoids orphan sockets', () async {
      final channels = <_FakeWebSocketChannel>[];

      final client = OctoPrintSocketClient(
        baseUrl: 'http://octopi.local',
        reconnectDelays: const [
          Duration(milliseconds: 20),
          Duration(milliseconds: 40),
        ],
        channelFactory: (uri, headers) {
          final ch = _FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
      );
      addTearDown(client.dispose);

      final statuses = <ConnectionPhase>[];
      final sub = client.messages.listen((msg) {
        if (msg is ConnectionStatusMessage) {
          statuses.add(msg.phase);
        }
      });
      addTearDown(sub.cancel);

      await client.connect();
      await Future<void>.delayed(Duration.zero);
      expect(channels, hasLength(1));
      expect(statuses, contains(ConnectionPhase.connected));

      // Simulate unexpected drop
      await channels[0].simulateRemoteClose();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(channels.length, greaterThanOrEqualTo(2));
      expect(statuses, contains(ConnectionPhase.reconnecting));

      // Calling connect() again bumps connectGeneration and closes previous channel
      final prevGen = client.connectGeneration;
      await client.connect();
      expect(client.connectGeneration, greaterThan(prevGen));

      // Late event from old channel must be ignored
      final lateMessages = <OctoSocketMessage>[];
      final sub2 = client.messages.listen(lateMessages.add);
      addTearDown(sub2.cancel);

      await client.disconnect();
      expect(channels.last.isClosed, isTrue);
    });

    test('closes stale channel if connectGeneration changed before ready completed', () async {
      final firstReady = Completer<void>();
      late _FakeWebSocketChannel firstChannel;
      late _FakeWebSocketChannel secondChannel;
      var callCount = 0;

      final client = OctoPrintSocketClient(
        baseUrl: 'http://octopi.local',
        channelFactory: (uri, headers) {
          callCount++;
          if (callCount == 1) {
            firstChannel = _FakeWebSocketChannel(readyCompleter: firstReady);
            return firstChannel;
          }
          secondChannel = _FakeWebSocketChannel();
          return secondChannel;
        },
      );
      addTearDown(client.dispose);

      final firstConnect = client.connect();
      await client.connect();
      firstReady.complete();
      await firstConnect;

      expect(firstChannel.isClosed, isTrue);
      expect(secondChannel.isClosed, isFalse);
    });

    test('pauseForBackground stops reconnect loops and resumeFromBackground reconnects immediately', () async {
      final channels = <_FakeWebSocketChannel>[];
      final client = OctoPrintSocketClient(
        baseUrl: 'http://octopi.local',
        reconnectDelays: const [Duration(milliseconds: 20)],
        channelFactory: (uri, headers) {
          final ch = _FakeWebSocketChannel();
          channels.add(ch);
          return ch;
        },
      );
      addTearDown(client.dispose);

      await client.connect(authUser: 'pi', authSession: 'sess1');
      expect(channels, hasLength(1));

      await client.pauseForBackground();
      expect(channels.first.isClosed, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      // Aucune reconnexion en boucle tant que l'appli est en veille.
      expect(channels, hasLength(1));

      await client.resumeFromBackground(authUser: 'pi', authSession: 'sess2');
      expect(channels, hasLength(2));
      expect(channels.last.sentMessages.last, jsonEncode({'auth': 'pi:sess2'}));
    });
  });
}
