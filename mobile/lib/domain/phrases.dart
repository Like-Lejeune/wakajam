import 'dart:math' as math;

import 'models.dart';

/// Phrases lues par le guide vocal (français).
class Phrases {
  static String distance(double d) {
    if (d >= 950) return '1 kilomètre';
    final r = math.max(50, (d / 50).round() * 50);
    return '$r mètres';
  }

  static int? _int(Object? v) => v is num ? v.round() : null;

  static String forAnnotation(RoadAnnotation a, double distanceM) {
    final dans = 'dans ${distance(distanceM)}';
    final at = a.attributes;
    final advised = _int(at['advised_kmh']);
    final ralentir = advised != null ? ', ralentissez à $advised' : '';

    final String s;
    switch (a.category) {
      case 'limitation_vitesse':
        final limit = _int(at['limit_kmh']);
        s = limit != null
            ? 'Limitation à $limit kilomètres heure $dans'
            : 'Changement de limitation $dans';
      case 'virage':
        final side = at['side'];
        final cote = side == 'droite' ? ' à droite' : (side == 'gauche' ? ' à gauche' : '');
        final type = at['dangerous'] == true ? 'Virage dangereux' : 'Virage';
        s = '$type$cote $dans$ralentir';
      case 'pont':
        s = '${at['narrow'] == true ? 'Pont étroit' : 'Pont'} $dans$ralentir';
      case 'village':
        s = 'Traversée de village $dans, attention aux piétons';
      case 'ecole':
        s = 'École $dans, ralentissez';
      case 'marche':
        s = 'Marché en bord de route $dans';
      case 'nid_de_poule':
        s = 'Nids-de-poule $dans';
      case 'chaussee_degradee':
        s = 'Chaussée dégradée $dans$ralentir';
      case 'danger':
        final label = at['label'];
        s = label is String && label.isNotEmpty
            ? 'Attention, $label $dans'
            : 'Attention, danger $dans';
      case 'station_service':
        s = 'Station-service $dans';
      case 'aire_repos':
        s = 'Aire de repos $dans';
      case 'hopital':
        s = 'Hôpital $dans';
      case 'gendarmerie':
        s = 'Poste de gendarmerie $dans';
      default:
        s = 'Point signalé $dans';
    }

    final note = a.voiceNote?.trim();
    return (note != null && note.isNotEmpty) ? '$s. $note.' : '$s.';
  }

  static String speeding(double speedKmh, int limit) =>
      'Attention, vous roulez à ${speedKmh.round()}. Limite $limit.';

  static String axisJoined(String name) => 'Guidage actif sur l\'axe $name.';
  static const String axisLeft = 'Vous avez quitté l\'axe. Guidage en pause.';
  static const String noHazardAhead = 'Aucun danger signalé dans les 10 prochains kilomètres.';
  static const String directionUnknown = 'Sens de circulation pas encore déterminé.';
}
