import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/domain/alert_engine.dart';
import 'package:wakajam/domain/models.dart';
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
  test('distance d\'annonce selon la vitesse', () {
    expect(AlertEngine.announceDistanceM(50), 300);
    expect(AlertEngine.announceDistanceM(100), 800);
    expect(AlertEngine.announceDistanceM(10), 200);
    expect(AlertEngine.announceDistanceM(150), 1000);
  });

  test('annonce une seule fois, au bon moment', () {
    final e = AlertEngine(pkg([ann('v', 'virage', 2000, attributes: {'side': 'droite', 'advised_kmh': 40})]),
        const VoicePrefs());
    // 95 km/h : sous la limite du tronçon (90 + tolérance), donc pas d'alerte de vitesse.
    expect(e.update(pk: 1000, speedKmh: 95, direction: TravelDirection.forward), isEmpty); // 1 000 m > 750
    final a = e.update(pk: 1300, speedKmh: 95, direction: TravelDirection.forward);
    expect(a.single.text, 'Virage à droite dans 700 mètres, ralentissez à 40.');
    expect(e.update(pk: 1500, speedKmh: 80, direction: TravelDirection.forward), isEmpty);
  });

  test('sens retour : regarde vers les PK décroissants', () {
    final e = AlertEngine(pkg([ann('e', 'ecole', 1000)]), const VoicePrefs());
    expect(e.update(pk: 1200, speedKmh: 50, direction: TravelDirection.forward), isEmpty);
    expect(e.update(pk: 1200, speedKmh: 50, direction: TravelDirection.backward), hasLength(1));
  });

  test('préférences : catégorie coupée non lue, danger toujours lu', () {
    final prefs = VoicePrefs(detailLevel: DetailLevel.standard, enabledCategories: {'virage'});
    final e = AlertEngine(pkg([ann('m', 'marche', 1500), ann('d', 'danger', 1600)]), prefs);
    final a = e.update(pk: 1300, speedKmh: 60, direction: TravelDirection.forward);
    expect(a.map((x) => x.key), ['d']);
    expect(a.single.priority, AlertPriority.safety);
  });

  test('limite : dernier panneau dépassé, puis excès de vitesse avec délai', () {
    var now = DateTime(2026, 12, 7, 8);
    final e = AlertEngine(pkg([ann('l', 'limitation_vitesse', 500, attributes: {'limit_kmh': 60})]),
        const VoicePrefs(), clock: () => now);
    expect(e.currentLimit(400, TravelDirection.forward), 90); // tronçon
    expect(e.currentLimit(800, TravelDirection.forward), 60); // panneau dépassé
    expect(e.update(pk: 800, speedKmh: 64, direction: TravelDirection.forward), isEmpty); // tolérance
    expect(e.update(pk: 820, speedKmh: 80, direction: TravelDirection.forward).single.key, 'speed');
    now = now.add(const Duration(seconds: 10));
    expect(e.update(pk: 840, speedKmh: 80, direction: TravelDirection.forward), isEmpty);
    now = now.add(const Duration(seconds: 25));
    expect(e.update(pk: 900, speedKmh: 80, direction: TravelDirection.forward).single.key, 'speed');
  });

  test('zone de limitation avec début et fin', () {
    final e = AlertEngine(
        pkg([ann('z', 'limitation_vitesse', 1000, pkEnd: 2000, attributes: {'limit_kmh': 50})]),
        const VoicePrefs());
    expect(e.currentLimit(1500, TravelDirection.unknown), 50);
    expect(e.currentLimit(2500, TravelDirection.forward), 90);
  });
}
