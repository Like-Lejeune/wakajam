// Aperçus des écrans hors conduite, enregistrés en image par la CI.
@Tags(['apercu'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/domain/trip_stats.dart';
import 'package:wakajam/ui/account_screen.dart';
import 'package:wakajam/ui/home_screen.dart';
import 'package:wakajam/ui/offers_screen.dart';
import 'package:wakajam/ui/onboarding_screen.dart';
import 'package:wakajam/ui/prepare_screen.dart';
import 'package:wakajam/ui/summary_screen.dart';
import 'package:wakajam/ui/theme.dart';

import '../support/fakes.dart';

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(File(f).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await loadFont('Sora', ['assets/fonts/Sora-Bold.ttf', 'assets/fonts/Sora-ExtraBold.ttf']);
    await loadFont('Inter',
        ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-Medium.ttf', 'assets/fonts/Inter-SemiBold.ttf']);
    final root = Platform.environment['FLUTTER_ROOT'];
    final icons = '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    if (root != null && File(icons).existsSync()) await loadFont('MaterialIcons', [icons]);
  });

  Future<void> snap(WidgetTester tester, String name, Widget screen) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildWakaTheme(Brightness.light),
      home: screen,
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$name.png'));
  }

  final fleet = {
    'GET /organizations/mine': (Object? _) => [
          {'id': 'o1', 'type': 'flotte', 'name': 'Voyages Confort', 'role': 'chauffeur'},
        ],
  };

  testWidgets('premier lancement 1', (t) async =>
      snap(t, 'v1_lancement_1', OnboardingScreen(services: fakeApp().services, onDone: (_) {})));
  testWidgets('premier lancement 3', (t) async =>
      snap(t, 'v1_lancement_3', OnboardingScreen(services: fakeApp().services, onDone: (_) {}, initialPage: 2)));
  testWidgets('accueil', (t) async => snap(t, 'v1_accueil', HomeScreen(services: fakeApp().services)));
  testWidgets('préparer', (t) async =>
      snap(t, 'v1_preparer', PrepareScreen(services: fakeApp().services, pkg: testPackage())));
  testWidgets('compte', (t) async => snap(t, 'v1_compte', AccountScreen(services: fakeApp(server: FakeServer(fleet)).services)));
  testWidgets('offres', (t) async => snap(
      t,
      'v1_offres',
      OffersScreen(
          services: fakeApp(
        server: FakeServer({'GET /billing/providers': (_) => ['mtn_momo', 'orange_money']}),
        paymentsOpen: true,
      ).services)));
  testWidgets('résumé', (t) async {
    final s = TripStats()
      ..distanceM = 238400
      ..drivingS = 3 * 3600 + 42 * 60
      ..maxSpeedKmh = 104
      ..speedingEpisodes = 3
      ..overLimitS = 160
      ..reportsSent = 2;
    await snap(t, 'v1_resume', SummaryScreen(axisName: 'Yaoundé – Douala (N3)', stats: s, shared: true));
  });
}
