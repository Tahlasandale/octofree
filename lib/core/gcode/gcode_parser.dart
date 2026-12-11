import 'dart:isolate';
import 'dart:math' as math;

import 'gcode_layer_index.dart';

class _MutableLayer {
  _MutableLayer({
    required this.startByte,
    required this.zHeight,
    required this.hasZHeight,
  });

  final int startByte;
  double zHeight;
  bool hasZHeight;
  bool hasExtrusion = false;
  final List<GcodeSegment> segments = <GcodeSegment>[];
}

/// Plugin-free G-code parser that indexes layers by exact UTF-8 byte offset
/// and extracts 2D motion segments for layer-by-layer preview.
class GcodeParser {
  GcodeParser._();

  static const int defaultMaxSegmentsPerLayer = 40000;
  static const int defaultMaxTotalSegments = 500000;
  static const double _zLayerEpsilon = 0.01;
  static const double _extrusionEpsilon = 1e-6;

  /// Parses [content] in a background isolate via [Isolate.run].
  static Future<GcodeLayerIndex> parseInIsolate(
    String content, {
    int maxSegmentsPerLayer = defaultMaxSegmentsPerLayer,
    int maxTotalSegments = defaultMaxTotalSegments,
  }) {
    return Isolate.run(
      () => parseString(
        content,
        maxSegmentsPerLayer: maxSegmentsPerLayer,
        maxTotalSegments: maxTotalSegments,
      ),
    );
  }

  /// Synchronously parses a G-code string into a [GcodeLayerIndex].
  ///
  /// Supports both slicer-annotated G-code (`;LAYER:`, `;LAYER_CHANGE`, `;Z:`)
  /// and raw G-code without comments (detecting layers on `Z` changes during
  /// positive extrusion `E`, handling `G90`/`G91`, `M82`/`M83`, and `G92`).
  static GcodeLayerIndex parseString(
    String content, {
    int maxSegmentsPerLayer = defaultMaxSegmentsPerLayer,
    int maxTotalSegments = defaultMaxTotalSegments,
  }) {
    if (content.isEmpty) {
      return GcodeLayerIndex.empty;
    }

    var curX = 0.0;
    var curY = 0.0;
    var curZ = 0.0;
    var curE = 0.0;

    var xyzAbsolute = true;
    var eAbsolute = true;
    var hasExplicitExtruderMode = false;

    var hasSeenExplicitLayerMarker = false;
    int? lastZChangeByte;

    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;
    var hasBounds = false;

    final mutableLayers = <_MutableLayer>[];
    _MutableLayer? currentLayer;
    var totalStoredSegments = 0;

    var byteOffset = 0;
    var lineStart = 0;
    final length = content.length;

    while (lineStart < length) {
      final nlIndex = content.indexOf('\n', lineStart);
      final rawEnd = nlIndex == -1 ? length : nlIndex + 1;
      var contentEnd = nlIndex == -1 ? length : nlIndex;
      if (contentEnd > lineStart && content.codeUnitAt(contentEnd - 1) == 0x0D) {
        contentEnd--;
      }

      final lineByteLen = _utf8ByteLength(content, lineStart, rawEnd);
      final lineStartByte = byteOffset;
      final lineEndByte = byteOffset + lineByteLen;
      byteOffset = lineEndByte;

      final trimmed = content.substring(lineStart, contentEnd).trim();
      lineStart = rawEnd;

      if (trimmed.isEmpty) {
        continue;
      }

      if (trimmed.codeUnitAt(0) == 0x3B /* ';' */) {
        final marker = _parseCommentMarker(trimmed);
        if (marker != null) {
          if (marker.isLayerBoundary) {
            if (!hasSeenExplicitLayerMarker) {
              hasSeenExplicitLayerMarker = true;
              // Drop any implicit start G-code purge layer so explicit
              // slicer layer markers align with layer 1..N.
              mutableLayers.clear();
              totalStoredSegments = 0;
              minX = double.infinity;
              maxX = double.negativeInfinity;
              minY = double.infinity;
              maxY = double.negativeInfinity;
              hasBounds = false;
            }
            final nextLayer = _MutableLayer(
              startByte: lineStartByte,
              zHeight: marker.zValue ?? curZ,
              hasZHeight: marker.zValue != null,
            );
            mutableLayers.add(nextLayer);
            currentLayer = nextLayer;
          } else if (marker.zValue != null) {
            curZ = marker.zValue!;
            lastZChangeByte = lineStartByte;
            if (currentLayer != null &&
                !currentLayer.hasZHeight &&
                !currentLayer.hasExtrusion) {
              currentLayer.zHeight = curZ;
              currentLayer.hasZHeight = true;
            }
          }
        }
        continue;
      }

      final cleaned = _stripCommentsAndChecksum(trimmed);
      if (cleaned.isEmpty) {
        continue;
      }

      final tokens = cleaned.split(RegExp(r'\s+'));
      var cmdIndex = 0;
      if (tokens.isNotEmpty && _isLineNumberToken(tokens[0])) {
        cmdIndex = 1;
      }
      if (cmdIndex >= tokens.length) {
        continue;
      }

      final cmd = tokens[cmdIndex].toUpperCase();
      switch (cmd) {
        case 'G90':
          xyzAbsolute = true;
          if (!hasExplicitExtruderMode) {
            eAbsolute = true;
          }
          continue;
        case 'G91':
          xyzAbsolute = false;
          if (!hasExplicitExtruderMode) {
            eAbsolute = false;
          }
          continue;
        case 'M82':
          eAbsolute = true;
          hasExplicitExtruderMode = true;
          continue;
        case 'M83':
          eAbsolute = false;
          hasExplicitExtruderMode = true;
          continue;
        case 'G28':
          var hasAxis = false;
          for (var i = cmdIndex + 1; i < tokens.length; i++) {
            final t = tokens[i];
            if (t.isEmpty) continue;
            final axis = t.codeUnitAt(0) & ~0x20;
            if (axis == 0x58 /* X */) {
              curX = 0.0;
              hasAxis = true;
            } else if (axis == 0x59 /* Y */) {
              curY = 0.0;
              hasAxis = true;
            } else if (axis == 0x5A /* Z */) {
              curZ = 0.0;
              lastZChangeByte = lineStartByte;
              hasAxis = true;
            }
          }
          if (!hasAxis) {
            curX = 0.0;
            curY = 0.0;
            curZ = 0.0;
            lastZChangeByte = lineStartByte;
          }
          continue;
        case 'G92':
          var hasParam = false;
          for (var i = cmdIndex + 1; i < tokens.length; i++) {
            final t = tokens[i];
            if (t.length < 2) continue;
            final value = double.tryParse(t.substring(1));
            if (value == null || !value.isFinite) continue;
            final axis = t.codeUnitAt(0) & ~0x20;
            if (axis == 0x58 /* X */) {
              curX = value;
              hasParam = true;
            } else if (axis == 0x59 /* Y */) {
              curY = value;
              hasParam = true;
            } else if (axis == 0x5A /* Z */) {
              curZ = value;
              hasParam = true;
            } else if (axis == 0x45 /* E */) {
              curE = value;
              hasParam = true;
            }
          }
          if (!hasParam) {
            curX = 0.0;
            curY = 0.0;
            curZ = 0.0;
            curE = 0.0;
          }
          continue;
        case 'G0':
        case 'G00':
        case 'G1':
        case 'G01':
        case 'G2':
        case 'G02':
        case 'G3':
        case 'G03':
          double? xParam;
          double? yParam;
          double? zParam;
          double? eParam;

          for (var i = cmdIndex + 1; i < tokens.length; i++) {
            final t = tokens[i];
            if (t.length < 2) continue;
            final axis = t.codeUnitAt(0) & ~0x20;
            if (axis != 0x58 && axis != 0x59 && axis != 0x5A && axis != 0x45) {
              continue;
            }
            final value = double.tryParse(t.substring(1));
            if (value == null || !value.isFinite) continue;
            switch (axis) {
              case 0x58: // X
                xParam = value;
              case 0x59: // Y
                yParam = value;
              case 0x5A: // Z
                zParam = value;
              case 0x45: // E
                eParam = value;
            }
          }

          final newX = xParam == null
              ? curX
              : (xyzAbsolute ? xParam : curX + xParam);
          final newY = yParam == null
              ? curY
              : (xyzAbsolute ? yParam : curY + yParam);
          final newZ = zParam == null
              ? curZ
              : (xyzAbsolute ? zParam : curZ + zParam);

          if (zParam != null && (newZ - curZ).abs() > 1e-6) {
            lastZChangeByte = lineStartByte;
          }

          var deltaE = 0.0;
          if (eParam != null) {
            if (eAbsolute) {
              deltaE = eParam - curE;
              curE = eParam;
            } else {
              deltaE = eParam;
              curE += eParam;
            }
          }

          final isExtrusion = deltaE > _extrusionEpsilon;
          final hasXYMove = newX != curX || newY != curY;

          if (hasSeenExplicitLayerMarker) {
            if (currentLayer != null && !currentLayer.hasZHeight) {
              if (zParam != null || isExtrusion) {
                currentLayer.zHeight = newZ;
                currentLayer.hasZHeight = true;
              }
            }
          } else if (isExtrusion && hasXYMove) {
            if (currentLayer == null) {
              final layer = _MutableLayer(
                startByte: lastZChangeByte ?? lineStartByte,
                zHeight: newZ,
                hasZHeight: true,
              );
              mutableLayers.add(layer);
              currentLayer = layer;
            } else if ((newZ - currentLayer.zHeight).abs() > _zLayerEpsilon) {
              final layer = _MutableLayer(
                startByte: lastZChangeByte ?? lineStartByte,
                zHeight: newZ,
                hasZHeight: true,
              );
              mutableLayers.add(layer);
              currentLayer = layer;
            }
          }

          if (currentLayer != null && hasXYMove) {
            if (isExtrusion) {
              currentLayer.hasExtrusion = true;
              minX = math.min(minX, math.min(curX, newX));
              maxX = math.max(maxX, math.max(curX, newX));
              minY = math.min(minY, math.min(curY, newY));
              maxY = math.max(maxY, math.max(curY, newY));
              hasBounds = true;
            }

            if (totalStoredSegments < maxTotalSegments &&
                currentLayer.segments.length < maxSegmentsPerLayer) {
              currentLayer.segments.add(
                GcodeSegment(
                  x1: curX,
                  y1: curY,
                  x2: newX,
                  y2: newY,
                  byteOffset: lineEndByte,
                  isExtrusion: isExtrusion,
                ),
              );
              totalStoredSegments++;
            }
          }

          curX = newX;
          curY = newY;
          curZ = newZ;
        default:
          continue;
      }
    }

    if (mutableLayers.isEmpty) {
      return GcodeLayerIndex(
        layers: const [],
        minX: 0,
        maxX: 0,
        minY: 0,
        maxY: 0,
        totalBytes: byteOffset,
      );
    }

    final layers = <GcodeLayer>[];
    for (var i = 0; i < mutableLayers.length; i++) {
      final m = mutableLayers[i];
      final endByte = i + 1 < mutableLayers.length
          ? mutableLayers[i + 1].startByte
          : byteOffset;
      layers.add(
        GcodeLayer(
          index: i + 1,
          zHeight: m.zHeight,
          startByte: m.startByte,
          endByte: endByte,
          segments: List<GcodeSegment>.unmodifiable(m.segments),
        ),
      );
    }

    return GcodeLayerIndex(
      layers: List<GcodeLayer>.unmodifiable(layers),
      minX: hasBounds ? minX : 0,
      maxX: hasBounds ? maxX : 0,
      minY: hasBounds ? minY : 0,
      maxY: hasBounds ? maxY : 0,
      totalBytes: byteOffset,
    );
  }

  static _CommentMarker? _parseCommentMarker(String trimmedComment) {
    // Strip leading ';' and optional whitespace
    final body = trimmedComment.substring(1).trim();
    if (body.isEmpty) return null;

    final upper = body.toUpperCase();

    // Cura / IdeaMaker: ;LAYER:0, ;LAYER:1, ...
    if (upper.startsWith('LAYER:')) {
      final rawNum = body.substring(6).trim();
      final numStr = rawNum.split(RegExp(r'\s+')).first;
      final layerNum = int.tryParse(numStr);
      if (layerNum != null && layerNum >= 0) {
        return const _CommentMarker(isLayerBoundary: true);
      }
      return null;
    }

    // PrusaSlicer / SuperSlicer / OrcaSlicer / Bambu Studio: ;LAYER_CHANGE
    if (upper == 'LAYER_CHANGE' || upper.startsWith('LAYER_CHANGE ')) {
      return const _CommentMarker(isLayerBoundary: true);
    }

    // PrusaSlicer / OrcaSlicer Z hint: ;Z:0.2
    if (upper.startsWith('Z:')) {
      final rawZ = body.substring(2).trim();
      final zStr = rawZ.split(RegExp(r'\s+')).first;
      final zVal = double.tryParse(zStr);
      if (zVal != null && zVal.isFinite) {
        return _CommentMarker(isLayerBoundary: false, zValue: zVal);
      }
    }

    return null;
  }

  static String _stripCommentsAndChecksum(String line) {
    var result = line;

    final semiIndex = result.indexOf(';');
    if (semiIndex != -1) {
      result = result.substring(0, semiIndex);
    }

    final starIndex = result.indexOf('*');
    if (starIndex != -1) {
      result = result.substring(0, starIndex);
    }

    if (result.contains('(')) {
      final buffer = StringBuffer();
      var depth = 0;
      for (var i = 0; i < result.length; i++) {
        final ch = result.codeUnitAt(i);
        if (ch == 0x28 /* '(' */) {
          depth++;
        } else if (ch == 0x29 /* ')' */) {
          if (depth > 0) depth--;
        } else if (depth == 0) {
          buffer.writeCharCode(ch);
        }
      }
      result = buffer.toString();
    }

    return result.trim();
  }

  static bool _isLineNumberToken(String token) {
    if (token.length < 2) return false;
    final first = token.codeUnitAt(0) & ~0x20;
    if (first != 0x4E /* 'N' */) return false;
    for (var i = 1; i < token.length; i++) {
      final c = token.codeUnitAt(i);
      if (c < 0x30 || c > 0x39) return false;
    }
    return true;
  }

  static int _utf8ByteLength(String source, int start, int end) {
    var bytes = 0;
    for (var i = start; i < end; i++) {
      final unit = source.codeUnitAt(i);
      if (unit <= 0x7F) {
        bytes += 1;
      } else if (unit <= 0x7FF) {
        bytes += 2;
      } else if (unit >= 0xD800 && unit <= 0xDBFF && i + 1 < end) {
        final next = source.codeUnitAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          bytes += 4;
          i++;
        } else {
          bytes += 3;
        }
      } else {
        bytes += 3;
      }
    }
    return bytes;
  }
}

class _CommentMarker {
  const _CommentMarker({required this.isLayerBoundary, this.zValue});

  final bool isLayerBoundary;
  final double? zValue;
}
