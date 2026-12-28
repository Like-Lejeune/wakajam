import 'dart:math' as math;

import 'alert_engine.dart';

/// Résumé d'un trajet, calculé sur le téléphone pendant le guidage (rien n'est envoyé pour cela).
/// Mêmes seuils que le score du serveur : tolérance de 10 % (5 km/h au moins), excès d'au moins 5 secondes.
class TripStats {
  static const double maxGapS = 10; // au-delà, coupure GPS : l'intervalle n'est pas compté
  static const double minEpisodeS = 5;

  double distanceM = 0;
  double drivingS = 0;
  double overLimitS = 0;
  double maxSpeedKmh = 0;
  int speedingEpisodes = 0;
  int reportsSent = 0;
  int alertsSpoken = 0;

  DateTime? _prevTime;
  double? _prevPk;
  double _episodeS = 0;

  double get averageSpeedKmh => drivingS <= 0 ? 0 : distanceM / drivingS * 3.6;

  /// En dessous, le trajet est trop court pour en tirer quelque chose.
  bool get isMeaningful => distanceM >= 500;

  void addPoint({required DateTime time, required double pk, required double speedKmh, int? limit}) {
    maxSpeedKmh = math.max(maxSpeedKmh, speedKmh);
    final t0 = _prevTime;
    final pk0 = _prevPk;
    _prevTime = time;
    _prevPk = pk;
    final over = limit != null && speedKmh > limit + AlertEngine.tolerance(limit);
    if (!over) _episodeS = 0;
    if (t0 == null || pk0 == null) return;
    final dt = time.difference(t0).inMilliseconds / 1000;
    if (dt <= 0 || dt > maxGapS) {
      _episodeS = 0;
      return;
    }
    // Un saut impossible (plus de 60 m/s) est une erreur GPS
    final step = (pk - pk0).abs();
    if (step <= dt * 60) distanceM += step;
    if (speedKmh >= 3) drivingS += dt;
    if (over) {
      overLimitS += dt;
      final before = _episodeS;
      _episodeS += dt;
      if (before < minEpisodeS && _episodeS >= minEpisodeS) speedingEpisodes++;
    }
  }

  /// Sortie de l'axe : le prochain point ne doit pas être relié au précédent.
  void breakContinuity() {
    _prevTime = null;
    _prevPk = null;
    _episodeS = 0;
  }
}
