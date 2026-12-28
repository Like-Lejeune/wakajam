import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/domain/models.dart';
import 'package:wakajam/domain/road_scene.dart';
import 'package:wakajam/ui/road_view.dart';

RoadAnnotation ann(String id, String category, double pk, {Map<String, dynamic> attributes = const {}, double? pkEnd}) =>
    RoadAnnotation(
      id: id,
      category: category,
      pk: pk,
      pkEnd: pkEnd,
      direction: 'both',
      attributes: attributes,
      voiceNote: null,
      lon: 0,
      lat: 0,
    );

void main() {
  // Un élément de chaque forme, pour dessiner tous les cas.
  final anns = [
    ann('a', 'nid_de_poule', 1100),
    ann('b', 'chaussee_degradee', 1150),
    ann('r:1', 'danger', 1180, attributes: {'label': 'accident'}),
    ann('c', 'limitation_vitesse', 1200, attributes: {'limit_kmh': 50}),
    ann('d', 'virage', 1250, attributes: {'side': 'gauche', 'dangerous': true}),
    ann('e', 'pont', 1280),
    ann('f', 'village', 1050, pkEnd: 1300),
    ann('g', 'station_service', 1320),
  ];

  Future<void> pumpRoad(WidgetTester tester, {required bool active, double bend = 0, TravelDirection dir = TravelDirection.forward}) {
    return tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 390,
        height: 700,
        child: RoadView(
          active: active,
          pk: 1000,
          pkAt: DateTime.now(),
          speedKmh: 72,
          direction: dir,
          items: RoadScene.around(anns, 1000, dir),
          bendDeg: bend,
        ),
      ),
    ));
  }

  testWidgets('dessine tous les éléments sans erreur, à l\'arrêt', (tester) async {
    await pumpRoad(tester, active: false);
    expect(find.byType(RoadView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('défile en roulant, dans un virage, puis s\'arrête proprement', (tester) async {
    await pumpRoad(tester, active: true, bend: -40);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    await pumpRoad(tester, active: true, bend: 35, dir: TravelDirection.backward);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
