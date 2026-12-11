import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:octofree/core/gcode/gcode_layer_index.dart';
import 'package:octofree/core/gcode/gcode_parser.dart';

void main() {
  group('GcodeParser - empty & malformed inputs', () {
    test('returns empty index for empty or comments-only content', () {
      final emptyIndex = GcodeParser.parseString('');
      expect(emptyIndex.layers, isEmpty);
      expect(emptyIndex.totalBytes, 0);
      expect(emptyIndex.layerIndexForByteOffset(0), isNull);
      expect(emptyIndex.layerForNumber(1), isNull);

      const commentsOnly = '; Header comment\n; Another comment\n\n   \n';
      final commentIndex = GcodeParser.parseString(commentsOnly);
      expect(commentIndex.layers, isEmpty);
      expect(commentIndex.totalBytes, utf8.encode(commentsOnly).length);
      expect(commentIndex.layerIndexForByteOffset(0), isNull);
    });

    test('never crashes on malformed lines, checksums, and parenthesized comments', () {
      const gcode = '''
; Malformed test with accents: éàü°C
N1 G90*12
N2 M82*13
G1 Xabc Ydef Eghi
(parenthesized comment) G1 Z0.2
G1 X10 Y10 E1.0 ; inline comment
G1 X20 Y10 E2.0*45
G1 X Y Z E
G0
''';
      final index = GcodeParser.parseString(gcode);
      expect(index.layers.length, 1);
      expect(index.layers.first.index, 1);
      expect(index.layers.first.zHeight, closeTo(0.2, 1e-6));
      final extrusions = index.layers.first.segments
          .where((s) => s.isExtrusion)
          .toList();
      expect(extrusions.length, 2);
      expect(extrusions[0].x2, closeTo(10.0, 1e-6));
      expect(extrusions[1].x2, closeTo(20.0, 1e-6));
    });
  });

  group('GcodeParser - slicer comments (Cura & PrusaSlicer/OrcaSlicer)', () {
    test('parses Cura ;LAYER: markers with exact UTF-8 byte offsets and CRLF', () {
      const gcode =
          '; Généré par Cura — température 210°C\r\n'
          'G90\r\n'
          'M82\r\n'
          ';LAYER:0\r\n'
          'G0 X10 Y10 Z0.2\r\n'
          'G1 X30 Y10 E1.5\r\n'
          'G1 X30 Y30 E3.0\r\n'
          ';LAYER:1\r\n'
          'G0 X10 Y10 Z0.4\r\n'
          'G1 X30 Y10 E4.5\r\n'
          ';LAYER:2\r\n'
          'G0 X10 Y10 Z0.6\r\n'
          'G1 X25 Y25 E6.0\r\n';

      final bytes = utf8.encode(gcode);
      final index = GcodeParser.parseString(gcode);

      expect(index.totalBytes, bytes.length);
      expect(index.layers.length, 3);
      expect(index.minX, closeTo(10.0, 1e-6));
      expect(index.maxX, closeTo(30.0, 1e-6));
      expect(index.minY, closeTo(10.0, 1e-6));
      expect(index.maxY, closeTo(30.0, 1e-6));

      final layer0Offset = utf8.encode(
        gcode.substring(0, gcode.indexOf(';LAYER:0')),
      ).length;
      final layer1Offset = utf8.encode(
        gcode.substring(0, gcode.indexOf(';LAYER:1')),
      ).length;
      final layer2Offset = utf8.encode(
        gcode.substring(0, gcode.indexOf(';LAYER:2')),
      ).length;

      expect(index.layers[0].index, 1);
      expect(index.layers[0].zHeight, closeTo(0.2, 1e-6));
      expect(index.layers[0].startByte, layer0Offset);
      expect(index.layers[0].endByte, layer1Offset);

      expect(index.layers[1].index, 2);
      expect(index.layers[1].zHeight, closeTo(0.4, 1e-6));
      expect(index.layers[1].startByte, layer1Offset);
      expect(index.layers[1].endByte, layer2Offset);

      expect(index.layers[2].index, 3);
      expect(index.layers[2].zHeight, closeTo(0.6, 1e-6));
      expect(index.layers[2].startByte, layer2Offset);
      expect(index.layers[2].endByte, bytes.length);

      // Binary search layerIndexForByteOffset
      expect(index.layerIndexForByteOffset(-1), isNull);
      expect(index.layerIndexForByteOffset(0), isNull);
      expect(index.layerIndexForByteOffset(layer0Offset - 1), isNull);
      expect(index.layerIndexForByteOffset(layer0Offset), 1);
      expect(index.layerIndexForByteOffset(layer1Offset - 1), 1);
      expect(index.layerIndexForByteOffset(layer1Offset), 2);
      expect(index.layerIndexForByteOffset(layer2Offset), 3);
      expect(index.layerIndexForByteOffset(bytes.length), 3);
      expect(index.layerIndexForByteOffset(bytes.length + 100), 3);

      // layerForNumber
      expect(index.layerForNumber(0), isNull);
      expect(index.layerForNumber(1), index.layers[0]);
      expect(index.layerForNumber(2), index.layers[1]);
      expect(index.layerForNumber(3), index.layers[2]);
      expect(index.layerForNumber(4), isNull);
    });

    test('parses PrusaSlicer/OrcaSlicer ;LAYER_CHANGE + ;Z: without double counting', () {
      const gcode = '''
G28
G90
M83
; Start purge line before first layer
G1 Z0.2 F1000
G1 X5 Y5 E2.0
;LAYER_CHANGE
;Z:0.2
G1 X10 Y10
G1 X50 Y10 E2.5
G1 X50 Y50 E2.5
;LAYER_CHANGE
;Z:0.4
G1 Z0.4
G1 X10 Y10 E-1.0
G1 X50 Y50 E3.0
''';

      final index = GcodeParser.parseString(gcode);
      expect(index.layers.length, 2);
      expect(index.layers[0].index, 1);
      expect(index.layers[0].zHeight, closeTo(0.2, 1e-6));
      expect(index.layers[1].index, 2);
      expect(index.layers[1].zHeight, closeTo(0.4, 1e-6));

      // Retraction move (E-1.0) in layer 2 must not be marked as extrusion
      final layer2Extrusions = index.layers[1].segments
          .where((s) => s.isExtrusion)
          .toList();
      final layer2Travels = index.layers[1].segments
          .where((s) => !s.isExtrusion)
          .toList();
      expect(layer2Extrusions.length, 1);
      expect(layer2Travels.length, 1);
    });
  });

  group('GcodeParser - raw G-code without comments & modal states', () {
    test('detects layers by Z change on positive E and ignores Z-hops', () {
      const gcode = '''
G90
M82
G0 X0 Y0 Z0.2
G1 X20 Y0 E1.0
G1 E0.5
G0 Z0.6
G0 X20 Y20
G0 Z0.2
G1 E1.0
G1 X0 Y20 E2.0
G0 Z0.4
G1 X20 Y20 E3.0
G0 Z0.6
G1 X0 Y0 E4.0
''';

      final index = GcodeParser.parseString(gcode);
      expect(index.layers.length, 3);
      expect(index.layers[0].zHeight, closeTo(0.2, 1e-6));
      expect(index.layers[1].zHeight, closeTo(0.4, 1e-6));
      expect(index.layers[2].zHeight, closeTo(0.6, 1e-6));

      // Layer 1 has 2 extrusion segments (Z-hop did NOT split it)
      final l1Ext = index.layers[0].segments.where((s) => s.isExtrusion).toList();
      expect(l1Ext.length, 2);
      expect(l1Ext[0].x1, closeTo(0.0, 1e-6));
      expect(l1Ext[0].x2, closeTo(20.0, 1e-6));
      expect(l1Ext[1].x1, closeTo(20.0, 1e-6));
      expect(l1Ext[1].x2, closeTo(0.0, 1e-6));
    });

    test('handles G91 relative positioning, M83 relative extrusion, and G92 E0', () {
      const gcode = '''
G90
M82
G0 X10 Y10 Z0.2
G1 X20 Y10 E5.0
G92 E0
G1 X20 Y20 E2.0
G91
G1 X10 Y0 Z0.2 E3.5
G90
M83
G1 X10 Y20 E1.0
G91
G0 Z0.4
G90
G1 X10 Y10 E1.0
''';

      final index = GcodeParser.parseString(gcode);
      // Z=0.2 (2 segments), Z=0.4 (2 segments), Z=0.8 (1 segment)
      expect(index.layers.length, 3);
      expect(index.layers[0].zHeight, closeTo(0.2, 1e-6));
      expect(index.layers[1].zHeight, closeTo(0.4, 1e-6));
      expect(index.layers[2].zHeight, closeTo(0.8, 1e-6));

      // Verify relative move X10 from X=20 -> X=30
      final l2Ext = index.layers[1].segments.where((s) => s.isExtrusion).toList();
      expect(l2Ext.length, 2);
      expect(l2Ext[0].x1, closeTo(20.0, 1e-6));
      expect(l2Ext[0].x2, closeTo(30.0, 1e-6));
      expect(l2Ext[1].x1, closeTo(30.0, 1e-6));
      expect(l2Ext[1].x2, closeTo(10.0, 1e-6));
    });
  });

  group('GcodeParser - isolate & large file limits', () {
    test('parseInIsolate returns equivalent index to parseString', () async {
      const gcode = '''
;LAYER:0
G0 X0 Y0 Z0.2
G1 X40 Y0 E2.0
;LAYER:1
G0 X0 Y0 Z0.4
G1 X40 Y40 E4.0
''';
      final syncIndex = GcodeParser.parseString(gcode);
      final asyncIndex = await GcodeParser.parseInIsolate(gcode);

      expect(asyncIndex.layers.length, syncIndex.layers.length);
      expect(asyncIndex.totalBytes, syncIndex.totalBytes);
      expect(asyncIndex.maxX, syncIndex.maxX);
      expect(asyncIndex.maxY, syncIndex.maxY);
      expect(asyncIndex.layers[1].startByte, syncIndex.layers[1].startByte);
    });

    test('caps stored segments on huge files while indexing every layer', () {
      final buffer = StringBuffer('G90\nM83\n');
      for (var layer = 0; layer < 50; layer++) {
        buffer.writeln(';LAYER:$layer');
        buffer.writeln('G0 X0 Y0 Z${((layer + 1) * 0.2).toStringAsFixed(2)}');
        for (var seg = 1; seg <= 20; seg++) {
          buffer.writeln('G1 X$seg Y$layer E0.1');
        }
      }
      final gcode = buffer.toString();

      final index = GcodeParser.parseString(
        gcode,
        maxSegmentsPerLayer: 5,
        maxTotalSegments: 100,
      );

      // All 50 layers must still be indexed for filepos -> layer lookup
      expect(index.layers.length, 50);
      expect(index.layers.first.segments.length, lessThanOrEqualTo(5));
      final totalStored = index.layers.fold<int>(
        0,
        (sum, l) => sum + l.segments.length,
      );
      expect(totalStored, lessThanOrEqualTo(100));
      expect(index.layerIndexForByteOffset(index.totalBytes), 50);
    });
  });

  group('GcodeLayerIndex - O(log N) binary search correctness', () {
    test('handles many layers accurately', () {
      final layers = List<GcodeLayer>.generate(
        500,
        (i) => GcodeLayer(
          index: i + 1,
          zHeight: (i + 1) * 0.2,
          startByte: (i + 1) * 100,
          endByte: (i + 2) * 100,
          segments: const [],
        ),
      );
      final index = GcodeLayerIndex(
        layers: layers,
        minX: 0,
        maxX: 100,
        minY: 0,
        maxY: 100,
        totalBytes: 50100,
      );

      expect(index.layerIndexForByteOffset(99), isNull);
      expect(index.layerIndexForByteOffset(100), 1);
      expect(index.layerIndexForByteOffset(199), 1);
      expect(index.layerIndexForByteOffset(200), 2);
      expect(index.layerIndexForByteOffset(25050), 250);
      expect(index.layerIndexForByteOffset(50000), 500);
      expect(index.layerIndexForByteOffset(999999), 500);
    });
  });
}
