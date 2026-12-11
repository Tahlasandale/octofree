import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

class AppKeysDeniedException implements Exception {
  const AppKeysDeniedException([
    this.message = 'Autorisation refusée ou expirée dans OctoPrint.',
  ]);

  final String message;

  @override
  String toString() => 'AppKeysDeniedException: $message';
}

class AppKeysTimeoutException implements Exception {
  const AppKeysTimeoutException([
    this.message = 'Délai dépassé en attente de validation dans OctoPrint.',
  ]);

  final String message;

  @override
  String toString() => 'AppKeysTimeoutException: $message';
}

class AppKeysUnsupportedException implements Exception {
  const AppKeysUnsupportedException([
    this.message = 'Le plugin Application Keys n\'est pas disponible sur ce serveur OctoPrint.',
  ]);

  final String message;

  @override
  String toString() => 'AppKeysUnsupportedException: $message';
}

class AppKeysService {
  AppKeysService({
    Dio? dio,
    HttpClientAdapter? httpClientAdapter,
  })  : _injectedDio = dio,
        _injectedAdapter = httpClientAdapter;

  final Dio? _injectedDio;
  final HttpClientAdapter? _injectedAdapter;

  Dio _buildDio({
    required Map<String, String> headers,
    required bool allowSelfSignedCert,
  }) {
    if (_injectedDio != null) {
      return _injectedDio;
    }
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        headers: headers,
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    if (_injectedAdapter != null) {
      dio.httpClientAdapter = _injectedAdapter;
    } else if (allowSelfSignedCert) {
      dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () {
          final client = HttpClient();
          client.badCertificateCallback = (_, _, _) => true;
          return client;
        },
      );
    }
    return dio;
  }

  String _normalizeBaseUrl(String rawUrl) {
    var trimmed = rawUrl.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Future<bool> probe(
    String baseUrl, {
    Map<String, String> headers = const {},
    bool allowSelfSignedCert = false,
  }) async {
    final normalized = _normalizeBaseUrl(baseUrl);
    final dio = _buildDio(
      headers: headers,
      allowSelfSignedCert: allowSelfSignedCert,
    );
    try {
      final response = await dio.get<void>(
        '$normalized/plugin/appkeys/probe',
        options: Options(
          headers: headers,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      return response.statusCode == 204;
    } on DioException {
      return false;
    } finally {
      if (_injectedDio == null) {
        dio.close();
      }
    }
  }

  Future<Uri> requestKey(
    String baseUrl, {
    String appName = 'OctoFree',
    String? user,
    Map<String, String> headers = const {},
    bool allowSelfSignedCert = false,
  }) async {
    final normalized = _normalizeBaseUrl(baseUrl);
    final dio = _buildDio(
      headers: headers,
      allowSelfSignedCert: allowSelfSignedCert,
    );
    try {
      final response = await dio.post<dynamic>(
        '$normalized/plugin/appkeys/request',
        data: <String, dynamic>{
          'app': appName,
          if (user != null && user.isNotEmpty) 'user': user,
        },
        options: Options(
          headers: headers,
          validateStatus: (status) => status != null && status < 500,
        ),
      );

      if (response.statusCode == 404) {
        throw const AppKeysUnsupportedException();
      }
      if (response.statusCode == null ||
          response.statusCode! < 200 ||
          response.statusCode! >= 300) {
        throw AppKeysDeniedException(
          'Impossible de demander une clé API (HTTP ${response.statusCode}).',
        );
      }

      final location = response.headers.value('location');
      if (location == null || location.isEmpty) {
        throw const AppKeysDeniedException(
          'En-tête Location manquant dans la réponse OctoPrint.',
        );
      }

      final parsedLocation = Uri.parse(location);
      if (parsedLocation.hasScheme) {
        return parsedLocation;
      }
      return Uri.parse('$normalized/').resolveUri(parsedLocation);
    } finally {
      if (_injectedDio == null) {
        dio.close();
      }
    }
  }

  Future<String> pollForDecision(
    Uri decisionUri, {
    Duration pollInterval = const Duration(seconds: 2),
    Duration timeout = const Duration(minutes: 2),
    bool Function()? isCancelled,
    Map<String, String> headers = const {},
    bool allowSelfSignedCert = false,
  }) async {
    final dio = _buildDio(
      headers: headers,
      allowSelfSignedCert: allowSelfSignedCert,
    );
    final deadline = DateTime.now().add(timeout);

    try {
      while (true) {
        if (isCancelled?.call() ?? false) {
          throw const AppKeysDeniedException('Demande annulée par l\'utilisateur.');
        }

        final response = await dio.get<dynamic>(
          decisionUri.toString(),
          options: Options(
            headers: headers,
            validateStatus: (status) => status != null && status < 500,
          ),
        );

        if (response.statusCode == 200) {
          final data = response.data;
          if (data is Map<String, dynamic>) {
            final apiKey = data['api_key'] as String?;
            if (apiKey != null && apiKey.isNotEmpty) {
              return apiKey;
            }
          }
          throw const AppKeysDeniedException(
            'Clé API absente de la réponse de validation OctoPrint.',
          );
        }

        if (response.statusCode == 404) {
          throw const AppKeysDeniedException();
        }

        if (isCancelled?.call() ?? false) {
          throw const AppKeysDeniedException('Demande annulée par l\'utilisateur.');
        }

        if (DateTime.now().isAfter(deadline)) {
          throw const AppKeysTimeoutException();
        }

        await Future<void>.delayed(pollInterval);

        if (isCancelled?.call() ?? false) {
          throw const AppKeysDeniedException('Demande annulée par l\'utilisateur.');
        }
        if (DateTime.now().isAfter(deadline)) {
          throw const AppKeysTimeoutException();
        }
      }
    } finally {
      if (_injectedDio == null) {
        dio.close();
      }
    }
  }
}
