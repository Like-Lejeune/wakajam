import 'dart:math' as math;

import 'models.dart';
import 'phrases.dart';
import 'voice_prefs.dart';

enum AlertPriority { normal, safety }

class RoadAlert {
  const RoadAlert({required this.key, required this.text, required this.priority});

  final String key;
  final String text;
  final AlertPriority priority;
}

/// Décide quoi annoncer, et quand, à partir de la position sur l'axe.
class AlertEngine {
  AlertEngine(this.pkg, this.prefs, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final AxisPackage pkg;
  VoicePrefs prefs;
  final DateTime Function() _clock;

  final Set<String> _announced = {};
  TravelDirection _dir = TravelDirection.unknown;
  DateTime? _lastSpeedAlert;

  /// Signalements des conducteurs en cours (téléchargés quand le réseau le permet).
  List<RoadAnnotation> live = const [];

  Iterable<RoadAnnotation> get _all sync* {
    yield* pkg.annotations;
    yield* live;
  }

  static const Duration speedAlertCooldown = Duration(seconds: 30);
  static const double hazardLookaheadM = 10000;

  /// Distance d'annonce selon la vitesse : 300 m à 50 km/h, 800 m à 100 km/h.
  static double announceDistanceM(double speedKmh) =>
      (10 * speedKmh - 200).clamp(200, 1000).toDouble();

  /// Marge tolérée au-dessus de la limite avant d'alerter.
  static double tolerance(int limit) => math.max(5.0, limit * 0.1);

  /// Distance restante jusqu'à l'annotation dans le sens de circulation (négative si dépassée).
  static double distanceAhead(RoadAnnotation a, double pk, TravelDirection dir) =>
      dir == TravelDirection.backward ? pk - (a.pkEnd ?? a.pk) : a.pk - pk;

  List<RoadAlert> update({
    required double pk,
    required double speedKmh,
    required TravelDirection direction,
  }) {
    if (direction != _dir) {
      _announced.clear();
      _dir = direction;
    }
    final alerts = <RoadAlert>[];

    if (direction != TravelDirection.unknown) {
      final reach = announceDistanceM(speedKmh);
      for (final a in _all) {
        if (!a.appliesTo(direction) || _announced.contains(a.id)) continue;
        final d = distanceAhead(a, pk, direction);
        if (d <= 0 || d > reach) continue;
        _announced.add(a.id);
        if (!prefs.shouldRead(a.category)) continue;
        alerts.add(RoadAlert(
          key: a.id,
          text: Phrases.forAnnotation(a, d),
          priority: prefs.isSafety(a.category) ? AlertPriority.safety : AlertPriority.normal,
        ));
      }
    }

    final limit = currentLimit(pk, direction);
    if (limit != null && speedKmh > limit + tolerance(limit)) {
      final now = _clock();
      final last = _lastSpeedAlert;
      if (last == null || now.difference(last) >= speedAlertCooldown) {
        _lastSpeedAlert = now;
        alerts.add(RoadAlert(
          key: 'speed',
          text: Phrases.speeding(speedKmh, limit),
          priority: AlertPriority.safety,
        ));
      }
    }

    alerts.sort((a, b) => b.priority.index.compareTo(a.priority.index));
    return alerts;
  }

  /// Limite en vigueur : zone de limitation qui contient le PK, sinon dernier
  /// panneau dépassé dans le sens de circulation, sinon limite du tronçon.
  int? currentLimit(double pk, TravelDirection dir) {
    RoadAnnotation? lastSign;
    var nearestBehind = double.infinity;
    for (final a in pkg.annotations) {
      if (a.category != 'limitation_vitesse' || !a.appliesTo(dir)) continue;
      final value = a.attributes['limit_kmh'];
      if (value is! num) continue;
      final end = a.pkEnd;
      if (end != null) {
        if (pk >= a.pk && pk <= end) return value.round();
        continue;
      }
      if (dir == TravelDirection.unknown) continue;
      final behind = dir == TravelDirection.forward ? pk - a.pk : a.pk - pk;
      if (behind >= 0 && behind < nearestBehind) {
        nearestBehind = behind;
        lastSign = a;
      }
    }
    final sign = lastSign;
    if (sign != null) return (sign.attributes['limit_kmh'] as num).round();
    return pkg.segmentAt(pk)?.speedLimitKmh;
  }

  /// Annotations validées et signalements en cours.
  Iterable<RoadAnnotation> get allAnnotations => _all;

  static const Set<String> hazardCategories = {
    'danger', 'virage', 'nid_de_poule', 'chaussee_degradee', 'pont',
  };

  /// Prochain danger dans le sens de circulation, à moins de 10 km.
  ({RoadAnnotation annotation, double distanceM})? nextHazard(double pk, TravelDirection dir) {
    if (dir == TravelDirection.unknown) return null;
    RoadAnnotation? best;
    var bestD = double.infinity;
    for (final a in _all) {
      if (!a.appliesTo(dir) || !hazardCategories.contains(a.category)) continue;
      final d = distanceAhead(a, pk, dir);
      if (d > 0 && d < bestD && d <= hazardLookaheadM) {
        bestD = d;
        best = a;
      }
    }
    final b = best;
    return b == null ? null : (annotation: b, distanceM: bestD);
  }

  /// Réponse à « prochain danger ? ».
  String nextHazardPhrase(double pk, TravelDirection dir) {
    if (dir == TravelDirection.unknown) return Phrases.directionUnknown;
    final next = nextHazard(pk, dir);
    if (next == null) return Phrases.noHazardAhead;
    final (:annotation, :distanceM) = next;
    if (distanceM >= 1000) {
      final km = (distanceM / 1000).toStringAsFixed(1).replaceAll('.', ',');
      return Phrases.forAnnotation(annotation, 0).replaceFirst('dans 50 mètres', 'dans $km kilomètres');
    }
    return Phrases.forAnnotation(annotation, distanceM);
  }

  /// Signalements dépassés depuis peu (entre 30 et 300 m derrière) : on demande
  /// au conducteur s'ils sont toujours là. Chacun n'est demandé qu'une fois.
  RoadAnnotation? reportToConfirm(double pk, TravelDirection dir) {
    if (dir == TravelDirection.unknown) return null;
    for (final a in live) {
      if (_asked.contains(a.id)) continue;
      final behind = -distanceAhead(a, pk, dir);
      if (behind >= 30 && behind <= 300) {
        _asked.add(a.id);
        return a;
      }
    }
    return null;
  }

  final Set<String> _asked = {};
}
