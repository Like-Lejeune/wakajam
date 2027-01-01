import 'alert_engine.dart';
import 'models.dart';
import 'phrases.dart';

/// Comment un élément est dessiné sur la vue route.
enum SceneKind {
  /// Sur la chaussée : nid-de-poule, chaussée dégradée, danger signalé.
  onRoad,

  /// Panneau de limitation de vitesse au bord de la route.
  limitSign,

  /// Panneau d'avertissement au bord de la route : virage, village, école, marché.
  warningSign,

  /// Pont : garde-corps de part et d'autre de la chaussée.
  bridge,

  /// Lieu utile au bord de la route : station, aire de repos, hôpital, gendarmerie.
  place,
}

/// Un élément de la route visible devant (ou juste derrière) le conducteur.
class SceneItem {
  const SceneItem({
    required this.annotation,
    required this.distanceM,
    required this.kind,
    required this.label,
    this.endDistanceM,
  });

  final RoadAnnotation annotation;

  /// Distance dans le sens de circulation (négative : déjà dépassé).
  final double distanceM;

  /// Pour une zone (PK de fin connu) : distance jusqu'à la fin de la zone.
  final double? endDistanceM;

  final SceneKind kind;
  final String label;

  String get category => annotation.category;
  bool get isReport => annotation.isReport;

  int? get limitKmh {
    final v = annotation.attributes['limit_kmh'];
    return v is num ? v.round() : null;
  }

  /// Côté du virage, si l'agent l'a indiqué : 'gauche' ou 'droite'.
  String? get side {
    final v = annotation.attributes['side'];
    return v is String ? v : null;
  }
}

/// Choisit les éléments à dessiner autour de la position du conducteur.
class RoadScene {
  RoadScene._();

  static SceneKind kindOf(String category) => switch (category) {
        'nid_de_poule' || 'chaussee_degradee' || 'danger' => SceneKind.onRoad,
        'limitation_vitesse' => SceneKind.limitSign,
        'pont' => SceneKind.bridge,
        'station_service' || 'aire_repos' || 'hopital' || 'gendarmerie' => SceneKind.place,
        _ => SceneKind.warningSign,
      };

  /// Éléments entre [behindM] derrière et [aheadM] devant, triés du plus proche au plus loin.
  /// Sans sens de circulation connu, la scène reste vide : on ne sait pas ce qui est « devant ».
  static List<SceneItem> around(
    Iterable<RoadAnnotation> annotations,
    double pk,
    TravelDirection dir, {
    double aheadM = 600,
    double behindM = 120,
  }) {
    if (dir == TravelDirection.unknown) return const [];
    final items = <SceneItem>[];
    for (final a in annotations) {
      if (!a.appliesTo(dir)) continue;
      final start = dir == TravelDirection.backward ? pk - (a.pkEnd ?? a.pk) : a.pk - pk;
      final end = a.pkEnd == null ? null : (dir == TravelDirection.backward ? pk - a.pk : a.pkEnd! - pk);
      final last = end ?? start;
      if (last < -behindM || start > aheadM) continue;
      items.add(SceneItem(
        annotation: a,
        distanceM: start,
        endDistanceM: end,
        kind: kindOf(a.category),
        label: Phrases.shortLabel(a),
      ));
    }
    items.sort((x, y) => x.distanceM.compareTo(y.distanceM));
    return items;
  }

  /// Raccourci : les éléments d'un moteur d'alertes (annotations + signalements en cours).
  static List<SceneItem> fromEngine(AlertEngine engine, double pk, TravelDirection dir) =>
      around(engine.allAnnotations, pk, dir);
}
