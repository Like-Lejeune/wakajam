enum TravelDirection { forward, backward, unknown }

double _d(Object? v) => (v as num).toDouble();
double? _dn(Object? v) => v == null ? null : (v as num).toDouble();

class AxisSummary {
  const AxisSummary({
    required this.id,
    required this.code,
    required this.name,
    required this.lengthM,
    required this.packageVersion,
  });

  final int id;
  final String code;
  final String name;
  final double? lengthM;
  final int packageVersion;

  factory AxisSummary.fromJson(Map<String, dynamic> j) => AxisSummary(
        id: j['id'] as int,
        code: j['code'] as String,
        name: j['name'] as String,
        lengthM: _dn(j['length_m']),
        packageVersion: (j['package_version'] as num?)?.toInt() ?? 0,
      );
}

class Vertex {
  const Vertex(this.lon, this.lat, this.pk);

  final double lon;
  final double lat;

  /// Point kilométrique en mètres, calculé par le serveur.
  final double pk;
}

class SegmentInfo {
  const SegmentInfo({
    required this.index,
    required this.pkStart,
    required this.pkEnd,
    this.speedLimitKmh,
    this.zoneType,
  });

  final int index;
  final double pkStart;
  final double pkEnd;
  final int? speedLimitKmh;
  final String? zoneType;

  factory SegmentInfo.fromJson(Map<String, dynamic> j) => SegmentInfo(
        index: j['index'] as int,
        pkStart: _d(j['pk_start_m']),
        pkEnd: _d(j['pk_end_m']),
        speedLimitKmh: (j['speed_limit_kmh'] as num?)?.toInt(),
        zoneType: j['zone_type'] as String?,
      );
}

class RoadAnnotation {
  const RoadAnnotation({
    required this.id,
    required this.category,
    required this.pk,
    required this.pkEnd,
    required this.direction,
    required this.attributes,
    required this.voiceNote,
    required this.lon,
    required this.lat,
  });

  final String id;
  final String category;
  final double pk;
  final double? pkEnd;
  final String direction; // forward | backward | both
  final Map<String, dynamic> attributes;
  final String? voiceNote;
  final double lon;
  final double lat;

  bool appliesTo(TravelDirection d) =>
      direction == 'both' ||
      d == TravelDirection.unknown ||
      (direction == 'forward' && d == TravelDirection.forward) ||
      (direction == 'backward' && d == TravelDirection.backward);

  factory RoadAnnotation.fromJson(Map<String, dynamic> j) => RoadAnnotation(
        id: j['id'] as String,
        category: j['category'] as String,
        pk: _d(j['pk_m']),
        pkEnd: _dn(j['pk_end_m']),
        direction: (j['direction'] as String?) ?? 'both',
        attributes: Map<String, dynamic>.from((j['attributes'] as Map?) ?? const {}),
        voiceNote: j['voice_note'] as String?,
        lon: _d(j['lon']),
        lat: _d(j['lat']),
      );

  /// Signalement de conducteurs (GET /axes/{id}/reports), traité comme une annotation.
  /// L'identifiant est préfixé « r: » pour le distinguer des annotations validées.
  static RoadAnnotation? fromReport(Map<String, dynamic> j) {
    final pk = j['pk_m'];
    if (pk == null) return null;
    final label = j['label'] as String?;
    final confirmed = j['status'] == 'confirme';
    return RoadAnnotation(
      id: 'r:${j['id']}',
      category: j['category'] as String,
      pk: _d(pk),
      pkEnd: null,
      direction: 'both',
      attributes: {if (label != null && label.isNotEmpty) 'label': label},
      voiceNote: confirmed ? 'Signalé par plusieurs conducteurs' : 'Signalé par un conducteur',
      lon: _d(j['lon']),
      lat: _d(j['lat']),
    );
  }

  bool get isReport => id.startsWith('r:');
  String get reportId => id.substring(2);
}

class AxisPackage {
  const AxisPackage({
    required this.format,
    required this.version,
    required this.axisId,
    required this.axisCode,
    required this.axisName,
    required this.lengthM,
    required this.vertices,
    required this.segments,
    required this.annotations,
  });

  final int format;
  final int version;
  final int axisId;
  final String axisCode;
  final String axisName;
  final double lengthM;
  final List<Vertex> vertices;
  final List<SegmentInfo> segments;

  /// Triées par PK croissant.
  final List<RoadAnnotation> annotations;

  factory AxisPackage.fromJson(Map<String, dynamic> j) {
    final axis = j['axis'] as Map<String, dynamic>;
    final anns = (j['annotations'] as List)
        .map((e) => RoadAnnotation.fromJson(e as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.pk.compareTo(b.pk));
    return AxisPackage(
      format: j['format'] as int,
      version: j['version'] as int,
      axisId: axis['id'] as int,
      axisCode: axis['code'] as String,
      axisName: axis['name'] as String,
      lengthM: _d(axis['length_m']),
      vertices: (j['vertices'] as List)
          .map((e) => e as List)
          .map((v) => Vertex(_d(v[0]), _d(v[1]), _d(v[2])))
          .toList(),
      segments: (j['segments'] as List)
          .map((e) => SegmentInfo.fromJson(e as Map<String, dynamic>))
          .toList(),
      annotations: anns,
    );
  }

  /// Tronçon contenant ce PK (recherche dichotomique).
  SegmentInfo? segmentAt(double pk) {
    var lo = 0;
    var hi = segments.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final s = segments[mid];
      if (pk < s.pkStart) {
        hi = mid - 1;
      } else if (pk >= s.pkEnd) {
        lo = mid + 1;
      } else {
        return s;
      }
    }
    return null;
  }
}
