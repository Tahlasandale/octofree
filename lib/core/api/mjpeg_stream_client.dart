import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

class MjpegStreamClient {
  MjpegStreamClient({
    Dio? dio,
    HttpClientAdapter? httpClientAdapter,
    this.maxFrameBytes = 10 * 1024 * 1024,
  })  : _injectedDio = dio,
        _injectedAdapter = httpClientAdapter;

  final Dio? _injectedDio;
  final HttpClientAdapter? _injectedAdapter;
  final int maxFrameBytes;

  CancelToken? _activeCancelToken;
  Dio? _ownedDio;
  bool _disposed = false;

  /// Parses a raw multipart MJPEG byte stream into complete JPEG frames
  /// delimited by SOI (0xFF 0xD8) and EOI (0xFF 0xD9), with memory overflow
  /// protection via [maxFrameBytes].
  static Stream<Uint8List> parseFrames(
    Stream<List<int>> byteStream, {
    int maxFrameBytes = 10 * 1024 * 1024,
  }) async* {
    final buffer = BytesBuilder(copy: false);
    var inFrame = false;
    var prevByte = -1;

    await for (final chunk in byteStream) {
      for (var i = 0; i < chunk.length; i++) {
        final byte = chunk[i] & 0xFF;

        if (!inFrame) {
          if (prevByte == 0xFF && byte == 0xD8) {
            inFrame = true;
            buffer.clear();
            buffer.addByte(0xFF);
            buffer.addByte(0xD8);
            prevByte = -1;
          } else {
            prevByte = byte;
          }
          continue;
        }

        buffer.addByte(byte);

        if (buffer.length > maxFrameBytes) {
          // Drop corrupted oversized frame and reset scanner.
          buffer.clear();
          inFrame = false;
          prevByte = byte;
          continue;
        }

        if (prevByte == 0xFF && byte == 0xD9) {
          yield buffer.takeBytes();
          inFrame = false;
          prevByte = -1;
        } else {
          prevByte = byte;
        }
      }
    }
  }

  Stream<Uint8List> connect(
    String url, {
    Map<String, String> headers = const {},
    bool allowSelfSignedCert = false,
  }) {
    disconnect();
    if (_disposed) {
      return const Stream<Uint8List>.empty();
    }

    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    late final StreamController<Uint8List> controller;
    StreamSubscription<Uint8List>? frameSub;

    controller = StreamController<Uint8List>(
      onListen: () async {
        final dio = _resolveDio(allowSelfSignedCert: allowSelfSignedCert);
        try {
          final response = await dio.get<ResponseBody>(
            url,
            cancelToken: cancelToken,
            options: Options(
              headers: headers,
              responseType: ResponseType.stream,
              receiveTimeout: Duration.zero,
            ),
          );

          final body = response.data;
          if (body == null) {
            if (!controller.isClosed) {
              await controller.close();
            }
            return;
          }

          frameSub = parseFrames(
            body.stream,
            maxFrameBytes: maxFrameBytes,
          ).listen(
            (frame) {
              if (!controller.isClosed) {
                controller.add(frame);
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              if (!cancelToken.isCancelled && !controller.isClosed) {
                controller.addError(error, stackTrace);
              }
            },
            onDone: () {
              if (!controller.isClosed) {
                unawaited(controller.close());
              }
            },
            cancelOnError: false,
          );
        } on DioException catch (e, st) {
          if (CancelToken.isCancel(e) || cancelToken.isCancelled) {
            if (!controller.isClosed) {
              await controller.close();
            }
            return;
          }
          if (!controller.isClosed) {
            controller.addError(e, st);
            await controller.close();
          }
        } catch (e, st) {
          if (!cancelToken.isCancelled && !controller.isClosed) {
            controller.addError(e, st);
            await controller.close();
          }
        }
      },
      onCancel: () async {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('MJPEG stream cancelled');
        }
        await Future<void>.delayed(Duration.zero);
        await frameSub?.cancel();
        frameSub = null;
      },
    );

    return controller.stream;
  }

  Dio _resolveDio({required bool allowSelfSignedCert}) {
    if (_injectedDio != null) {
      return _injectedDio;
    }
    _ownedDio?.close(force: true);
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: Duration.zero,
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
    _ownedDio = dio;
    return dio;
  }

  void disconnect() {
    final token = _activeCancelToken;
    _activeCancelToken = null;
    if (token != null && !token.isCancelled) {
      token.cancel('MJPEG client disconnected');
    }
  }

  void dispose() {
    _disposed = true;
    disconnect();
    _ownedDio?.close(force: true);
    _ownedDio = null;
  }
}
