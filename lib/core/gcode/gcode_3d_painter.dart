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

/// 3D finished-object preview painter: projects complete extrusion layers with
/// a stable bounding-sphere scale (zero zoom pumping during rotation), subtle
/// perspective, bottom-to-top Z-height shading, and a gridded 3D build plate.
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

  /// Vue 3/4 naturelle au-dessus du plateau : yaw -35°, pitch ~48°.
  static const double defaultYawRad = -0.6;
  static const double defaultPitchRad = 0.85;

  /// Limites de pitch naturelles (toujours au-dessus du plateau : 3° à 87°).
  static const double minPitchRad = 0.05;
  static const double maxPitchRad = 1.52;

  static const int defaultMaxSegments = 12000;
  static const int _zBands = 6;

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

  /// Extrait les segments d'extrusion de [index] en préservant des **couches
  /// complètes continues** (pour éviter les pointillés) tout en respectant le
  /// budget [maxSegments] pour garantir 60 FPS sur mobile.
  static List<GcodeSegment3d> sampleExtrusionSegments(
    GcodeLayerIndex index, {
    int maxSegments = defaultMaxSegments,
  }) {
    final cap = maxSegments > 0 ? maxSegments : defaultMaxSegments;
    if (index.layers.isEmpty) return const [];

    // Compte les extrusions par couche.
    final layerCounts = <int>[];
    var total = 0;
    for (final layer in index.layers) {
      var c = 0;
      for (final seg in layer.segments) {
        if (seg.isExtrusion) c++;
      }
      layerCounts.add(c);
      total += c;
    }
    if (total == 0) return const [];

    // Cas 1 : tout tient dans le budget -> on garde 100 % des segments continus.
    if (total <= cap) {
      final out = <GcodeSegment3d>[];
      for (final layer in index.layers) {
        for (final seg in layer.segments) {
          if (!seg.isExtrusion) continue;
          out.add(
            GcodeSegment3d(
              x1: seg.x1,
              y1: seg.y1,
              z1: layer.zHeight,
              x2: seg.x2,
              y2: seg.y2,
              z2: layer.zHeight,
            ),
          );
        }
      }
      return out;
    }

    // Cas 2 : plusieurs couches -> on saute des couches entières régulièrement
    // (en conservant toujours la première et la dernière couche) afin que
    // chaque couche dessinée reste un contour continu sans trous.
    final nonEmptyIndices = <int>[
      for (var i = 0; i < layerCounts.length; i++)
        if (layerCounts[i] > 0) i,
    ];

    if (nonEmptyIndices.length > 1) {
      final avgPerLayer = total / nonEmptyIndices.length;
      final targetLayers = math.max(2, (cap / math.max(1.0, avgPerLayer)).floor());
      final selectedLayerIndices = <int>[];
      if (targetLayers >= nonEmptyIndices.length) {
        selectedLayerIndices.addAll(nonEmptyIndices);
      } else {
        for (var i = 0; i < targetLayers; i++) {
          final pos = ((i * (nonEmptyIndices.length - 1)) / (targetLayers - 1))
              .round();
          final idx = nonEmptyIndices[pos];
          if (selectedLayerIndices.isEmpty || selectedLayerIndices.last != idx) {
            selectedLayerIndices.add(idx);
          }
        }
      }

      var selectedTotal = 0;
      for (final idx in selectedLayerIndices) {
        selectedTotal += layerCounts[idx];
      }
      final intraStride = selectedTotal > cap ? (selectedTotal / cap).ceil() : 1;

      final sampled = <GcodeSegment3d>[];
      var seen = 0;
      for (final idx in selectedLayerIndices) {
        final layer = index.layers[idx];
        for (final seg in layer.segments) {
          if (!seg.isExtrusion) continue;
          if (intraStride == 1 || seen % intraStride == 0) {
            sampled.add(
              GcodeSegment3d(
                x1: seg.x1,
                y1: seg.y1,
                z1: layer.zHeight,
                x2: seg.x2,
                y2: seg.y2,
                z2: layer.zHeight,
              ),
            );
          }
          seen++;
        }
      }
      return sampled;
    }

    // Cas 3 : une seule couche dépasse le budget -> stride régulier.
    final stride = (total / cap).ceil();
    final sampled = <GcodeSegment3d>[];
    var seen = 0;
    final onlyLayer = index.layers[nonEmptyIndices.first];
    for (final seg in onlyLayer.segments) {
      if (!seg.isExtrusion) continue;
      if (seen++ % stride == 0) {
        sampled.add(
          GcodeSegment3d(
            x1: seg.x1,
            y1: seg.y1,
            z1: onlyLayer.zHeight,
            x2: seg.x2,
            y2: seg.y2,
            z2: onlyLayer.zHeight,
          ),
        );
      }
    }
    return sampled;
  }

  static const double _padding = 10.0;

  ({
    double scale,
    double centerPxX,
    double centerPxY,
    double cosYaw,
    double sinYaw,
    double cosPitch,
    double sinPitch,
    double centerX,
    double centerY,
    double centerZ,
    double cameraDist,
  }) _layout(Size size) {
    final centerX = (minX + maxX) / 2.0;
    final centerY = (minY + maxY) / 2.0;
    final centerZ = zMax / 2.0;
    final cosYaw = math.cos(yawRad);
    final sinYaw = math.sin(yawRad);
    final cosPitch = math.cos(pitchRad);
    final sinPitch = math.sin(pitchRad);

    final availW = math.max(0.0, size.width - _padding * 2);
    final availH = math.max(0.0, size.height - _padding * 2);
    if (availW <= 0 || availH <= 0) {
      return (
        scale: 0.0,
        centerPxX: 0.0,
        centerPxY: 0.0,
        cosYaw: cosYaw,
        sinYaw: sinYaw,
        cosPitch: cosPitch,
        sinPitch: sinPitch,
        centerX: centerX,
        centerY: centerY,
        centerZ: centerZ,
        cameraDist: 1000.0,
      );
    }

    // Rayon fixe basé sur la sphère englobante : zéro « pompage » de taille
    // pendant la rotation au doigt.
    final spanX = math.max(1e-6, maxX - minX);
    final spanY = math.max(1e-6, maxY - minY);
    final spanZ = math.max(1e-6, zMax);
    final radius = math.sqrt(spanX * spanX + spanY * spanY + spanZ * spanZ) / 2.0;
    final fitScale = (math.min(availW, availH) / (2.0 * radius)) * 0.92 * zoom;
    final cameraDist = math.max(120.0, radius * 4.8);

    return (
      scale: fitScale,
      centerPxX: size.width / 2.0,
      centerPxY: size.height / 2.0,
      cosYaw: cosYaw,
      sinYaw: sinYaw,
      cosPitch: cosPitch,
      sinPitch: sinPitch,
      centerX: centerX,
      centerY: centerY,
      centerZ: centerZ,
      cameraDist: cameraDist,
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
      double cosYaw,
      double sinYaw,
      double cosPitch,
      double sinPitch,
      double centerX,
      double centerY,
      double centerZ,
      double cameraDist,
    }) layout,
  ) {
    final dx = x - layout.centerX;
    final dy = y - layout.centerY;
    final dz = z - layout.centerZ;
    final x1 = dx * layout.cosYaw - dy * layout.sinYaw;
    final y1 = dx * layout.sinYaw + dy * layout.cosYaw;
    final depth = y1 * layout.cosPitch - dz * layout.sinPitch;
    final screenY = y1 * layout.sinPitch + dz * layout.cosPitch;

    // Légère perspective douce pour le ressenti de volume.
    final denom = math.max(layout.cameraDist * 0.25, layout.cameraDist + depth);
    final persp = layout.cameraDist / denom;

    return Offset(
      layout.centerPxX + x1 * persp * layout.scale,
      layout.centerPxY - screenY * persp * layout.scale,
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

    // Zéro allocation par segment : on remplit directement _zBands Paths
    // triés du bas (Z=0) vers le haut (Z=zMax) pour un ombrage de volume net.
    final paths = List<Path>.generate(_zBands, (_) => Path(), growable: false);
    final invZMax = zMax > 1e-6 ? 1.0 / zMax : 0.0;

    for (final seg in segments) {
      final p1 = _projectToCanvas(seg.x1, seg.y1, seg.z1, layout);
      final p2 = _projectToCanvas(seg.x2, seg.y2, seg.z2, layout);
      final zNorm = ((seg.z1 + seg.z2) * 0.5 * invZMax).clamp(0.0, 0.9999);
      final band = (zNorm * _zBands).floor();
      paths[band]
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy);
    }

    final strokeWidth = (layout.scale * 0.42).clamp(0.85, 2.4);
    final baseHsl = HSLColor.fromColor(lineColor);

    // Dessin bas → haut : les couches basses sont légèrement plus sombres
    // (ancrage sur le plateau), les couches hautes plus lumineuses.
    for (var band = 0; band < _zBands; band++) {
      final t = _zBands > 1 ? band / (_zBands - 1) : 1.0;
      final shadedLightness =
          (baseHsl.lightness * (0.68 + 0.42 * t)).clamp(0.18, 0.88);
      final color = baseHsl
          .withLightness(shadedLightness)
          .toColor()
          .withValues(alpha: 0.55 + 0.43 * t);

      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(paths[band], paint);
    }
  }

  void _drawBed(
    Canvas canvas,
    ({
      double scale,
      double centerPxX,
      double centerPxY,
      double cosYaw,
      double sinYaw,
      double cosPitch,
      double sinPitch,
      double centerX,
      double centerY,
      double centerZ,
      double cameraDist,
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
      ..color = bedColor.withValues(alpha: bedColor.a * 0.35)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    // Grille 3D légère (tous les 40 mm) pour ancrer la pièce sur le plateau.
    const gridStep = 40.0;
    final gridPath = Path();
    for (var x = bedMinX + gridStep; x < bedMaxX; x += gridStep) {
      final a = _projectToCanvas(x, bedMinY, 0, layout);
      final b = _projectToCanvas(x, bedMaxY, 0, layout);
      gridPath
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    for (var y = bedMinY + gridStep; y < bedMaxY; y += gridStep) {
      final a = _projectToCanvas(bedMinX, y, 0, layout);
      final b = _projectToCanvas(bedMaxX, y, 0, layout);
      gridPath
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    final gridPaint = Paint()
      ..color = bedColor.withValues(alpha: bedColor.a * 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    canvas.drawPath(gridPath, gridPaint);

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
