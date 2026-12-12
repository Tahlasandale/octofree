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
  static const double _boundsMarginMm = 6.0;

  ({
    Rect bedRect,
    double scale,
    double originMinX,
    double originMinY,
    double viewWidthMm,
    double viewDepthMm,
    double bedMinX,
    double bedMinY,
  })
  _computeLayout(Size size) {
    final bedMinX = bedOriginCenter ? -bedWidthMm / 2.0 : 0.0;
    final bedMinY = bedOriginCenter ? -bedDepthMm / 2.0 : 0.0;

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
        bedMinX: bedMinX,
        bedMinY: bedMinY,
      );
    }

    var viewMinX = bedMinX;
    var viewMinY = bedMinY;
    var viewMaxX = bedMinX + bedWidthMm;
    var viewMaxY = bedMinY + bedDepthMm;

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

      final overflowsBed =
          minX < viewMinX ||
          maxX > viewMaxX ||
          minY < viewMinY ||
          maxY > viewMaxY;

      if (overflowsBed) {
        // Si la pièce dépasse du plateau configuré (ex. plateau configuré plus
        // petit que le plateau réel ou ligne de purge), on étend la vue pour
        // contenir à la fois le plateau et la pièce, plutôt que de recentrer
        // sur la pièce : le plateau, sa grille et les coordonnées restent
        // ancrés sur le repère absolu de l'imprimante.
        viewMinX = math.min(viewMinX, minX - _boundsMarginMm);
        viewMaxX = math.max(viewMaxX, maxX + _boundsMarginMm);
        viewMinY = math.min(viewMinY, minY - _boundsMarginMm);
        viewMaxY = math.max(viewMaxY, maxY + _boundsMarginMm);
      }
    }

    final viewW = viewMaxX - viewMinX;
    final viewD = viewMaxY - viewMinY;

    final scale = math.min(availW / viewW, availH / viewD);
    final bedPixelW = viewW * scale;
    final bedPixelH = viewD * scale;
    final left = (size.width - bedPixelW) / 2.0;
    final top = (size.height - bedPixelH) / 2.0;

    return (
      bedRect: Rect.fromLTWH(left, top, bedPixelW, bedPixelH),
      scale: scale,
      originMinX: viewMinX,
      originMinY: viewMinY,
      viewWidthMm: viewW,
      viewDepthMm: viewD,
      bedMinX: bedMinX,
      bedMinY: bedMinY,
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
      originMinX: layout.originMinX,
      originMinY: layout.originMinY,
      viewDepthMm: layout.viewDepthMm,
      bedMinX: layout.bedMinX,
      bedMinY: layout.bedMinY,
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
    required double originMinX,
    required double originMinY,
    required double viewDepthMm,
    required double bedMinX,
    required double bedMinY,
  }) {
    final maxDim = math.max(bedWidthMm, bedDepthMm);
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

    // Rectangle pixel du plateau configuré dans la vue (qui peut être étendue
    // au-delà du plateau pour contenir la pièce) : grille et bordure restent
    // ancrés sur les coordonnées absolues de l'imprimante.
    final bedMaxX = bedMinX + bedWidthMm;
    final bedMaxY = bedMinY + bedDepthMm;
    final bedLeft = bedRect.left + (bedMinX - originMinX) * scale;
    final bedTop = bedRect.top + (viewDepthMm - (bedMaxY - originMinY)) * scale;
    final bedPixelRect = Rect.fromLTWH(
      bedLeft,
      bedTop,
      bedWidthMm * scale,
      bedDepthMm * scale,
    );

    var firstX = (bedMinX / stepMm).ceil() * stepMm;
    if (firstX <= bedMinX) firstX += stepMm;
    for (var x = firstX; x < bedMaxX; x += stepMm) {
      final px = bedLeft + (x - bedMinX) * scale;
      canvas.drawLine(
        Offset(px, bedPixelRect.top),
        Offset(px, bedPixelRect.bottom),
        minorPaint,
      );
    }

    var firstY = (bedMinY / stepMm).ceil() * stepMm;
    if (firstY <= bedMinY) firstY += stepMm;
    for (var y = firstY; y < bedMaxY; y += stepMm) {
      final py = bedTop + (bedMaxY - y) * scale;
      canvas.drawLine(
        Offset(bedPixelRect.left, py),
        Offset(bedPixelRect.right, py),
        minorPaint,
      );
    }

    // Axes X=0 / Y=0 renforcés lorsqu'ils traversent l'intérieur du plateau
    // (origine centrée), à leur vraie position en coordonnées absolues.
    if (0 > bedMinX && 0 < bedMaxX) {
      final px0 = bedLeft + (0 - bedMinX) * scale;
      canvas.drawLine(
        Offset(px0, bedPixelRect.top),
        Offset(px0, bedPixelRect.bottom),
        borderPaint,
      );
    }
    if (0 > bedMinY && 0 < bedMaxY) {
      final py0 = bedTop + (bedMaxY - 0) * scale;
      canvas.drawLine(
        Offset(bedPixelRect.left, py0),
        Offset(bedPixelRect.right, py0),
        borderPaint,
      );
    }

    canvas.drawRect(bedPixelRect, borderPaint);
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
