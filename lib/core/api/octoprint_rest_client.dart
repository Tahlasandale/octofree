import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:octofree/core/models/models.dart';

class OctoPrintApiException implements Exception {
  const OctoPrintApiException({
    required this.message,
    this.statusCode,
    this.isTimeout = false,
  });

  final String message;
  final int? statusCode;
  final bool isTimeout;

  bool get isAuthError => statusCode == 401 || statusCode == 403;
  bool get isConflict => statusCode == 409;

  @override
  String toString() => statusCode != null
      ? 'OctoPrintApiException($statusCode): $message'
      : 'OctoPrintApiException: $message';
}

class OctoVersionInfo {
  const OctoVersionInfo({
    required this.api,
    required this.server,
    required this.text,
  });

  final String api;
  final String server;
  final String text;

  factory OctoVersionInfo.fromJson(Map<String, dynamic> json) {
    return OctoVersionInfo(
      api: (json['api'] as String?) ?? '',
      server: (json['server'] as String?) ?? '',
      text: (json['text'] as String?) ?? '',
    );
  }
}

class OctoServerSettings {
  const OctoServerSettings({
    this.webcamStreamUrl,
    this.webcamSnapshotUrl,
    this.webcamFlipH = false,
    this.webcamFlipV = false,
    this.webcamRotate90 = false,
    this.appearanceName,
  });

  final String? webcamStreamUrl;
  final String? webcamSnapshotUrl;
  final bool webcamFlipH;
  final bool webcamFlipV;
  final bool webcamRotate90;
  final String? appearanceName;
}

class OctoPrinterStateResult {
  const OctoPrinterStateResult({
    required this.stateText,
    required this.flags,
    this.currentTemps,
    this.tempHistory = const [],
  });

  final String stateText;
  final PrinterFlags flags;
  final TemperatureSample? currentTemps;
  final List<TemperatureSample> tempHistory;
}

class OctoJobResult {
  const OctoJobResult({
    required this.state,
    required this.job,
  });

  final String state;
  final JobState job;
}

class OctoSystemCommand {
  const OctoSystemCommand({
    required this.name,
    required this.action,
    required this.source,
    this.confirm,
    this.resource,
  });

  final String name;
  final String action;
  final String source;
  final String? confirm;
  final String? resource;

  factory OctoSystemCommand.fromJson(
    Map<String, dynamic> json, {
    required String defaultSource,
  }) {
    return OctoSystemCommand(
      name: (json['name'] as String?) ?? (json['action'] as String?) ?? '',
      action: (json['action'] as String?) ?? '',
      source: (json['source'] as String?) ?? defaultSource,
      confirm: json['confirm'] as String?,
      resource: json['resource'] as String?,
    );
  }
}

enum TimelapseSortBy { date, duration }

class OctoTimelapseFile {
  const OctoTimelapseFile({
    required this.name,
    this.sizeText,
    this.bytes,
    this.dateText,
    this.url,
    this.durationSeconds,
  });

  final String name;
  final String? sizeText;
  final int? bytes;
  final String? dateText;
  final String? url;
  final double? durationSeconds;

  factory OctoTimelapseFile.fromJson(
    Map<String, dynamic> json, {
    String? Function(String?)? urlResolver,
  }) {
    final rawUrl = json['url'] as String?;
    return OctoTimelapseFile(
      name: (json['name'] as String?) ?? '',
      sizeText: json['size'] as String?,
      bytes: (json['bytes'] as num?)?.toInt(),
      dateText: json['date'] as String?,
      url: urlResolver != null ? urlResolver(rawUrl) : rawUrl,
      durationSeconds: (json['duration'] as num?)?.toDouble(),
    );
  }
}

/// Extrait une [DateTime] depuis le champ `date` d'OctoPrint (ex. `"2026-12-15 16:42"`,
/// `"15/12/2026 16:42"`) ou, en secours, depuis le suffixe `_YYYYMMDDHHMMSS.` du nom de fichier.
DateTime? parseTimelapseDate(String? dateText, {String? fallbackName}) {
  final raw = dateText?.trim();
  if (raw != null && raw.isNotEmpty) {
    final iso = DateTime.tryParse(raw);
    if (iso != null) return iso;

    final dmy = RegExp(
      r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
    ).firstMatch(raw);
    if (dmy != null) {
      final first = int.parse(dmy.group(1)!);
      final second = int.parse(dmy.group(2)!);
      final year = int.parse(dmy.group(3)!);
      final hour = int.tryParse(dmy.group(4) ?? '') ?? 0;
      final minute = int.tryParse(dmy.group(5) ?? '') ?? 0;
      final sec = int.tryParse(dmy.group(6) ?? '') ?? 0;
      // Si le second nombre dépasse 12, c'est du MM/DD/YYYY (locale EN OctoPrint)
      final month = second > 12 ? first : second;
      final day = second > 12 ? second : first;
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return DateTime(year, month, day, hour, minute, sec);
      }
    }
  }

  if (fallbackName != null) {
    final stamp = RegExp(
      r'(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})',
    ).firstMatch(fallbackName);
    if (stamp != null) {
      return DateTime(
        int.parse(stamp.group(1)!),
        int.parse(stamp.group(2)!),
        int.parse(stamp.group(3)!),
        int.parse(stamp.group(4)!),
        int.parse(stamp.group(5)!),
        int.parse(stamp.group(6)!),
      );
    }
  }
  return null;
}

/// Retourne la taille en octets d'un timelapse (`bytes` ou parsing de `sizeText`).
int parseTimelapseSizeBytes(OctoTimelapseFile file) {
  if (file.bytes != null) return file.bytes!;
  final raw = file.sizeText?.trim().toUpperCase();
  if (raw == null || raw.isEmpty) return 0;
  final m = RegExp(r'([\d.,]+)\s*(B|KB|KIB|MB|MIB|GB|GIB)?').firstMatch(raw);
  if (m == null) return 0;
  final numVal = double.tryParse(m.group(1)!.replaceAll(',', '.')) ?? 0;
  final unit = m.group(2) ?? 'B';
  switch (unit) {
    case 'KB':
    case 'KIB':
      return (numVal * 1024).round();
    case 'MB':
    case 'MIB':
      return (numVal * 1024 * 1024).round();
    case 'GB':
    case 'GIB':
      return (numVal * 1024 * 1024 * 1024).round();
    default:
      return numVal.round();
  }
}

/// Trie une liste de timelapses par date ou par durée (durée explicite si présente,
/// sinon taille en octets proportionnelle à la durée à bitrate constant).
List<OctoTimelapseFile> sortTimelapseFiles(
  List<OctoTimelapseFile> files, {
  required TimelapseSortBy sortBy,
  required bool descending,
}) {
  final sorted = List<OctoTimelapseFile>.of(files);
  sorted.sort((a, b) {
    int cmp;
    switch (sortBy) {
      case TimelapseSortBy.date:
        final da = parseTimelapseDate(a.dateText, fallbackName: a.name);
        final db = parseTimelapseDate(b.dateText, fallbackName: b.name);
        if (da != null && db != null) {
          cmp = da.compareTo(db);
        } else if (da != null) {
          cmp = 1;
        } else if (db != null) {
          cmp = -1;
        } else {
          cmp = (a.dateText ?? a.name).compareTo(b.dateText ?? b.name);
        }
      case TimelapseSortBy.duration:
        if (a.durationSeconds != null && b.durationSeconds != null) {
          cmp = a.durationSeconds!.compareTo(b.durationSeconds!);
        } else {
          cmp = parseTimelapseSizeBytes(a).compareTo(parseTimelapseSizeBytes(b));
        }
    }
    if (cmp == 0) {
      cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }
    return descending ? -cmp : cmp;
  });
  return sorted;
}

class OctoTimelapseData {
  const OctoTimelapseData({
    this.type = 'off',
    this.intervalSeconds = 10,
    this.files = const [],
  });

  final String type;
  final int intervalSeconds;
  final List<OctoTimelapseFile> files;
}

class OctoPrintRestClient {
  OctoPrintRestClient({
    required this.profile,
    required this.apiKey,
    this.basicAuthPassword,
    Dio? dio,
    HttpClientAdapter? httpClientAdapter,
  }) : _ownsDio = dio == null {
    final headers = buildAuthHeaders();
    final options = BaseOptions(
      baseUrl: profile.normalizedBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 30),
      headers: headers,
    );

    if (dio != null) {
      _dio = dio;
      _dio.options = _dio.options.copyWith(
        baseUrl: options.baseUrl,
        connectTimeout: options.connectTimeout,
        receiveTimeout: options.receiveTimeout,
        sendTimeout: options.sendTimeout,
        headers: {..._dio.options.headers, ...headers},
      );
    } else {
      _dio = Dio(options);
    }

    if (httpClientAdapter != null) {
      _dio.httpClientAdapter = httpClientAdapter;
    } else if (_ownsDio && profile.allowSelfSignedCert) {
      _dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () {
          final client = HttpClient();
          client.badCertificateCallback = (_, _, _) => true;
          return client;
        },
      );
    }
  }

  final PrinterProfile profile;
  final String apiKey;
  final String? basicAuthPassword;
  late final Dio _dio;
  final bool _ownsDio;

  Map<String, String> buildAuthHeaders() {
    final headers = <String, String>{
      ...profile.customHeaders,
    };
    if (apiKey.isNotEmpty) {
      headers['X-Api-Key'] = apiKey;
    }
    final user = profile.basicAuthUsername;
    if (user != null && user.isNotEmpty && basicAuthPassword != null) {
      final token = base64Encode(utf8.encode('$user:$basicAuthPassword'));
      headers['Authorization'] = 'Basic $token';
    }
    return headers;
  }

  String? resolveUrl(String? rawUrl) {
    if (rawUrl == null) return null;
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null && parsed.hasScheme) {
      return trimmed;
    }
    final base = Uri.parse('${profile.normalizedBaseUrl}/');
    return base.resolve(trimmed).toString();
  }

  Future<OctoVersionInfo> fetchVersion() async {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>('/api/version');
      return OctoVersionInfo.fromJson(response.data ?? const {});
    });
  }

  Future<OctoServerSettings> fetchSettings() async {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>('/api/settings');
      final data = response.data ?? const <String, dynamic>{};
      final webcam = data['webcam'] as Map<String, dynamic>? ?? const {};
      final appearance = data['appearance'] as Map<String, dynamic>? ?? const {};

      return OctoServerSettings(
        webcamStreamUrl: resolveUrl(webcam['streamUrl'] as String?),
        webcamSnapshotUrl: resolveUrl(webcam['snapshotUrl'] as String?),
        webcamFlipH: (webcam['flipH'] as bool?) ?? false,
        webcamFlipV: (webcam['flipV'] as bool?) ?? false,
        webcamRotate90: (webcam['rotate90'] as bool?) ?? false,
        appearanceName: appearance['name'] as String?,
      );
    });
  }

  Future<SerialConnectionInfo> fetchConnection() async {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>('/api/connection');
      return SerialConnectionInfo.fromJson(response.data ?? const {});
    });
  }

  Future<void> connectPrinter({
    String? port,
    int? baudrate,
    String? printerProfile,
    bool? save,
    bool? autoconnect,
  }) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/connection',
        data: <String, dynamic>{
          'command': 'connect',
          'port': ?port,
          'baudrate': ?baudrate,
          'printerProfile': ?printerProfile,
          'save': ?save,
          'autoconnect': ?autoconnect,
        },
      );
    });
  }

  Future<void> disconnectPrinter() async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/connection',
        data: const {'command': 'disconnect'},
      );
    });
  }

  Future<(String name, String session)?> passiveLogin() async {
    return _guard(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/login',
        data: const {'passive': true},
      );
      final data = response.data ?? const <String, dynamic>{};
      final name = data['name'] as String?;
      final session = data['session'] as String?;
      if (name == null || name.isEmpty || session == null || session.isEmpty) {
        return null;
      }
      return (name, session);
    });
  }

  Future<OctoPrinterStateResult> fetchPrinterState({
    bool includeHistory = false,
    int? historyLimit,
  }) async {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/printer',
        queryParameters: <String, dynamic>{
          if (includeHistory) 'history': true,
          'limit': ?historyLimit,
        },
      );
      final data = response.data ?? const <String, dynamic>{};
      final stateMap = data['state'] as Map<String, dynamic>? ?? const {};
      final tempMap = data['temperature'] as Map<String, dynamic>?;

      TemperatureSample? currentTemps;
      final tempHistory = <TemperatureSample>[];
      if (tempMap != null) {
        if (tempMap.containsKey('tool0') || tempMap.containsKey('bed')) {
          currentTemps = TemperatureSample.fromOctoPrintMap(tempMap);
        }
        final rawHistory = tempMap['history'] as List?;
        if (rawHistory != null) {
          for (final item in rawHistory.whereType<Map<String, dynamic>>()) {
            tempHistory.add(TemperatureSample.fromOctoPrintMap(item));
          }
        }
      }

      return OctoPrinterStateResult(
        stateText: (stateMap['text'] as String?) ?? 'Inconnu',
        flags: PrinterFlags.fromJson(
          stateMap['flags'] as Map<String, dynamic>?,
        ),
        currentTemps: currentTemps,
        tempHistory: tempHistory,
      );
    });
  }

  Future<OctoJobResult> fetchJobState() async {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>('/api/job');
      final data = response.data ?? const <String, dynamic>{};
      return OctoJobResult(
        state: (data['state'] as String?) ?? 'Inconnu',
        job: JobState.fromJson(
          data['job'] as Map<String, dynamic>?,
          data['progress'] as Map<String, dynamic>?,
        ),
      );
    });
  }

  Future<void> sendJobCommand(String command, {String? action}) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/job',
        data: <String, dynamic>{
          'command': command,
          'action': ?action,
        },
      );
    });
  }

  Future<void> setToolTarget(double temp, {String tool = 'tool0'}) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/printer/tool',
        data: {
          'command': 'target',
          'targets': {tool: temp},
        },
      );
    });
  }

  Future<void> setBedTarget(double temp) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/printer/bed',
        data: {
          'command': 'target',
          'target': temp,
        },
      );
    });
  }

  Future<void> jog({double? x, double? y, double? z, int? speed}) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/printer/printhead',
        data: <String, dynamic>{
          'command': 'jog',
          'x': ?x,
          'y': ?y,
          'z': ?z,
          'speed': ?speed,
        },
      );
    });
  }

  Future<void> home(List<String> axes) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/printer/printhead',
        data: {
          'command': 'home',
          'axes': axes,
        },
      );
    });
  }

  Future<void> extrude(double amountMm, {int? speed}) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/printer/tool',
        data: <String, dynamic>{
          'command': 'extrude',
          'amount': amountMm,
          'speed': ?speed,
        },
      );
    });
  }

  Future<void> setFeedrate(int percent) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/printer/printhead',
        data: {
          'command': 'feedrate',
          'factor': percent,
        },
      );
    });
  }

  Future<void> setFlowrate(int percent) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/printer/tool',
        data: {
          'command': 'flowrate',
          'factor': percent,
        },
      );
    });
  }

  Future<void> sendGcodeCommands(List<String> commands) async {
    return _guard(() async {
      await _dio.post<void>(
        '/api/printer/command',
        data: {'commands': commands},
      );
    });
  }

  Future<List<OctoFile>> fetchFiles({bool recursive = true}) async {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/files',
        queryParameters: {'recursive': recursive},
      );
      final data = response.data ?? const <String, dynamic>{};
      final rawFiles = data['files'] as List? ?? const [];
      return rawFiles
          .whereType<Map<String, dynamic>>()
          .map(OctoFile.fromJson)
          .toList();
    });
  }

  Future<void> selectAndPrintFile(
    String origin,
    String path, {
    bool print = true,
  }) async {
    return _guard(() async {
      final encodedPath = _encodeFilePath(path);
      await _dio.post<void>(
        '/api/files/$origin/$encodedPath',
        data: {'command': 'select', 'print': print},
      );
    });
  }

  Future<void> deleteFile(String origin, String path) async {
    return _guard(() async {
      final encodedPath = _encodeFilePath(path);
      await _dio.delete<void>('/api/files/$origin/$encodedPath');
    });
  }

  Future<void> uploadGcodeFile(
    String filePath,
    String fileName, {
    String location = 'local',
    bool select = false,
    bool print = false,
    void Function(int sent, int total)? onProgress,
  }) async {
    return _guard(() async {
      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(filePath, filename: fileName),
        'select': select.toString(),
        'print': print.toString(),
      });
      await _dio.post<void>(
        '/api/files/$location',
        data: formData,
        onSendProgress: onProgress,
      );
    });
  }

  Future<String> downloadGcodeContent(String downloadUrlOrPath) async {
    return _guard(() async {
      final resolved = resolveUrl(downloadUrlOrPath) ?? downloadUrlOrPath;
      final response = await _dio.get<String>(
        resolved,
        options: Options(responseType: ResponseType.plain),
      );
      return response.data ?? '';
    });
  }

  Future<List<OctoSystemCommand>> fetchSystemCommands() async {
    return _guard(() async {
      final response =
          await _dio.get<Map<String, dynamic>>('/api/system/commands');
      final data = response.data ?? const <String, dynamic>{};
      final result = <OctoSystemCommand>[];

      for (final sourceKey in const ['core', 'custom']) {
        final rawList = data[sourceKey] as List? ?? const [];
        for (final item in rawList.whereType<Map<String, dynamic>>()) {
          result.add(
            OctoSystemCommand.fromJson(item, defaultSource: sourceKey),
          );
        }
      }
      return result;
    });
  }

  Future<void> executeSystemCommand(String source, String action) async {
    return _guard(() async {
      await _dio.post<void>('/api/system/commands/$source/$action');
    });
  }

  /// Vérifie les identifiants OctoPrint via `POST /api/login` (`user` + `pass`).
  /// Lève [OctoPrintApiException] (403/401) si le mot de passe ou l'utilisateur est invalide.
  Future<void> verifyLogin({
    required String username,
    required String password,
  }) async {
    return _guard(() async {
      await _dio.post<Map<String, dynamic>>(
        '/api/login',
        data: <String, dynamic>{
          'user': username,
          'pass': password,
          'remember': false,
        },
      );
    });
  }

  /// Vérifie le mot de passe OctoPrint puis exécute `POST /api/system/commands/core/shutdown`.
  Future<void> shutdownServerWithPassword({
    required String username,
    required String password,
  }) async {
    await verifyLogin(username: username, password: password);
    await executeSystemCommand('core', 'shutdown');
  }

  Future<OctoTimelapseData> fetchTimelapses() async {
    return _guard(() async {
      final response =
          await _dio.get<Map<String, dynamic>>('/api/timelapse');
      return _parseTimelapseData(response.data ?? const {});
    });
  }

  Future<OctoTimelapseData> setTimelapseConfig({
    required String type,
    int? intervalSeconds,
    bool save = true,
  }) async {
    return _guard(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/timelapse',
        data: <String, dynamic>{
          'type': type,
          'interval': ?intervalSeconds,
          'save': save,
        },
      );
      return _parseTimelapseData(response.data ?? const {});
    });
  }

  Future<void> deleteTimelapse(String filename) async {
    return _guard(() async {
      await _dio.delete<void>(
        '/api/timelapse/${Uri.encodeComponent(filename)}',
      );
    });
  }

  OctoTimelapseData _parseTimelapseData(Map<String, dynamic> data) {
    final config = data['config'] as Map<String, dynamic>? ?? const {};
    final rawFiles = data['files'] as List? ?? const [];
    return OctoTimelapseData(
      type: (config['type'] as String?) ?? 'off',
      intervalSeconds: (config['interval'] as num?)?.toInt() ?? 10,
      files: rawFiles
          .whereType<Map<String, dynamic>>()
          .map((item) => OctoTimelapseFile.fromJson(item, urlResolver: resolveUrl))
          .toList(),
    );
  }

  Future<Uint8List> fetchSnapshotBytes(String snapshotUrl) async {
    return _guard(() async {
      final resolved = resolveUrl(snapshotUrl) ?? snapshotUrl;
      final response = await _dio.get<List<int>>(
        resolved,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (bytes == null) {
        return Uint8List(0);
      }
      return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    });
  }

  void close({bool force = false}) {
    if (_ownsDio) {
      _dio.close(force: force);
    }
  }

  String _encodeFilePath(String path) {
    final trimmed = path.startsWith('/') ? path.substring(1) : path;
    return trimmed.split('/').map(Uri.encodeComponent).join('/');
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on DioException catch (e) {
      throw _mapDioException(e);
    }
  }

  OctoPrintApiException _mapDioException(DioException e) {
    final code = e.response?.statusCode;
    final isTimeout = e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout;

    if (isTimeout) {
      return const OctoPrintApiException(
        message: 'Délai de connexion dépassé vers OctoPrint.',
        isTimeout: true,
      );
    }
    if (code == 401 || code == 403) {
      return OctoPrintApiException(
        statusCode: code,
        message: 'Authentification refusée par OctoPrint (clé API ou identifiants invalides).',
      );
    }
    if (code == 409) {
      return OctoPrintApiException(
        statusCode: code,
        message: 'Action impossible : l\'imprimante n\'est pas dans un état compatible.',
      );
    }
    final serverMsg = e.response?.data?.toString();
    return OctoPrintApiException(
      statusCode: code,
      message: (serverMsg != null && serverMsg.isNotEmpty)
          ? serverMsg
          : (e.message ?? 'Erreur réseau OctoPrint.'),
    );
  }
}
