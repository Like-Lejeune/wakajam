import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/core/geo.dart';
import 'package:wakajam/domain/alert_engine.dart';
import 'package:wakajam/domain/axis_locator.dart';
import 'package:wakajam/domain/models.dart';
import 'package:wakajam/domain/phrases.dart';
import 'package:wakajam/domain/road_scene.dart';
import 'package:wakajam/domain/voice_prefs.dart';

RoadAnnotation ann(String id, String category, double pk,
        {Map<String, dynamic> attributes = const {}, double? pkEnd, String direction = 'both'}) =>
    RoadAnnotation(
      id: id,
      category: category,
      pk: pk,
      pkEnd: pkEnd,
      direction: direction,
      attributes: attributes,
      voiceNote: null,
      lon: 0,
      lat: 0,
    );

AxisPackage pkg(List<RoadAnnotation> anns) => AxisPackage(
      format: 1,
      version: 1,
      axisId: 1,
      axisCode: 'T',
      axisName: 'Test',
      lengthM: 10000,
      vertices: const [Vertex(0, 0, 0), Vertex(0.09, 0, 10000)],
      segments: const [SegmentInfo(index: 0, pkStart: 0, pkEnd: 10000, speedLimitKmh: 90)],
      annotations: anns,
    );

void main() {
  final anns = [
    ann('trou', 'nid_de_poule', 1200),
    ann('lim', 'limitation_vitesse', 1400, attributes: {'limit_kmh': 50}),
    ann('loin', 'virage', 3000, attributes: {'dangerous': true}),
    ann('passe', 'pont', 950),
    ann('aller', 'danger', 1300, direction: 'forward'),
    ann('zone', 'village', 800, pkEnd: 1100),
  ];

  group('RoadScene.around', () {
    test('sens aller : éléments devant, triés, avec leur forme', () {
      final items = RoadScene.around(anns, 1000, TravelDirection.forward);
      expect(items.map((i) => i.annotation.id), ['zone', 'passe', 'trou', 'aller', 'lim']);
      final trou = items.firstWhere((i) => i.annotation.id == 'trou');
      expect(trou.distanceM, 200);
      expect(trou.kind, SceneKind.onRoad);
      final lim = items.firstWhere((i) => i.annotation.id == 'lim');
      expect(lim.kind, SceneKind.limitSign);
      expect(lim.limitKmh, 50);
      expect(lim.label, 'Limite 50');
      // Le pont dépassé de 50 m reste dessiné derrière la voiture.
      expect(items.firstWhere((i) => i.annotation.id == 'passe').distanceM, -50);
      // Zone : début dépassé, fin devant.
      final zone = items.firstWhere((i) => i.annotation.id == 'zone');
      expect(zone.distanceM, -200);
      expect(zone.endDistanceM, 100);
    });

    test('sens retour : distances inversées, élément « aller » ignoré', () {
      final items = RoadScene.around(anns, 1500, TravelDirection.backward);
      final ids = items.map((i) => i.annotation.id).toList();
      expect(ids, isNot(contains('aller')));
      expect(items.firstWhere((i) => i.annotation.id == 'lim').distanceM, 100);
      expect(items.firstWhere((i) => i.annotation.id == 'trou').distanceM, 300);
      final zone = items.firstWhere((i) => i.annotation.id == 'zone');
      expect(zone.distanceM, 400); // on arrive par le PK de fin
      expect(zone.endDistanceM, 700);
    });

    test('sens inconnu : rien à dessiner', () {
      expect(RoadScene.around(anns, 1000, TravelDirection.unknown), isEmpty);
    });

    test('formes par catégorie', () {
      expect(RoadScene.kindOf('chaussee_degradee'), SceneKind.onRoad);
      expect(RoadScene.kindOf('pont'), SceneKind.bridge);
      expect(RoadScene.kindOf('aire_repos'), SceneKind.place);
      expect(RoadScene.kindOf('ecole'), SceneKind.warningSign);
    });

    test('les signalements en cours font partie de la scène', () {
      final e = AlertEngine(pkg(anns), const VoicePrefs());
      e.live = [ann('r:1', 'danger', 1100, attributes: {'label': 'accident'})];
      final items = RoadScene.fromEngine(e, 1000, TravelDirection.forward);
      final r = items.firstWhere((i) => i.annotation.id == 'r:1');
      expect(r.isReport, isTrue);
      expect(r.label, 'Accident');
    });
  });

  test('prochain danger : le plus proche devant, dans le bon sens', () {
    final e = AlertEngine(pkg(anns), const VoicePrefs());
    final n = e.nextHazard(1000, TravelDirection.forward)!;
    expect(n.annotation.id, 'trou');
    expect(n.distanceM, 200);
    expect(e.nextHazard(1000, TravelDirection.unknown), isNull);
    expect(e.nextHazard(1250, TravelDirection.forward)!.annotation.id, 'aller');
  });

  test('libellés courts', () {
    expect(Phrases.shortDistance(243), '240 m');
    expect(Phrases.shortDistance(4), '10 m');
    expect(Phrases.shortDistance(1430), '1,4 km');
    expect(Phrases.shortLabel(ann('v', 'virage', 0, attributes: {'dangerous': true, 'side': 'gauche'})),
        'Virage dangereux à gauche');
  });

  group('virage à venir', () {
    // Axe vers l'est sur 1 113 m, puis vers le nord : virage à gauche au PK 1113.
    const vertices = [Vertex(10.00, 0.0, 0), Vertex(10.01, 0.0, 1113), Vertex(10.01, 0.01, 2219)];
    final locator = AxisLocator(vertices);

    test('cap de la route selon le PK', () {
      expect(locator.bearingAtPk(500), closeTo(90, 0.5));
      expect(locator.bearingAtPk(1500), closeTo(0, 0.5));
      expect(locator.bearingAtPk(-10), closeTo(90, 0.5));
      expect(locator.bearingAtPk(5000), closeTo(0, 0.5));
    });

    test('aller : virage à gauche ; retour : virage à droite', () {
      expect(locator.bendAhead(1000, TravelDirection.forward), closeTo(-90, 1));
      expect(locator.bendAhead(1300, TravelDirection.backward), closeTo(90, 1));
      expect(locator.bendAhead(300, TravelDirection.forward), closeTo(0, 0.5));
      expect(locator.bendAhead(1000, TravelDirection.unknown), 0);
    });

    test('écart signé entre deux caps', () {
      expect(signedAngle(350, 10), closeTo(20, 1e-9));
      expect(signedAngle(10, 350), closeTo(-20, 1e-9));
      expect(signedAngle(90, 0), closeTo(-90, 1e-9));
    });
  });
}
