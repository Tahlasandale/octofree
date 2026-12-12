import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import 'gcode_layer_index.dart';

/// A single 3D extrusion segment of the finished object, with the layer
/// Z height stamped on both endpoints.
@immutable
class GcodeSegment3d {
  const GcodeSegment3d({
    required this.x1,
    required this.y1,
    required this.z1,
    required this.x2,
    required this.y2,
    required this.z2,
  });

  final double x1;
  final double y1;
  final double z1;
  final double x2;
  final double y2;
  final double z2;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GcodeSegment3d &&
        other.x1 == x1 &&
        other.y1 == y1 &&
        other.z1 == z1 &&
        other.x2 == x2 &&
        other.y2 == y2 &&
        other.z2 == z2;
  }

  @override
  int get hashCode => Object.hash(x1, y1, z1, x2, y2, z2);

  @override
  String toString() =>
      'GcodeSegment3d(($x1, $y1, $z1) -> ($x2, $y2, $z2))';
}

class _ProjectedSegment {
  _ProjectedSegment(this.p1, this.p2, this.depth);

  final Offset p1;
  final Offset p2;
  final double depth;
}

/// 3D finished-object preview painter: projects the extrusion toolpaths of
/// every layer (with their Z heights) into a rotatable wireframe.
///
/// Rotation is a yaw around Z followed by a pitch around X. Segments are
/// drawn in three depth bands (far to near) with increasing opacity, which
/// gives a readable sense of volume without a full hidden-line removal pass.
class Gcode3dPainter extends CustomPainter {
  const Gcode3dPainter({
    required this.segments,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.zMax,
    this.bedWidthMm = 220.0,
    this.bedDepthMm = 220.0,
    this.bedOriginCenter = false,
    this.yawRad = defaultYawRad,
    this.pitchRad = defaultPitchRad,
    this.zoom = 1.0,
    this.lineColor = const Color(0xFF1A73E8),
    this.bedColor = const Color(0x2E80868B),
  });

  /// Vue 3/4 par défaut : yaw -35°, pitch 55° environ.
  static const double defaultYawRad = -0.6;
  static const double defaultPitchRad = 0.95;

  static const int defaultMaxSegments = 20000;

  final List<GcodeSegment3d> segments;
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
  final double zMax;
  final double bedWidthMm;
  final double bedDepthMm;
  final bool bedOriginCenter;
  final double yawRad;
  final double pitchRad;
  final double zoom;
  final Color lineColor;
  final Color bedColor;

  /// Extrait les segments d'extrusion de [index] en y apposant le Z de leur
  /// couche, en les échantillonnant régulièrement pour ne pas dépasser
  /// [maxSegments] (les gros fichiers dépassent vite les 100k segments).
  static List<GcodeSegment3d> sampleExtrusionSegments(
    GcodeLayerIndex index, {
    int maxSegments = defaultMaxSegments,
  }) {
    final cap = maxSegments > 0 ? maxSegments : defaultMaxSegments;

    var total = 0;
    for (final layer in index.layers) {
      for (final segment in layer.segments) {
        if (segment.isExtrusion) total++;
      }
    }
    if (total == 0) return const [];

    final stride = (total / cap).ceil();
    final sampled = <GcodeSegment3d>[];
    var seen = 0;
    for (final layer in index.layers) {
      for (final segment in layer.segments) {
        if (!segment.isExtrusion) continue;
        if (seen++ % stride == 0) {
          sampled.add(
            GcodeSegment3d(
              x1: segment.x1,
              y1: segment.y1,
              z1: layer.zHeight,
              x2: segment.x2,
              y2: segment.y2,
              z2: layer.zHeight,
            ),
          );
        }
      }
    }
    return sampled;
  }

  static const double _padding = 8.0;

  ({
    double scale,
    double centerPxX,
    double centerPxY,
    double bboxCenterX,
    double bboxCenterY,
    double cosYaw,
    double sinYaw,
    double cosPitch,
    double sinPitch,
    double centerX,
    double centerY,
    double centerZ,
  }) _layout(Size size) {
    final centerX = (minX + maxX) / 2.0;
    final centerY = (minY + maxY) / 2.0;
    final centerZ = zMax / 2.0;
    final cosYaw = math.cos(yawRad);
    final sinYaw = math.sin(yawRad);
    final cosPitch = math.cos(pitchRad);
    final sinPitch = math.sin(pitchRad);

    ({double x, double y, double depth}) project(
      double x,
      double y,
      double z,
    ) {
      final dx = x - centerX;
      final dy = y - centerY;
      final dz = z - centerZ;
      final x1 = dx * cosYaw - dy * sinYaw;
      final y1 = dx * sinYaw + dy * cosYaw;
      final y2 = y1 * cosPitch - dz * sinPitch;
      final z2 = y1 * sinPitch + dz * cosPitch;
      return (x: x1, y: z2, depth: y2);
    }

    final availW = math.max(0.0, size.width - _padding * 2);
    final availH = math.max(0.0, size.height - _padding * 2);
    if (availW <= 0 || availH <= 0) {
      return (
        scale: 0.0,
        centerPxX: 0.0,
        centerPxY: 0.0,
        bboxCenterX: 0.0,
        bboxCenterY: 0.0,
        cosYaw: cosYaw,
        sinYaw: sinYaw,
        cosPitch: cosPitch,
        sinPitch: sinPitch,
        centerX: centerX,
        centerY: centerY,
        centerZ: centerZ,
      );
    }

    var projMinX = double.infinity;
    var projMaxX = double.negativeInfinity;
    var projMinY = double.infinity;
    var projMaxY = double.negativeInfinity;
    for (final cx in [minX, maxX]) {
      for (final cy in [minY, maxY]) {
        for (final cz in [0.0, zMax]) {
          final p = project(cx, cy, cz);
          projMinX = math.min(projMinX, p.x);
          projMaxX = math.max(projMaxX, p.x);
          projMinY = math.min(projMinY, p.y);
          projMaxY = math.max(projMaxY, p.y);
        }
      }
    }

    final projW = math.max(1e-9, projMaxX - projMinX);
    final projH = math.max(1e-9, projMaxY - projMinY);
    final fitScale = math.min(availW / projW, availH / projH) * zoom;

    return (
      scale: fitScale,
      centerPxX: size.width / 2.0,
      centerPxY: size.height / 2.0,
      bboxCenterX: (projMinX + projMaxX) / 2.0,
      bboxCenterY: (projMinY + projMaxY) / 2.0,
      cosYaw: cosYaw,
      sinYaw: sinYaw,
      cosPitch: cosPitch,
      sinPitch: sinPitch,
      centerX: centerX,
      centerY: centerY,
      centerZ: centerZ,
    );
  }

  Offset _projectToCanvas(
    double x,
    double y,
    double z,
    ({
      double scale,
      double centerPxX,
      double centerPxY,
      double bboxCenterX,
      double bboxCenterY,
      double cosYaw,
      double sinYaw,
      double cosPitch,
      double sinPitch,
      double centerX,
      double centerY,
      double centerZ,
    }) layout,
  ) {
    final dx = x - layout.centerX;
    final dy = y - layout.centerY;
    final dz = z - layout.centerZ;
    final x1 = dx * layout.cosYaw - dy * layout.sinYaw;
    final y1 = dx * layout.sinYaw + dy * layout.cosYaw;
    final screenX = x1;
    final screenY = y1 * layout.sinPitch + dz * layout.cosPitch;
    return Offset(
      layout.centerPxX + (screenX - layout.bboxCenterX) * layout.scale,
      layout.centerPxY - (screenY - layout.bboxCenterY) * layout.scale,
    );
  }

  /// Converts finished-object millimetre coordinates `(xMm, yMm, zMm)` into
  /// canvas coordinates for the current yaw/pitch/zoom view.
  Offset mm3dToCanvas(double xMm, double yMm, double zMm, Size size) {
    final layout = _layout(size);
    if (layout.scale <= 0) {
      return Offset.zero;
    }
    return _projectToCanvas(xMm, yMm, zMm, layout);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final layout = _layout(size);
    if (layout.scale <= 0 || size.isEmpty) {
      return;
    }

    _drawBed(canvas, layout);

    if (segments.isEmpty) {
      return;
    }

    final projected = <_ProjectedSegment>[];
    var minDepth = double.infinity;
    var maxDepth = double.negativeInfinity;
    for (final segment in segments) {
      final p1 = _projectToCanvas(
        segment.x1,
        segment.y1,
        segment.z1,
        layout,
      );
      final p2 = _projectToCanvas(
        segment.x2,
        segment.y2,
        segment.z2,
        layout,
      );
      final depth = (_depthOf(segment.x1, segment.y1, segment.z1, layout) +
              _depthOf(segment.x2, segment.y2, segment.z2, layout)) /
          2.0;
      minDepth = math.min(minDepth, depth);
      maxDepth = math.max(maxDepth, depth);
      projected.add(_ProjectedSegment(p1, p2, depth));
    }

    final depthRange = math.max(1e-9, maxDepth - minDepth);
    final band1Max = minDepth + depthRange / 3.0;
    final band2Max = minDepth + depthRange * 2.0 / 3.0;
    final paths = [Path(), Path(), Path()];
    for (final seg in projected) {
      // Petite profondeur = proche du spectateur (dessinée en dernier).
      final band = seg.depth <= band1Max
          ? 0
          : seg.depth <= band2Max
              ? 1
              : 2;
      paths[band]
        ..moveTo(seg.p1.dx, seg.p1.dy)
        ..lineTo(seg.p2.dx, seg.p2.dy);
    }

    final strokeWidth = (layout.scale * 0.35).clamp(0.7, 2.2);
    const bandAlphas = [0.95, 0.55, 0.25];
    // Loin → proche : bande 2, puis 1, puis 0.
    for (final band in [2, 1, 0]) {
      final paint = Paint()
        ..color = lineColor.withValues(alpha: bandAlphas[band])
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(paths[band], paint);
    }
  }

  double _depthOf(
    double x,
    double y,
    double z,
    ({
      double scale,
      double centerPxX,
      double centerPxY,
      double bboxCenterX,
      double bboxCenterY,
      double cosYaw,
      double sinYaw,
      double cosPitch,
      double sinPitch,
      double centerX,
      double centerY,
      double centerZ,
    }) layout,
  ) {
    final dy = y - layout.centerY;
    final dz = z - layout.centerZ;
    final y1 = (x - layout.centerX) * layout.sinYaw + dy * layout.cosYaw;
    return y1 * layout.cosPitch - dz * layout.sinPitch;
  }

  void _drawBed(
    Canvas canvas,
    ({
      double scale,
      double centerPxX,
      double centerPxY,
      double bboxCenterX,
      double bboxCenterY,
      double cosYaw,
      double sinYaw,
      double cosPitch,
      double sinPitch,
      double centerX,
      double centerY,
      double centerZ,
    }) layout,
  ) {
    if (bedWidthMm <= 0 || bedDepthMm <= 0) return;

    final bedMinX = bedOriginCenter ? -bedWidthMm / 2.0 : 0.0;
    final bedMinY = bedOriginCenter ? -bedDepthMm / 2.0 : 0.0;
    final bedMaxX = bedMinX + bedWidthMm;
    final bedMaxY = bedMinY + bedDepthMm;

    final corners = [
      _projectToCanvas(bedMinX, bedMinY, 0, layout),
      _projectToCanvas(bedMaxX, bedMinY, 0, layout),
      _projectToCanvas(bedMaxX, bedMaxY, 0, layout),
      _projectToCanvas(bedMinX, bedMaxY, 0, layout),
    ];
    final path = Path()..moveTo(corners[0].dx, corners[0].dy);
    for (var i = 1; i < corners.length; i++) {
      path.lineTo(corners[i].dx, corners[i].dy);
    }
    path.close();

    final fillPaint = Paint()
      ..color = bedColor.withValues(alpha: bedColor.a * 0.4)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    final borderPaint = Paint()
      ..color = bedColor.withValues(
        alpha: math.min(1.0, bedColor.a * 1.8 + 0.12),
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant Gcode3dPainter oldDelegate) {
    return !listEquals(segments, oldDelegate.segments) ||
        minX != oldDelegate.minX ||
        maxX != oldDelegate.maxX ||
        minY != oldDelegate.minY ||
        maxY != oldDelegate.maxY ||
        zMax != oldDelegate.zMax ||
        bedWidthMm != oldDelegate.bedWidthMm ||
        bedDepthMm != oldDelegate.bedDepthMm ||
        bedOriginCenter != oldDelegate.bedOriginCenter ||
        yawRad != oldDelegate.yawRad ||
        pitchRad != oldDelegate.pitchRad ||
        zoom != oldDelegate.zoom ||
        lineColor != oldDelegate.lineColor ||
        bedColor != oldDelegate.bedColor;
  }
}
