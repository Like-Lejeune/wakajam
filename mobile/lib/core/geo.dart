import 'dart:math' as math;

/// Projection locale équirectangulaire : suffisante pour comparer des distances
/// de quelques centaines de mètres autour de l'axe, à la latitude du Cameroun.
class LocalProjection {
  LocalProjection(this.lat0, this.lon0)
      : kx = 111320.0 * math.cos(lat0 * math.pi / 180),
        ky = 110574.0;

  final double lat0;
  final double lon0;
  final double kx;
  final double ky;

  (double, double) toXY(double lon, double lat) => ((lon - lon0) * kx, (lat - lat0) * ky);
}

/// Cap en degrés (0 = nord, 90 = est) du vecteur (x1, y1) → (x2, y2).
double bearingDeg(double x1, double y1, double x2, double y2) {
  final b = math.atan2(x2 - x1, y2 - y1) * 180 / math.pi;
  return (b + 360) % 360;
}

/// Plus petit écart entre deux caps, entre 0 et 180 degrés.
double angleDiff(double a, double b) {
  final d = ((a - b) % 360 + 360) % 360;
  return d > 180 ? 360 - d : d;
}

/// Écart signé de [from] vers [to], entre -180 et 180 degrés (positif = vers la droite).
double signedAngle(double from, double to) => ((to - from) % 360 + 540) % 360 - 180;
