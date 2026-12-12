import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import 'gcode_layer_index.dart';

/// 2D layer-by-layer G-code preview painter with inverted Y bed coordinates,
/// previous-layer watermark, live progress split, and nozzle position dot.
class GcodeLayerPainter extends CustomPainter {
  const GcodeLayerPainter({
    this.currentLayer,
    this.previousLayer,
    this.currentFilePos,
    this.bedWidthMm = 220.0,
    this.bedDepthMm = 220.0,
    this.bedOriginCenter = false,
    this.printedColor = const Color(0xFF1A73E8),
    this.remainingColor = const Color(0x669AA0A6),
    this.previousLayerColor = const Color(0x3380868B),
    this.bedGridColor = const Color(0x2E80868B),
    this.nozzleColor = const Color(0xFFEA4335),
    this.showTravelMoves = false,
    this.boundsMinX,
    this.boundsMaxX,
    this.boundsMinY,
    this.boundsMaxY,
  });

  final GcodeLayer? currentLayer;
  final GcodeLayer? previousLayer;
  final int? currentFilePos;
  final double bedWidthMm;
  final double bedDepthMm;
  final bool bedOriginCenter;
  final Color printedColor;
  final Color remainingColor;
  final Color previousLayerColor;
  final Color bedGridColor;
  final Color nozzleColor;
  final bool showTravelMoves;
  final double? boundsMinX;
  final double? boundsMaxX;
  final double? boundsMinY;
  final double? boundsMaxY;

  static const double _padding = 8.0;

  ({
    Rect bedRect,
    double scale,
    double originMinX,
    double originMinY,
    double viewWidthMm,
    double viewDepthMm,
    bool isAutoCentered,
  }) _computeLayout(Size size) {
    final availW = math.max(0.0, size.width - _padding * 2);
    final availH = math.max(0.0, size.height - _padding * 2);
    if (availW <= 0 || availH <= 0 || bedWidthMm <= 0 || bedDepthMm <= 0) {
      return (
        bedRect: Rect.zero,
        scale: 0.0,
        originMinX: 0.0,
        originMinY: 0.0,
        viewWidthMm: bedWidthMm,
        viewDepthMm: bedDepthMm,
        isAutoCentered: false,
      );
    }

    var originMinX = bedOriginCenter ? -bedWidthMm / 2.0 : 0.0;
    var originMinY = bedOriginCenter ? -bedDepthMm / 2.0 : 0.0;
    var viewW = bedWidthMm;
    var viewD = bedDepthMm;
    var isAutoCentered = bedOriginCenter;

    if (boundsMinX != null &&
        boundsMaxX != null &&
        boundsMinY != null &&
        boundsMaxY != null &&
        boundsMaxX! >= boundsMinX! &&
        boundsMaxY! >= boundsMinY!) {
      final minX = boundsMinX!;
      final maxX = boundsMaxX!;
      final minY = boundsMinY!;
      final maxY = boundsMaxY!;

      final overflowsBed = minX < originMinX ||
          maxX > originMinX + viewW ||
          minY < originMinY ||
          maxY > originMinY + viewD;

      if (overflowsBed) {
        // Si la pièce dépasse du plateau configuré (ex. origine centrée, plateau 235/256/300
        // ou ligne de purge), on recentre automatiquement autour de la pièce avec marge.
        final contentW = math.max(10.0, maxX - minX);
        final contentD = math.max(10.0, maxY - minY);
        viewW = math.max(bedWidthMm, contentW * 1.12);
        viewD = math.max(bedDepthMm, contentD * 1.12);
        final centerX = (minX + maxX) / 2.0;
        final centerY = (minY + maxY) / 2.0;
        originMinX = centerX - viewW / 2.0;
        originMinY = centerY - viewD / 2.0;
        isAutoCentered = true;
      }
    }

    final scale = math.min(availW / viewW, availH / viewD);
    final bedPixelW = viewW * scale;
    final bedPixelH = viewD * scale;
    final left = (size.width - bedPixelW) / 2.0;
    final top = (size.height - bedPixelH) / 2.0;

    return (
      bedRect: Rect.fromLTWH(left, top, bedPixelW, bedPixelH),
      scale: scale,
      originMinX: originMinX,
      originMinY: originMinY,
      viewWidthMm: viewW,
      viewDepthMm: viewD,
      isAutoCentered: isAutoCentered,
    );
  }

  /// Converts printer bed millimeter coordinates `(xMm, yMm)` into canvas
  /// coordinates with the Y axis inverted so Y=0 is at the front/bottom.
  Offset mmToCanvas(double xMm, double yMm, Size size) {
    final layout = _computeLayout(size);
    if (layout.scale <= 0) {
      return Offset.zero;
    }
    return _mmToCanvasFast(
      xMm,
      yMm,
      layout.bedRect,
      layout.scale,
      layout.originMinX,
      layout.originMinY,
      layout.viewDepthMm,
    );
  }

  Offset _mmToCanvasFast(
    double xMm,
    double yMm,
    Rect bedRect,
    double scale,
    double originMinX,
    double originMinY,
    double viewDepthMm,
  ) {
    final px = bedRect.left + (xMm - originMinX) * scale;
    final py = bedRect.top + (viewDepthMm - (yMm - originMinY)) * scale;
    return Offset(px, py);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final layout = _computeLayout(size);
    if (layout.scale <= 0 || layout.bedRect.isEmpty) {
      return;
    }

    final bedRect = layout.bedRect;
    final scale = layout.scale;

    _drawBedGrid(
      canvas,
      bedRect,
      scale,
      viewWidthMm: layout.viewWidthMm,
      viewDepthMm: layout.viewDepthMm,
      centered: layout.isAutoCentered,
    );

    canvas.save();
    canvas.clipRect(bedRect);

    final extrusionWidth = (scale * 0.45).clamp(1.0, 2.8);

    // 1. Previous layer watermark
    if (previousLayer != null && previousLayer!.segments.isNotEmpty) {
      final prevPath = Path();
      for (final seg in previousLayer!.segments) {
        if (!seg.isExtrusion) continue;
        final p1 = _mmToCanvasFast(
          seg.x1,
          seg.y1,
          bedRect,
          scale,
          layout.originMinX,
          layout.originMinY,
          layout.viewDepthMm,
        );
        final p2 = _mmToCanvasFast(
          seg.x2,
          seg.y2,
          bedRect,
          scale,
          layout.originMinX,
          layout.originMinY,
          layout.viewDepthMm,
        );
        prevPath
          ..moveTo(p1.dx, p1.dy)
          ..lineTo(p2.dx, p2.dy);
      }
      final prevPaint = Paint()
        ..color = previousLayerColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, extrusionWidth * 0.85)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(prevPath, prevPaint);
    }

    // 2. Current layer
    final layer = currentLayer;
    if (layer != null && layer.segments.isNotEmpty) {
      final filePos = currentFilePos;
      final printedPath = Path();
      final remainingPath = Path();
      final travelPath = showTravelMoves ? Path() : null;

      Offset? nozzlePos;

      for (final seg in layer.segments) {
        final p1 = _mmToCanvasFast(
          seg.x1,
          seg.y1,
          bedRect,
          scale,
          layout.originMinX,
          layout.originMinY,
          layout.viewDepthMm,
        );
        final p2 = _mmToCanvasFast(
          seg.x2,
          seg.y2,
          bedRect,
          scale,
          layout.originMinX,
          layout.originMinY,
          layout.viewDepthMm,
        );

        if (!seg.isExtrusion) {
          if (travelPath != null) {
            travelPath
              ..moveTo(p1.dx, p1.dy)
              ..lineTo(p2.dx, p2.dy);
          }
          if (filePos != null && seg.byteOffset <= filePos) {
            nozzlePos = p2;
          }
          continue;
        }

        if (filePos == null || seg.byteOffset <= filePos) {
          printedPath
            ..moveTo(p1.dx, p1.dy)
            ..lineTo(p2.dx, p2.dy);
          if (filePos != null) {
            nozzlePos = p2;
          }
        } else {
          remainingPath
            ..moveTo(p1.dx, p1.dy)
            ..lineTo(p2.dx, p2.dy);
        }
      }

      if (travelPath != null) {
        final travelPaint = Paint()
          ..color = remainingColor.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(travelPath, travelPaint);
      }

      if (filePos != null) {
        final remainingPaint = Paint()
          ..color = remainingColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = extrusionWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawPath(remainingPath, remainingPaint);
      }

      final printedPaint = Paint()
        ..color = printedColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = extrusionWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(printedPath, printedPaint);

      if (nozzlePos != null) {
        _drawNozzle(canvas, nozzlePos);
      }
    }

    canvas.restore();
  }

  void _drawBedGrid(
    Canvas canvas,
    Rect bedRect,
    double scale, {
    required double viewWidthMm,
    required double viewDepthMm,
    required bool centered,
  }) {
    final maxDim = math.max(viewWidthMm, viewDepthMm);
    final stepMm = maxDim <= 150 ? 10.0 : 20.0;

    final minorPaint = Paint()
      ..color = bedGridColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    final borderPaint = Paint()
      ..color = bedGridColor.withValues(
        alpha: math.min(1.0, bedGridColor.a * 1.8 + 0.12),
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    if (centered) {
      final halfW = viewWidthMm / 2.0;
      final halfH = viewDepthMm / 2.0;

      for (var x = stepMm; x < halfW; x += stepMm) {
        final pxPos = bedRect.left + (halfW + x) * scale;
        final pxNeg = bedRect.left + (halfW - x) * scale;
        canvas.drawLine(
          Offset(pxPos, bedRect.top),
          Offset(pxPos, bedRect.bottom),
          minorPaint,
        );
        canvas.drawLine(
          Offset(pxNeg, bedRect.top),
          Offset(pxNeg, bedRect.bottom),
          minorPaint,
        );
      }
      for (var y = stepMm; y < halfH; y += stepMm) {
        final pyPos = bedRect.top + (halfH - y) * scale;
        final pyNeg = bedRect.top + (halfH + y) * scale;
        canvas.drawLine(
          Offset(bedRect.left, pyPos),
          Offset(bedRect.right, pyPos),
          minorPaint,
        );
        canvas.drawLine(
          Offset(bedRect.left, pyNeg),
          Offset(bedRect.right, pyNeg),
          minorPaint,
        );
      }

      // Emphasized center crosshair axes (X=0, Y=0)
      canvas.drawLine(
        Offset(bedRect.center.dx, bedRect.top),
        Offset(bedRect.center.dx, bedRect.bottom),
        borderPaint,
      );
      canvas.drawLine(
        Offset(bedRect.left, bedRect.center.dy),
        Offset(bedRect.right, bedRect.center.dy),
        borderPaint,
      );
    } else {
      for (var x = stepMm; x < viewWidthMm; x += stepMm) {
        final px = bedRect.left + x * scale;
        canvas.drawLine(
          Offset(px, bedRect.top),
          Offset(px, bedRect.bottom),
          minorPaint,
        );
      }
      for (var y = stepMm; y < viewDepthMm; y += stepMm) {
        final py = bedRect.top + (viewDepthMm - y) * scale;
        canvas.drawLine(
          Offset(bedRect.left, py),
          Offset(bedRect.right, py),
          minorPaint,
        );
      }
    }

    canvas.drawRect(bedRect, borderPaint);
  }

  void _drawNozzle(Canvas canvas, Offset center) {
    final haloPaint = Paint()
      ..color = nozzleColor.withValues(alpha: 0.28)
      ..style = PaintingStyle.fill;
    final corePaint = Paint()
      ..color = nozzleColor
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, 7.0, haloPaint);
    canvas.drawCircle(center, 3.5, corePaint);
  }

  @override
  bool shouldRepaint(covariant GcodeLayerPainter oldDelegate) {
    return currentLayer != oldDelegate.currentLayer ||
        previousLayer != oldDelegate.previousLayer ||
        currentFilePos != oldDelegate.currentFilePos ||
        bedWidthMm != oldDelegate.bedWidthMm ||
        bedDepthMm != oldDelegate.bedDepthMm ||
        bedOriginCenter != oldDelegate.bedOriginCenter ||
        printedColor != oldDelegate.printedColor ||
        remainingColor != oldDelegate.remainingColor ||
        previousLayerColor != oldDelegate.previousLayerColor ||
        bedGridColor != oldDelegate.bedGridColor ||
        nozzleColor != oldDelegate.nozzleColor ||
        showTravelMoves != oldDelegate.showTravelMoves ||
        boundsMinX != oldDelegate.boundsMinX ||
        boundsMaxX != oldDelegate.boundsMaxX ||
        boundsMinY != oldDelegate.boundsMinY ||
        boundsMaxY != oldDelegate.boundsMaxY;
  }
}
