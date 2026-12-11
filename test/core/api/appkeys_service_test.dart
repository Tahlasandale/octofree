import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/api/appkeys_service.dart';

typedef _Handler = Future<ResponseBody> Function(RequestOptions options);

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);

  final _Handler handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('AppKeysService', () {
    test('probe returns true on 204 and false on 404', () async {
      final okAdapter = _MockAdapter((options) async {
        expect(options.uri.toString(), 'http://octopi.local/plugin/appkeys/probe');
        return ResponseBody.fromString('', 204);
      });
      final serviceOk = AppKeysService(httpClientAdapter: okAdapter);
      expect(await serviceOk.probe('http://octopi.local/'), isTrue);

      final notFoundAdapter = _MockAdapter((options) async {
        return ResponseBody.fromString('Not Found', 404);
      });
      final serviceFail = AppKeysService(httpClientAdapter: notFoundAdapter);
      expect(await serviceFail.probe('http://octopi.local'), isFalse);
    });

    test('requestKey posts app name and resolves Location header', () async {
      final adapter = _MockAdapter((options) async {
        expect(options.method, 'POST');
        expect(options.uri.toString(), 'http://octopi.local/plugin/appkeys/request');
        expect(options.data, {'app': 'OctoFree', 'user': 'joseph'});
        return ResponseBody.fromString(
          jsonEncode({'app_token': 'tok123'}),
          201,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            'location': ['/plugin/appkeys/request/tok123'],
          },
        );
      });

      final service = AppKeysService(httpClientAdapter: adapter);
      final uri = await service.requestKey('http://octopi.local', user: 'joseph');
      expect(uri.toString(), 'http://octopi.local/plugin/appkeys/request/tok123');
    });

    test('pollForDecision polls 202 then returns api_key on 200', () async {
      var attempts = 0;
      final adapter = _MockAdapter((options) async {
        attempts++;
        if (attempts < 3) {
          return ResponseBody.fromString('', 202);
        }
        return ResponseBody.fromString(
          jsonEncode({'api_key': 'NEW_GENERATED_KEY_42'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final service = AppKeysService(httpClientAdapter: adapter);
      final key = await service.pollForDecision(
        Uri.parse('http://octopi.local/plugin/appkeys/request/tok123'),
        pollInterval: const Duration(milliseconds: 5),
        timeout: const Duration(seconds: 2),
      );

      expect(key, 'NEW_GENERATED_KEY_42');
      expect(attempts, 3);
    });

    test('pollForDecision throws AppKeysDeniedException on 404', () async {
      final adapter = _MockAdapter((options) async {
        return ResponseBody.fromString('Denied', 404);
      });

      final service = AppKeysService(httpClientAdapter: adapter);
      await expectLater(
        service.pollForDecision(
          Uri.parse('http://octopi.local/plugin/appkeys/request/tok123'),
          pollInterval: const Duration(milliseconds: 5),
          timeout: const Duration(seconds: 1),
        ),
        throwsA(isA<AppKeysDeniedException>()),
      );
    });

    test('pollForDecision throws AppKeysTimeoutException on timeout', () async {
      final adapter = _MockAdapter((options) async {
        return ResponseBody.fromString('', 202);
      });

      final service = AppKeysService(httpClientAdapter: adapter);
      await expectLater(
        service.pollForDecision(
          Uri.parse('http://octopi.local/plugin/appkeys/request/tok123'),
          pollInterval: const Duration(milliseconds: 10),
          timeout: const Duration(milliseconds: 35),
        ),
        throwsA(isA<AppKeysTimeoutException>()),
      );
    });

    test('pollForDecision stops immediately when isCancelled returns true', () async {
      var cancelled = false;
      var attempts = 0;
      final adapter = _MockAdapter((options) async {
        attempts++;
        cancelled = true;
        return ResponseBody.fromString('', 202);
      });

      final service = AppKeysService(httpClientAdapter: adapter);
      await expectLater(
        service.pollForDecision(
          Uri.parse('http://octopi.local/plugin/appkeys/request/tok123'),
          pollInterval: const Duration(milliseconds: 5),
          timeout: const Duration(seconds: 5),
          isCancelled: () => cancelled,
        ),
        throwsA(isA<AppKeysDeniedException>()),
      );
      expect(attempts, 1);
    });
  });
}
