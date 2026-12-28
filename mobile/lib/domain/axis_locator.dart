import 'dart:math' as math;

import '../core/geo.dart';
import 'models.dart';

class AxisPosition {
  const AxisPosition({
    required this.onAxis,
    required this.pk,
    required this.distanceM,
    required this.vertexIndex,
    required this.roadBearingDeg,
  });

  final bool onAxis;
  final double pk;
  final double distanceM;
  final int vertexIndex;

  /// Cap de la route dans le sens des PK croissants.
  final double roadBearingDeg;
}

/// Projette une position GPS sur le tracé de l'axe et en déduit le point kilométrique.
class AxisLocator {
  AxisLocator(List<Vertex> vertices)
      : assert(vertices.length >= 2),
        _v = vertices,
        _proj = LocalProjection(vertices.first.lat, vertices.first.lon) {
    _x = List<double>.filled(_v.length, 0);
    _y = List<double>.filled(_v.length, 0);
    for (var i = 0; i < _v.length; i++) {
      final (x, y) = _proj.toXY(_v[i].lon, _v[i].lat);
      _x[i] = x;
      _y[i] = y;
    }
  }

  /// Distance maximale à l'axe pour être considéré « sur l'axe ».
  static const double baseMaxDistanceM = 60;
  static const double hardMaxDistanceM = 120;

  final List<Vertex> _v;
  final LocalProjection _proj;
  late final List<double> _x;
  late final List<double> _y;

  /// Cap de la route (sens des PK croissants) au point kilométrique donné.
  double bearingAtPk(double pk) {
    var lo = 0;
    var hi = _v.length - 2;
    if (pk <= _v.first.pk) {
      hi = 0;
    } else if (pk >= _v.last.pk) {
      lo = hi;
    } else {
      while (lo < hi) {
        final mid = (lo + hi + 1) >> 1;
        if (_v[mid].pk <= pk) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
    }
    final i = lo;
    return bearingDeg(_x[i], _y[i], _x[i + 1], _y[i + 1]);
  }

  /// Virage à venir, en degrés : positif à droite, négatif à gauche, entre -90 et 90.
  /// Compare le cap de la route ici et à [lookaheadM] devant, dans le sens de circulation.
  double bendAhead(double pk, TravelDirection dir, {double lookaheadM = 250}) {
    if (dir == TravelDirection.unknown) return 0;
    final ahead = dir == TravelDirection.forward ? pk + lookaheadM : pk - lookaheadM;
    final d = signedAngle(bearingAtPk(pk), bearingAtPk(ahead));
    return d.clamp(-90.0, 90.0).toDouble();
  }

  AxisPosition locate(double lon, double lat, {double accuracyM = 0}) {
    final (px, py) = _proj.toXY(lon, lat);
    var best = double.infinity;
    var bi = 0;
    var bt = 0.0;

    for (var i = 0; i < _v.length - 1; i++) {
      final dx = _x[i + 1] - _x[i];
      final dy = _y[i + 1] - _y[i];
      final len2 = dx * dx + dy * dy;
      var t = len2 == 0 ? 0.0 : ((px - _x[i]) * dx + (py - _y[i]) * dy) / len2;
      t = t.clamp(0.0, 1.0);
      final cx = _x[i] + t * dx;
      final cy = _y[i] + t * dy;
      final d2 = (px - cx) * (px - cx) + (py - cy) * (py - cy);
      if (d2 < best) {
        best = d2;
        bi = i;
        bt = t;
      }
    }

    final dist = math.sqrt(best);
    final pk = _v[bi].pk + bt * (_v[bi + 1].pk - _v[bi].pk);
    final threshold = math.min(hardMaxDistanceM, math.max(baseMaxDistanceM, accuracyM * 1.5));
    return AxisPosition(
      onAxis: dist <= threshold,
      pk: pk,
      distanceM: dist,
      vertexIndex: bi,
      roadBearingDeg: bearingDeg(_x[bi], _y[bi], _x[bi + 1], _y[bi + 1]),
    );
  }
}

/// Détermine le sens de circulation : par le cap GPS quand le véhicule roule,
/// sinon par l'évolution du point kilométrique.
class DirectionTracker {
  TravelDirection current = TravelDirection.unknown;
  double? _refPk;

  static const double minSpeedForHeadingMs = 3; // ≈ 11 km/h
  static const double minPkChangeM = 15;

  TravelDirection update(AxisPosition p, {double? headingDeg, double speedMs = 0}) {
    if (headingDeg != null && headingDeg >= 0 && speedMs >= minSpeedForHeadingMs) {
      current = angleDiff(headingDeg, p.roadBearingDeg) < 90
          ? TravelDirection.forward
          : TravelDirection.backward;
      _refPk = p.pk;
      return current;
    }
    final ref = _refPk;
    if (ref == null) {
      _refPk = p.pk;
    } else {
      final delta = p.pk - ref;
      if (delta.abs() >= minPkChangeM) {
        current = delta > 0 ? TravelDirection.forward : TravelDirection.backward;
        _refPk = p.pk;
      }
    }
    return current;
  }

  void reset() {
    current = TravelDirection.unknown;
    _refPk = null;
  }
}
