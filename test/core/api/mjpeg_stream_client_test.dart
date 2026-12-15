import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/api/mjpeg_stream_client.dart';

class _StreamHttpAdapter implements HttpClientAdapter {
  _StreamHttpAdapter(this.streamController);

  final StreamController<Uint8List> streamController;
  bool cancelled = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    cancelFuture?.whenComplete(() {
      cancelled = true;
      if (!streamController.isClosed) {
        streamController.close();
      }
    });
    return ResponseBody(
      streamController.stream,
      200,
      headers: {
        Headers.contentTypeHeader: ['multipart/x-mixed-replace; boundary=frame'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('MjpegStreamClient.parseFrames', () {
    test('extracts multiple JPEG frames even when SOI/EOI markers are split across chunks', () async {
      final frame1 = <int>[0xFF, 0xD8, 0x11, 0x22, 0x33, 0xFF, 0xD9];
      final frame2 = <int>[0xFF, 0xD8, 0xAA, 0xBB, 0xCC, 0xDD, 0xFF, 0xD9];

      final header1 = utf8.encode('--frame\r\nContent-Type: image/jpeg\r\n\r\n');
      final header2 = utf8.encode('\r\n--frame\r\nContent-Type: image/jpeg\r\n\r\n');

      // Intentionally split right in the middle of SOI (0xFF | 0xD8) and EOI (0xFF | 0xD9)
      final chunks = <List<int>>[
        [...header1, 0xFF],
        [0xD8, 0x11, 0x22],
        [0x33, 0xFF],
        [0xD9, ...header2, 0xFF, 0xD8, 0xAA],
        [0xBB, 0xCC, 0xDD, 0xFF, 0xD9],
      ];

      final frames = await MjpegStreamClient.parseFrames(Stream.fromIterable(chunks)).toList();

      expect(frames, hasLength(2));
      expect(frames[0], Uint8List.fromList(frame1));
      expect(frames[1], Uint8List.fromList(frame2));
    });

    test('protects against memory overflow on corrupted oversized frame and recovers on next SOI', () async {
      final oversizedGarbage = <int>[0xFF, 0xD8, ...List<int>.filled(64, 0x42)];
      final validFrame = <int>[0xFF, 0xD8, 0x01, 0x02, 0xFF, 0xD9];

      final frames = await MjpegStreamClient.parseFrames(
        Stream.fromIterable([oversizedGarbage, validFrame]),
        maxFrameBytes: 32,
      ).toList();

      expect(frames, hasLength(1));
      expect(frames.single, Uint8List.fromList(validFrame));
    });
  });

  group('MjpegStreamClient.connect', () {
    test('streams parsed frames and cancels CancelToken immediately on disconnect', () async {
      final controller = StreamController<Uint8List>();
      final adapter = _StreamHttpAdapter(controller);
      final client = MjpegStreamClient(httpClientAdapter: adapter);
      addTearDown(client.dispose);

      final frames = <Uint8List>[];
      final firstFrameReceived = Completer<void>();
      final sub = client
          .connect(
            'http://octopi.local/webcam/?action=stream',
            headers: const {'X-Api-Key': 'KEY'},
          )
          .listen((f) {
            frames.add(f);
            if (!firstFrameReceived.isCompleted) {
              firstFrameReceived.complete();
            }
          });

      final frame = Uint8List.fromList([0xFF, 0xD8, 0x10, 0x20, 0xFF, 0xD9]);
      controller.add(frame);

      await firstFrameReceived.future.timeout(const Duration(seconds: 2));
      expect(frames, hasLength(1));
      expect(frames.single, frame);

      await sub.cancel();
      client.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(adapter.cancelled, isTrue);
    });
  });
}
