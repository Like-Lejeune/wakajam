// Aperçu de la vue route, enregistré en image par la CI (étape « Aperçu »).
// Lancer à la main : flutter test --update-goldens --tags apercu
@Tags(['apercu'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/domain/models.dart';
import 'package:wakajam/domain/road_scene.dart';
import 'package:wakajam/ui/road_view.dart';

RoadAnnotation ann(String id, String category, double pk, {Map<String, dynamic> attributes = const {}, double? pkEnd}) =>
    RoadAnnotation(id: id, category: category, pk: pk, pkEnd: pkEnd, direction: 'both', attributes: attributes, voiceNote: null, lon: 0, lat: 0);

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(File('assets/fonts/$f').readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await loadFont('Sora', ['Sora-Bold.ttf', 'Sora-ExtraBold.ttf']);
    await loadFont('Inter', ['Inter-Regular.ttf', 'Inter-Medium.ttf', 'Inter-SemiBold.ttf']);
  });

  final anns = [
    ann('a', 'nid_de_poule', 42760),
    ann('r:1', 'danger', 42860, attributes: {'label': 'véhicule en panne'}),
    ann('c', 'limitation_vitesse', 42900, attributes: {'limit_kmh': 50}),
    ann('d', 'virage', 42830, attributes: {'side': 'droite', 'dangerous': true}),
    ann('g', 'station_service', 42700),
  ];

  for (final (name, bend) in [('droit', 0.0), ('virage', 30.0)]) {
    testWidgets('aperçu $name', (tester) async {
      tester.view.physicalSize = const Size(780, 1400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RoadView(
          active: true,
          pk: 42620,
          pkAt: DateTime.now(),
          speedKmh: 72,
          direction: TravelDirection.forward,
          items: RoadScene.around(anns, 42620, TravelDirection.forward),
          bendDeg: bend,
        ),
      ));
      await expectLater(find.byType(RoadView), matchesGoldenFile('vue_route_$name.png'));
      await tester.pumpWidget(const SizedBox()); // arrête le défilement
    });
  }
}
