import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/gcode/gcode_3d_painter.dart';
import 'package:octofree/core/gcode/gcode_layer_index.dart';

const _layer1 = GcodeLayer(
  index: 1,
  zHeight: 0.2,
  startByte: 0,
  endByte: 100,
  segments: [
    GcodeSegment(
      x1: 10,
      y1: 10,
      x2: 90,
      y2: 10,
      byteOffset: 10,
      isExtrusion: true,
    ),
    GcodeSegment(
      x1: 90,
      y1: 10,
      x2: 90,
      y2: 90,
      byteOffset: 20,
      isExtrusion: true,
    ),
    GcodeSegment(
      x1: 90,
      y1: 90,
      x2: 10,
      y2: 90,
      byteOffset: 30,
      isExtrusion: false,
    ),
  ],
);

const _layer2 = GcodeLayer(
  index: 2,
  zHeight: 0.4,
  startByte: 100,
  endByte: 200,
  segments: [
    GcodeSegment(
      x1: 10,
      y1: 10,
      x2: 90,
      y2: 90,
      byteOffset: 110,
      isExtrusion: true,
    ),
  ],
);

const _index = GcodeLayerIndex(
  layers: [_layer1, _layer2],
  minX: 10,
  maxX: 90,
  minY: 10,
  maxY: 90,
  totalBytes: 200,
);

Gcode3dPainter buildPainter({
  double yawRad = 0,
  double pitchRad = 0,
  double zoom = 1,
  List<GcodeSegment3d>? segments,
}) {
  return Gcode3dPainter(
    segments: segments ?? Gcode3dPainter.sampleExtrusionSegments(_index),
    minX: _index.minX,
    maxX: _index.maxX,
    minY: _index.minY,
    maxY: _index.maxY,
    zMax: 50,
    bedWidthMm: 220,
    bedDepthMm: 220,
    yawRad: yawRad,
    pitchRad: pitchRad,
    zoom: zoom,
  );
}

void main() {
  group('sampleExtrusionSegments', () {
    test('keeps only extrusion segments and stamps layer Z', () {
      final sampled = Gcode3dPainter.sampleExtrusionSegments(_index);

      expect(sampled, hasLength(3));
      expect(sampled[0].z1, 0.2);
      expect(sampled[0].z2, 0.2);
      expect(sampled[2].z1, 0.4);
      expect(sampled[2].x1, 10);
      expect(sampled[2].y2, 90);
    });

    test('caps the segment count with a regular stride', () {
      final manyLayer = GcodeLayer(
        index: 1,
        zHeight: 0.2,
        startByte: 0,
        endByte: 1000,
        segments: [
          for (var i = 0; i < 100; i++)
            GcodeSegment(
              x1: i.toDouble(),
              y1: 0,
              x2: i + 1.0,
              y2: 0,
              byteOffset: i,
              isExtrusion: true,
            ),
        ],
      );
      final manyIndex = GcodeLayerIndex(
        layers: [manyLayer],
        minX: 0,
        maxX: 100,
        minY: 0,
        maxY: 0,
        totalBytes: 1000,
      );

      final sampled = Gcode3dPainter.sampleExtrusionSegments(
        manyIndex,
        maxSegments: 10,
      );

      expect(sampled, hasLength(10));
      expect(sampled.first.x1, 0);
      expect(sampled.last.x1, 90);
    });

    test('returns empty for an empty index', () {
      expect(
        Gcode3dPainter.sampleExtrusionSegments(GcodeLayerIndex.empty),
        isEmpty,
      );
    });

    test('preserves complete continuous layers on multi-layer cap including first and last', () {
      final layers = List.generate(
        10,
        (li) => GcodeLayer(
          index: li + 1,
          zHeight: (li + 1) * 0.2,
          startByte: li * 100,
          endByte: (li + 1) * 100,
          segments: [
            for (var s = 0; s < 5; s++)
              GcodeSegment(
                x1: s.toDouble(),
                y1: 0,
                x2: s + 1.0,
                y2: 0,
                byteOffset: li * 100 + s,
                isExtrusion: true,
              ),
          ],
        ),
      );
      final multiIndex = GcodeLayerIndex(
        layers: layers,
        minX: 0,
        maxX: 5,
        minY: 0,
        maxY: 5,
        totalBytes: 1000,
      );

      final sampled = Gcode3dPainter.sampleExtrusionSegments(
        multiIndex,
        maxSegments: 20,
      );
      final zHeights = sampled.map((s) => s.z1).toSet();

      // Garde 1re et dernière couche complètes (5 segments chacune, zéro trou).
      expect(zHeights, contains(closeTo(0.2, 1e-6)));
      expect(zHeights, contains(closeTo(2.0, 1e-6)));
      expect(sampled.where((s) => (s.z1 - 0.2).abs() < 1e-6), hasLength(5));
      expect(sampled.where((s) => (s.z1 - 2.0).abs() < 1e-6), hasLength(5));
      expect(sampled.length, lessThanOrEqualTo(20));
    });
  });

  group('Gcode3dPainter - projection', () {
    test('maps the object center to the canvas center', () {
      final painter = buildPainter();
      const canvasSize = Size(200, 200);

      final center = painter.mm3dToCanvas(50, 50, 25, canvasSize);
      expect(center.dx, closeTo(100, 1e-6));
      expect(center.dy, closeTo(100, 1e-6));
    });

    test('front view: X grows right and Z grows up', () {
      final painter = buildPainter();
      const canvasSize = Size(200, 200);

      final right = painter.mm3dToCanvas(80, 50, 25, canvasSize);
      final center = painter.mm3dToCanvas(50, 50, 25, canvasSize);
      final top = painter.mm3dToCanvas(50, 50, 45, canvasSize);

      expect(right.dx, greaterThan(center.dx));
      expect(top.dy, lessThan(center.dy));
    });

    test('top view: Y grows up on screen', () {
      final painter = buildPainter(pitchRad: 1.5707963267948966);
      const canvasSize = Size(200, 200);

      final north = painter.mm3dToCanvas(50, 80, 25, canvasSize);
      final south = painter.mm3dToCanvas(50, 20, 25, canvasSize);

      expect(north.dy, lessThan(south.dy));
    });

    test('zoom doubles the offset from the canvas center', () {
      const canvasSize = Size(200, 200);
      final zoom1 = buildPainter(zoom: 1);
      final zoom2 = buildPainter(zoom: 2);

      final p1 = zoom1.mm3dToCanvas(90, 50, 25, canvasSize);
      final p2 = zoom2.mm3dToCanvas(90, 50, 25, canvasSize);

      final offset1 = (p1.dx - 100).abs();
      final offset2 = (p2.dx - 100).abs();
      expect(offset1, greaterThan(0));
      expect(offset2, closeTo(offset1 * 2, 1e-6));
    });
  });

  group('Gcode3dPainter - painting', () {
    test('paints safely on zero size and with segments', () {
      final painter = buildPainter(yawRad: -0.6, pitchRad: 0.95, zoom: 1.4);

      final recorderZero = ui.PictureRecorder();
      painter.paint(Canvas(recorderZero), Size.zero);
      recorderZero.endRecording().dispose();

      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), const Size(300, 220));
      recorder.endRecording().dispose();
    });

    test('shouldRepaint follows view and segment changes', () {
      final a = buildPainter();
      final b = buildPainter();
      expect(a.shouldRepaint(b), isFalse);
      expect(a.shouldRepaint(buildPainter(yawRad: 0.5)), isTrue);
      expect(a.shouldRepaint(buildPainter(pitchRad: 0.5)), isTrue);
      expect(a.shouldRepaint(buildPainter(zoom: 2)), isTrue);
      expect(
        a.shouldRepaint(buildPainter(segments: const <GcodeSegment3d>[])),
        isTrue,
      );
    });
  });
}
