class OctoFile {
  const OctoFile({
    required this.name,
    required this.path,
    required this.origin,
    required this.type,
    this.size,
    this.dateEpochSeconds,
    this.downloadUrl,
    this.estimatedPrintTimeSeconds,
    this.filamentLengthMm,
    this.children = const [],
  });

  final String name;
  final String path;
  final String origin;
  final String type;
  final int? size;
  final int? dateEpochSeconds;
  final String? downloadUrl;
  final double? estimatedPrintTimeSeconds;
  final double? filamentLengthMm;
  final List<OctoFile> children;

  bool get isFolder => type == 'folder';
  bool get isGcode => type == 'machinecode';

  DateTime? get modifiedAt => dateEpochSeconds != null
      ? DateTime.fromMillisecondsSinceEpoch(dateEpochSeconds! * 1000)
      : null;

  factory OctoFile.fromJson(Map<String, dynamic> json) {
    final refs = json['refs'] as Map<String, dynamic>?;
    final gcodeAnalysis = json['gcodeAnalysis'] as Map<String, dynamic>?;
    final filament = gcodeAnalysis?['filament'] as Map<String, dynamic>?;
    final tool0 = filament?['tool0'] as Map<String, dynamic>?;
    final rawChildren = json['children'] as List?;

    return OctoFile(
      name: (json['name'] as String?) ?? '',
      path: (json['path'] as String?) ?? (json['name'] as String?) ?? '',
      origin: (json['origin'] as String?) ?? 'local',
      type: (json['type'] as String?) ?? 'machinecode',
      size: (json['size'] as num?)?.toInt(),
      dateEpochSeconds: (json['date'] as num?)?.toInt(),
      downloadUrl: refs?['download'] as String?,
      estimatedPrintTimeSeconds:
          (gcodeAnalysis?['estimatedPrintTime'] as num?)?.toDouble(),
      filamentLengthMm: (tool0?['length'] as num?)?.toDouble(),
      children: rawChildren == null
          ? const []
          : rawChildren
              .whereType<Map<String, dynamic>>()
              .map(OctoFile.fromJson)
              .toList(),
    );
  }
}
