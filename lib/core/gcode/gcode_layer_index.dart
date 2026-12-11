import 'package:flutter/foundation.dart';

/// A single 2D motion segment within a G-code layer.
@immutable
class GcodeSegment {
  const GcodeSegment({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.byteOffset,
    required this.isExtrusion,
  });

  final double x1;
  final double y1;
  final double x2;
  final double y2;

  /// UTF-8 byte offset in the G-code file corresponding to this segment.
  final int byteOffset;

  /// Whether this segment extrudes filament (`true`) or is a travel move (`false`).
  final bool isExtrusion;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GcodeSegment &&
        other.x1 == x1 &&
        other.y1 == y1 &&
        other.x2 == x2 &&
        other.y2 == y2 &&
        other.byteOffset == byteOffset &&
        other.isExtrusion == isExtrusion;
  }

  @override
  int get hashCode => Object.hash(x1, y1, x2, y2, byteOffset, isExtrusion);

  @override
  String toString() =>
      'GcodeSegment(($x1, $y1) -> ($x2, $y2), byte=$byteOffset, ext=$isExtrusion)';
}

/// A single indexed layer of a G-code file.
@immutable
class GcodeLayer {
  const GcodeLayer({
    required this.index,
    required this.zHeight,
    required this.startByte,
    required this.endByte,
    required this.segments,
  });

  /// 1-based layer number (`1..totalLayers`).
  final int index;

  /// Z height in millimeters for this layer.
  final double zHeight;

  /// Inclusive UTF-8 byte offset where this layer begins.
  final int startByte;

  /// Exclusive UTF-8 byte offset where this layer ends.
  final int endByte;

  /// Ordered motion segments belonging to this layer.
  final List<GcodeSegment> segments;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GcodeLayer &&
        other.index == index &&
        other.zHeight == zHeight &&
        other.startByte == startByte &&
        other.endByte == endByte &&
        listEquals(other.segments, segments);
  }

  @override
  int get hashCode => Object.hash(
    index,
    zHeight,
    startByte,
    endByte,
    Object.hashAll(segments),
  );

  @override
  String toString() =>
      'GcodeLayer(index=$index, z=$zHeight, bytes=$startByte..$endByte, segments=${segments.length})';
}

/// Full layer index and 2D bounding box of a parsed G-code file.
@immutable
class GcodeLayerIndex {
  const GcodeLayerIndex({
    required this.layers,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.totalBytes,
  });

  static const GcodeLayerIndex empty = GcodeLayerIndex(
    layers: [],
    minX: 0,
    maxX: 0,
    minY: 0,
    maxY: 0,
    totalBytes: 0,
  );

  final List<GcodeLayer> layers;
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
  final int totalBytes;

  int get totalLayers => layers.length;
  bool get isEmpty => layers.isEmpty;
  bool get isNotEmpty => layers.isNotEmpty;

  /// O(log N) binary search returning the 1-based layer number (`1..totalLayers`)
  /// for the given OctoPrint `progress.filepos` byte offset, or `null` if the
  /// index is empty or [filePos] precedes the first layer.
  int? layerIndexForByteOffset(int filePos) {
    if (layers.isEmpty || filePos < layers.first.startByte) {
      return null;
    }

    var low = 0;
    var high = layers.length - 1;
    var result = 0;

    while (low <= high) {
      final mid = low + ((high - low) >> 1);
      if (layers[mid].startByte <= filePos) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }

    return layers[result].index;
  }

  /// Returns the [GcodeLayer] for the given 1-based [layerNumber], or `null`
  /// if out of range.
  GcodeLayer? layerForNumber(int layerNumber) {
    if (layerNumber < 1 || layerNumber > layers.length) {
      return null;
    }
    final candidate = layers[layerNumber - 1];
    if (candidate.index == layerNumber) {
      return candidate;
    }
    for (final layer in layers) {
      if (layer.index == layerNumber) {
        return layer;
      }
    }
    return null;
  }
}
