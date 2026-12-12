import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/api/octoprint_rest_client.dart';
import 'package:octofree/core/models/models.dart';

typedef _AdapterHandler = Future<ResponseBody> Function(
  RequestOptions options,
  Stream<Uint8List>? requestStream,
);

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.handler);

  final _AdapterHandler handler;
  final List<RequestOptions> capturedRequests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    capturedRequests.add(options);
    return handler(options, requestStream);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...?headers,
    },
  );
}

void main() {
  const baseProfile = PrinterProfile(
    id: 'p1',
    name: 'Ender 3',
    baseUrl: 'http://octopi.local:5000/',
    basicAuthUsername: 'admin',
    customHeaders: {'X-Tailscale-Tag': 'printer'},
  );

  group('OctoPrintRestClient headers & config', () {
    test('configures X-Api-Key, Basic Auth, custom headers, and Tailscale timeouts', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        return _jsonResponse({
          'api': '0.1',
          'server': '1.10.2',
          'text': 'OctoPrint 1.10.2',
        });
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'SECRET_API_KEY',
        basicAuthPassword: 'secret-password',
        httpClientAdapter: adapter,
      );

      final version = await client.fetchVersion();
      expect(version.api, '0.1');
      expect(version.server, '1.10.2');
      expect(version.text, 'OctoPrint 1.10.2');

      expect(adapter.capturedRequests, hasLength(1));
      final req = adapter.capturedRequests.single;
      expect(req.baseUrl, 'http://octopi.local:5000');
      expect(req.path, '/api/version');
      expect(req.connectTimeout, const Duration(seconds: 10));
      expect(req.receiveTimeout, const Duration(seconds: 20));
      expect(req.headers['X-Api-Key'], 'SECRET_API_KEY');
      expect(
        req.headers['Authorization'],
        'Basic ${base64Encode(utf8.encode('admin:secret-password'))}',
      );
      expect(req.headers['X-Tailscale-Tag'], 'printer');
    });

    test('resolves relative webcam URLs in fetchSettings', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        return _jsonResponse({
          'appearance': {'name': 'Atelier'},
          'webcam': {
            'streamUrl': '/webcam/?action=stream',
            'snapshotUrl': 'webcam/?action=snapshot',
            'flipH': true,
            'flipV': false,
            'rotate90': true,
          },
        });
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      final settings = await client.fetchSettings();
      expect(
        settings.webcamStreamUrl,
        'http://octopi.local:5000/webcam/?action=stream',
      );
      expect(
        settings.webcamSnapshotUrl,
        'http://octopi.local:5000/webcam/?action=snapshot',
      );
      expect(settings.webcamFlipH, isTrue);
      expect(settings.webcamFlipV, isFalse);
      expect(settings.webcamRotate90, isTrue);
      expect(settings.appearanceName, 'Atelier');
    });

    test('keeps absolute webcam URLs untouched in fetchSettings', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        return _jsonResponse({
          'webcam': {
            'streamUrl': 'http://192.168.1.50:8080/?action=stream',
            'snapshotUrl': 'https://cam.example.com/snap.jpg',
          },
        });
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      final settings = await client.fetchSettings();
      expect(settings.webcamStreamUrl, 'http://192.168.1.50:8080/?action=stream');
      expect(settings.webcamSnapshotUrl, 'https://cam.example.com/snap.jpg');
    });
  });

  group('OctoPrintRestClient connection & auth', () {
    test('fetchConnection, connectPrinter, disconnectPrinter', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        if (options.method == 'GET' && options.path == '/api/connection') {
          return _jsonResponse({
            'current': {
              'state': 'Operational',
              'port': '/dev/ttyUSB0',
              'baudrate': 115200,
              'printerProfile': '_default',
            },
            'options': {
              'ports': ['/dev/ttyUSB0', 'AUTO'],
              'baudrates': [115200, 250000],
            },
          });
        }
        return ResponseBody.fromString('', 204);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      final conn = await client.fetchConnection();
      expect(conn.state, 'Operational');
      expect(conn.port, '/dev/ttyUSB0');
      expect(conn.baudrate, 115200);
      expect(conn.availablePorts, ['/dev/ttyUSB0', 'AUTO']);

      await client.connectPrinter(port: '/dev/ttyUSB0', baudrate: 250000);
      await client.disconnectPrinter();

      expect(adapter.capturedRequests[1].method, 'POST');
      expect(adapter.capturedRequests[1].data, {
        'command': 'connect',
        'port': '/dev/ttyUSB0',
        'baudrate': 250000,
      });
      expect(adapter.capturedRequests[2].data, {'command': 'disconnect'});
    });

    test('passiveLogin returns (name, session) record for websocket auth', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        expect(options.path, '/api/login');
        expect(options.data, {'passive': true});
        return _jsonResponse({
          'name': 'joseph',
          'session': 'sess_123456',
          'active': true,
        });
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      final result = await client.passiveLogin();
      expect(result, isNotNull);
      expect(result!.$1, 'joseph');
      expect(result.$2, 'sess_123456');
    });

    test('passiveLogin returns null when session is missing', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        return _jsonResponse({'name': null, 'session': null});
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      expect(await client.passiveLogin(), isNull);
    });
  });

  group('OctoPrintRestClient printer, job, controls & gcode', () {
    test('fetchPrinterState and fetchJobState parse models properly', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        if (options.path == '/api/printer') {
          return _jsonResponse({
            'state': {
              'text': 'Printing',
              'flags': {
                'operational': true,
                'printing': true,
                'paused': false,
                'ready': false,
                'error': false,
                'closedOrError': false,
              },
            },
            'temperature': {
              'tool0': {'actual': 205.4, 'target': 205.0},
              'bed': {'actual': 60.1, 'target': 60.0},
            },
          });
        }
        if (options.path == '/api/job') {
          return _jsonResponse({
            'state': 'Printing',
            'job': {
              'file': {
                'name': 'benchy.gcode',
                'path': 'benchy.gcode',
                'origin': 'local',
                'size': 204800,
              },
              'estimatedPrintTime': 3600.0,
            },
            'progress': {
              'completion': 42.5,
              'filepos': 87040,
              'printTime': 1500,
              'printTimeLeft': 2100,
            },
          });
        }
        return ResponseBody.fromString('', 404);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      final printerState = await client.fetchPrinterState();
      expect(printerState.stateText, 'Printing');
      expect(printerState.flags.printing, isTrue);
      expect(printerState.currentTemps?.tool0.actual, 205.4);
      expect(printerState.currentTemps?.bed.target, 60.0);

      final jobResult = await client.fetchJobState();
      expect(jobResult.state, 'Printing');
      expect(jobResult.job.fileName, 'benchy.gcode');
      expect(jobResult.job.completion, 42.5);
      expect(jobResult.job.filePos, 87040);
    });

    test('sends job, temperature, jog, home, extrude, feedrate, flowrate and gcode commands', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        return ResponseBody.fromString('', 204);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      await client.sendJobCommand('pause', action: 'toggle');
      await client.setToolTarget(210);
      await client.setBedTarget(60);
      await client.jog(x: 10, y: -5, z: 0.2);
      await client.home(['x', 'y']);
      await client.extrude(15);
      await client.setFeedrate(110);
      await client.setFlowrate(95);
      await client.sendGcodeCommands(['M114', 'G28']);

      expect(adapter.capturedRequests, hasLength(9));
      expect(adapter.capturedRequests[0].path, '/api/job');
      expect(adapter.capturedRequests[0].data, {'command': 'pause', 'action': 'toggle'});

      expect(adapter.capturedRequests[1].path, '/api/printer/tool');
      expect(adapter.capturedRequests[1].data, {
        'command': 'target',
        'targets': {'tool0': 210.0},
      });

      expect(adapter.capturedRequests[2].path, '/api/printer/bed');
      expect(adapter.capturedRequests[2].data, {'command': 'target', 'target': 60.0});

      expect(adapter.capturedRequests[3].path, '/api/printer/printhead');
      expect(adapter.capturedRequests[3].data, {
        'command': 'jog',
        'x': 10.0,
        'y': -5.0,
        'z': 0.2,
      });

      expect(adapter.capturedRequests[4].path, '/api/printer/printhead');
      expect(adapter.capturedRequests[4].data, {
        'command': 'home',
        'axes': ['x', 'y'],
      });

      expect(adapter.capturedRequests[5].path, '/api/printer/tool');
      expect(adapter.capturedRequests[5].data, {
        'command': 'extrude',
        'amount': 15.0,
      });

      expect(adapter.capturedRequests[6].path, '/api/printer/printhead');
      expect(adapter.capturedRequests[6].data, {
        'command': 'feedrate',
        'factor': 110,
      });

      expect(adapter.capturedRequests[7].path, '/api/printer/tool');
      expect(adapter.capturedRequests[7].data, {
        'command': 'flowrate',
        'factor': 95,
      });

      expect(adapter.capturedRequests[8].path, '/api/printer/command');
      expect(adapter.capturedRequests[8].data, {
        'commands': ['M114', 'G28'],
      });
    });
  });

  group('OctoPrintRestClient files, downloads, system & snapshots', () {
    test('fetchFiles, selectAndPrintFile, deleteFile, downloadGcodeContent', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        if (options.method == 'GET' && options.path == '/api/files') {
          return _jsonResponse({
            'files': [
              {
                'name': 'benchy.gcode',
                'path': 'prints/benchy.gcode',
                'origin': 'local',
                'type': 'machinecode',
                'size': 12345,
                'refs': {
                  'download': 'http://octopi.local:5000/downloads/files/local/prints/benchy.gcode',
                },
              },
            ],
          });
        }
        if (options.method == 'GET' &&
            options.uri.path == '/downloads/files/local/prints/benchy.gcode') {
          return ResponseBody.fromString('G28\nG1 X10 Y10 E1.0\n', 200);
        }
        return ResponseBody.fromString('', 204);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      final files = await client.fetchFiles(recursive: true);
      expect(files, hasLength(1));
      expect(files.first.name, 'benchy.gcode');
      expect(files.first.path, 'prints/benchy.gcode');
      expect(adapter.capturedRequests.first.queryParameters['recursive'], true);

      await client.selectAndPrintFile('local', 'prints/benchy.gcode', print: true);
      expect(adapter.capturedRequests[1].path, '/api/files/local/prints/benchy.gcode');
      expect(adapter.capturedRequests[1].data, {'command': 'select', 'print': true});

      await client.deleteFile('local', 'prints/benchy.gcode');
      expect(adapter.capturedRequests[2].method, 'DELETE');
      expect(adapter.capturedRequests[2].path, '/api/files/local/prints/benchy.gcode');

      final gcode = await client.downloadGcodeContent('/downloads/files/local/prints/benchy.gcode');
      expect(gcode, contains('G1 X10 Y10 E1.0'));
    });

    test('shutdownServerWithPassword verifies /api/login then posts core/shutdown', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        if (options.method == 'POST' && options.path == '/api/login') {
          return _jsonResponse({'name': 'pi', 'active': true, 'admin': true});
        }
        if (options.method == 'POST' &&
            options.path == '/api/system/commands/core/shutdown') {
          return ResponseBody.fromString('', 204);
        }
        return ResponseBody.fromString('', 404);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      await client.shutdownServerWithPassword(
        username: 'pi',
        password: 'secret',
      );

      expect(adapter.capturedRequests, hasLength(2));
      expect(adapter.capturedRequests[0].path, '/api/login');
      expect(adapter.capturedRequests[0].data, {
        'user': 'pi',
        'pass': 'secret',
        'remember': false,
      });
      expect(
        adapter.capturedRequests[1].path,
        '/api/system/commands/core/shutdown',
      );
    });

    test('shutdownServerWithPassword aborts on 403 login failure without calling shutdown', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        if (options.method == 'POST' && options.path == '/api/login') {
          return ResponseBody.fromString('Forbidden', 403);
        }
        return ResponseBody.fromString('', 204);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      await expectLater(
        () => client.shutdownServerWithPassword(
          username: 'pi',
          password: 'wrong',
        ),
        throwsA(isA<OctoPrintApiException>().having((e) => e.isAuthError, 'isAuthError', isTrue)),
      );
      expect(adapter.capturedRequests, hasLength(1));
      expect(adapter.capturedRequests.first.path, '/api/login');
    });

    test('uploadGcodeFile sends multipart form data', () async {
      final tmpDir = Directory.systemTemp.createTempSync('octofree_upload_test');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final tmpFile = File('${tmpDir.path}/cube.gcode')..writeAsStringSync('G28\n');

      final adapter = _FakeHttpClientAdapter((options, requestStream) async {
        if (requestStream != null) {
          await requestStream.drain<void>();
        }
        return _jsonResponse({'done': true}, statusCode: 201);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      await client.uploadGcodeFile(tmpFile.path, 'cube.gcode');
      expect(adapter.capturedRequests.single.method, 'POST');
      expect(adapter.capturedRequests.single.path, '/api/files/local');
    });

    test('fetchSystemCommands, executeSystemCommand, fetchSnapshotBytes', () async {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0x01, 0x02, 0xFF, 0xD9]);
      final adapter = _FakeHttpClientAdapter((options, _) async {
        if (options.path == '/api/system/commands') {
          return _jsonResponse({
            'core': [
              {
                'name': 'Restart OctoPrint',
                'action': 'restart',
                'source': 'core',
                'confirm': 'Really restart?',
              },
            ],
            'custom': [
              {
                'name': 'LED On',
                'action': 'led_on',
                'source': 'custom',
              },
            ],
          });
        }
        if (options.path == '/api/system/commands/core/restart') {
          return ResponseBody.fromString('', 204);
        }
        if (options.uri.path == '/webcam/') {
          return ResponseBody.fromBytes(jpegBytes, 200);
        }
        return ResponseBody.fromString('', 404);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      final cmds = await client.fetchSystemCommands();
      expect(cmds, hasLength(2));
      expect(cmds.first.action, 'restart');
      expect(cmds.first.source, 'core');
      expect(cmds.last.action, 'led_on');

      await client.executeSystemCommand('core', 'restart');
      expect(adapter.capturedRequests[1].method, 'POST');
      expect(adapter.capturedRequests[1].path, '/api/system/commands/core/restart');

      final snap = await client.fetchSnapshotBytes('/webcam/?action=snapshot');
      expect(snap, jpegBytes);
    });

    test('fetchTimelapses, setTimelapseConfig, and deleteTimelapse', () async {
      final adapter = _FakeHttpClientAdapter((options, _) async {
        if (options.method == 'GET' && options.path == '/api/timelapse') {
          return _jsonResponse({
            'config': {'type': 'zchange', 'interval': 15},
            'files': [
              {
                'name': 'benchy_20261212.mp4',
                'size': '12.4MB',
                'bytes': 13002342,
                'date': '2026-12-12 10:30:00',
                'url': '/downloads/timelapse/benchy_20261212.mp4',
              },
            ],
          });
        }
        if (options.method == 'POST' && options.path == '/api/timelapse') {
          return _jsonResponse({
            'config': {'type': 'timed', 'interval': 15},
            'files': [],
          });
        }
        return ResponseBody.fromString('', 204);
      });

      final client = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter,
      );

      final data = await client.fetchTimelapses();
      expect(data.type, 'zchange');
      expect(data.intervalSeconds, 15);
      expect(data.files, hasLength(1));
      expect(
        data.files.first.url,
        'http://octopi.local:5000/downloads/timelapse/benchy_20261212.mp4',
      );

      final updated = await client.setTimelapseConfig(
        type: 'timed',
        intervalSeconds: 15,
      );
      expect(updated.type, 'timed');
      expect(adapter.capturedRequests[1].data, {
        'type': 'timed',
        'interval': 15,
        'save': true,
      });

      await client.deleteTimelapse('benchy_20261212.mp4');
      expect(adapter.capturedRequests[2].method, 'DELETE');
      expect(
        adapter.capturedRequests[2].path,
        '/api/timelapse/benchy_20261212.mp4',
      );
    });
  });

  group('OctoPrintRestClient error handling', () {
    test('maps 401/403 and 409 to OctoPrintApiException flags', () async {
      final adapter403 = _FakeHttpClientAdapter((options, _) async {
        return ResponseBody.fromString('Invalid API key', 403);
      });
      final client403 = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'BAD',
        httpClientAdapter: adapter403,
      );

      await expectLater(
        client403.fetchVersion(),
        throwsA(
          isA<OctoPrintApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.isAuthError, 'isAuthError', isTrue),
        ),
      );

      final adapter409 = _FakeHttpClientAdapter((options, _) async {
        return ResponseBody.fromString('Printer is not operational', 409);
      });
      final client409 = OctoPrintRestClient(
        profile: baseProfile,
        apiKey: 'KEY',
        httpClientAdapter: adapter409,
      );

      await expectLater(
        client409.fetchPrinterState(),
        throwsA(
          isA<OctoPrintApiException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having((e) => e.isConflict, 'isConflict', isTrue),
        ),
      );
    });
  });
}
