import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/gcode/gcode_layer_index.dart';
import 'package:octofree/core/gcode/gcode_layer_painter.dart';

void main() {
  const samplePrevLayer = GcodeLayer(
    index: 1,
    zHeight: 0.2,
    startByte: 0,
    endByte: 100,
    segments: [
      GcodeSegment(
        x1: 10,
        y1: 10,
        x2: 110,
        y2: 10,
        byteOffset: 50,
        isExtrusion: true,
      ),
    ],
  );

  const sampleCurrentLayer = GcodeLayer(
    index: 2,
    zHeight: 0.4,
    startByte: 100,
    endByte: 300,
    segments: [
      GcodeSegment(
        x1: 10,
        y1: 10,
        x2: 50,
        y2: 10,
        byteOffset: 150,
        isExtrusion: true,
      ),
      GcodeSegment(
        x1: 50,
        y1: 10,
        x2: 50,
        y2: 50,
        byteOffset: 200,
        isExtrusion: false,
      ),
      GcodeSegment(
        x1: 50,
        y1: 50,
        x2: 110,
        y2: 110,
        byteOffset: 250,
        isExtrusion: true,
      ),
    ],
  );

  GcodeLayerPainter buildPainter({
    GcodeLayer? currentLayer = sampleCurrentLayer,
    GcodeLayer? previousLayer = samplePrevLayer,
    int? currentFilePos = 175,
    double bedWidthMm = 220.0,
    double bedDepthMm = 220.0,
    bool bedOriginCenter = false,
    bool showTravelMoves = false,
  }) {
    return GcodeLayerPainter(
      currentLayer: currentLayer,
      previousLayer: previousLayer,
      currentFilePos: currentFilePos,
      bedWidthMm: bedWidthMm,
      bedDepthMm: bedDepthMm,
      bedOriginCenter: bedOriginCenter,
      printedColor: Colors.blue,
      remainingColor: Colors.grey,
      previousLayerColor: Colors.black26,
      bedGridColor: Colors.black12,
      nozzleColor: Colors.red,
      showTravelMoves: showTravelMoves,
    );
  }

  group('GcodeLayerPainter - coordinate mapping', () {
    test('inverts Y axis for standard bottom-left origin bed', () {
      final painter = buildPainter(
        bedWidthMm: 200,
        bedDepthMm: 200,
        bedOriginCenter: false,
      );
      const canvasSize = Size(216, 216); // with 8px padding -> 200x200 bed rect

      final origin = painter.mmToCanvas(0, 0, canvasSize);
      final topRight = painter.mmToCanvas(200, 200, canvasSize);

      expect(origin.dx, lessThan(topRight.dx));
      // Y is inverted: y=0mm is at bottom (higher canvas Y), y=200mm is at top
      expect(origin.dy, greaterThan(topRight.dy));
    });

    test('centers (0, 0) when bedOriginCenter is true', () {
      final painter = buildPainter(
        bedWidthMm: 200,
        bedDepthMm: 200,
        bedOriginCenter: true,
      );
      const canvasSize = Size(240, 240);

      final center = painter.mmToCanvas(0, 0, canvasSize);
      final north = painter.mmToCanvas(0, 50, canvasSize);
      final east = painter.mmToCanvas(50, 0, canvasSize);

      expect(center.dx, closeTo(120, 1e-6));
      expect(center.dy, closeTo(120, 1e-6));
      expect(north.dy, lessThan(center.dy));
      expect(east.dx, greaterThan(center.dx));
    });
  });

  group('GcodeLayerPainter - shouldRepaint', () {
    test('returns false for identical configuration and true on changes', () {
      final a = buildPainter();
      final b = buildPainter();
      expect(a.shouldRepaint(b), isFalse);

      expect(a.shouldRepaint(buildPainter(currentFilePos: 260)), isTrue);
      expect(a.shouldRepaint(buildPainter(currentFilePos: null)), isTrue);
      expect(a.shouldRepaint(buildPainter(bedOriginCenter: true)), isTrue);
      expect(a.shouldRepaint(buildPainter(showTravelMoves: true)), isTrue);
      expect(a.shouldRepaint(buildPainter(previousLayer: null)), isTrue);
      expect(a.shouldRepaint(buildPainter(currentLayer: null)), isTrue);
    });
  });

  group('GcodeLayerPainter - canvas & widget rendering', () {
    test('paints safely on zero size and normal size without throwing', () {
      final painter = buildPainter(showTravelMoves: true);

      final recorderZero = ui.PictureRecorder();
      painter.paint(Canvas(recorderZero), Size.zero);
      recorderZero.endRecording().dispose();

      final recorderLive = ui.PictureRecorder();
      painter.paint(Canvas(recorderLive), const Size(300, 300));
      recorderLive.endRecording().dispose();

      final manualPainter = buildPainter(currentFilePos: null);
      final recorderManual = ui.PictureRecorder();
      manualPainter.paint(Canvas(recorderManual), const Size(300, 300));
      recorderManual.endRecording().dispose();
    });

    testWidgets('renders inside CustomPaint in live and manual inspection modes', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 320,
              child: CustomPaint(
                painter: buildPainter(
                  currentFilePos: 175,
                  showTravelMoves: true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(CustomPaint), findsWidgets);

      // Switch to manual inspection mode (currentFilePos == null)
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 320,
              child: CustomPaint(
                painter: buildPainter(
                  currentFilePos: null,
                  bedOriginCenter: true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(CustomPaint), findsWidgets);

      // Switch to empty/null layers (bed grid only)
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 320,
              child: CustomPaint(
                painter: buildPainter(
                  currentLayer: null,
                  previousLayer: null,
                  currentFilePos: null,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(CustomPaint), findsWidgets);
    });

    test('auto-centers and fits coordinates exceeding configured bed bounds without clipping', () {
      const painter = GcodeLayerPainter(
        bedWidthMm: 220,
        bedDepthMm: 220,
        bedOriginCenter: false,
        boundsMinX: -80,
        boundsMaxX: 250,
        boundsMinY: -40,
        boundsMaxY: 245,
      );

      const canvasSize = Size(300, 300);
      final pMin = painter.mmToCanvas(-80, -40, canvasSize);
      final pMax = painter.mmToCanvas(250, 245, canvasSize);

      expect(pMin.dx, greaterThanOrEqualTo(8.0));
      expect(pMin.dy, lessThanOrEqualTo(292.0));
      expect(pMax.dx, lessThanOrEqualTo(292.0));
      expect(pMax.dy, greaterThanOrEqualTo(8.0));
    });

    test(
        'keeps the configured bed readable when a small part exceeds '
        'the configured bed', () {
      const painter = GcodeLayerPainter(
        bedWidthMm: 220,
        bedDepthMm: 220,
        bedOriginCenter: false,
        boundsMinX: 230,
        boundsMaxX: 260,
        boundsMinY: 20,
        boundsMaxY: 50,
      );

      const canvasSize = Size(300, 300);
      final bedOrigin = painter.mmToCanvas(0, 0, canvasSize);
      final bedFarCorner = painter.mmToCanvas(220, 220, canvasSize);
      final partMin = painter.mmToCanvas(230, 20, canvasSize);
      final partMax = painter.mmToCanvas(260, 50, canvasSize);

      // Le plateau configuré doit rester entièrement visible et référencé :
      // l'origine du plateau ne doit jamais sortir du cadre.
      expect(bedOrigin.dx, greaterThanOrEqualTo(8.0));
      expect(bedOrigin.dy, lessThanOrEqualTo(292.0));
      expect(bedFarCorner.dx, lessThanOrEqualTo(292.0));
      expect(bedFarCorner.dy, greaterThanOrEqualTo(8.0));
      expect(partMin.dx, greaterThanOrEqualTo(8.0));
      expect(partMax.dx, lessThanOrEqualTo(292.0));
    });

    test('anchors the bed at the padding edge when bounds fit inside the bed',
        () {
      const painter = GcodeLayerPainter(
        bedWidthMm: 200,
        bedDepthMm: 200,
        bedOriginCenter: false,
        boundsMinX: 10,
        boundsMaxX: 190,
        boundsMinY: 10,
        boundsMaxY: 190,
      );

      const canvasSize = Size(216, 216);
      final bedOrigin = painter.mmToCanvas(0, 0, canvasSize);
      final bedFarCorner = painter.mmToCanvas(200, 200, canvasSize);

      expect(bedOrigin.dx, closeTo(8.0, 1e-6));
      expect(bedOrigin.dy, closeTo(208.0, 1e-6));
      expect(bedFarCorner.dx, closeTo(208.0, 1e-6));
      expect(bedFarCorner.dy, closeTo(8.0, 1e-6));
    });

    test('keeps (0, 0) centered for a centered-origin bed with overflow', () {
      const painter = GcodeLayerPainter(
        bedWidthMm: 220,
        bedDepthMm: 220,
        bedOriginCenter: true,
        boundsMinX: -150,
        boundsMaxX: 150,
        boundsMinY: -150,
        boundsMaxY: 150,
      );

      const canvasSize = Size(300, 300);
      final center = painter.mmToCanvas(0, 0, canvasSize);
      final bedCorner = painter.mmToCanvas(-110, -110, canvasSize);
      final partCorner = painter.mmToCanvas(150, 150, canvasSize);

      expect(center.dx, closeTo(150.0, 1e-6));
      expect(center.dy, closeTo(150.0, 1e-6));
      expect(bedCorner.dx, greaterThanOrEqualTo(8.0));
      expect(partCorner.dx, lessThanOrEqualTo(292.0));
      expect(partCorner.dy, greaterThanOrEqualTo(8.0));
    });
  });
}
