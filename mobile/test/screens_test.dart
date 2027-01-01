import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/services/gps_service.dart';
import 'package:wakajam/ui/account_screen.dart';
import 'package:wakajam/ui/delete_account_screen.dart';
import 'package:wakajam/ui/home_screen.dart';
import 'package:wakajam/ui/login_screen.dart';
import 'package:wakajam/ui/offers_screen.dart';
import 'package:wakajam/ui/onboarding_screen.dart';
import 'package:wakajam/ui/prepare_screen.dart';

import 'support/fakes.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget screen, {Size size = const Size(1080, 2400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 3; // 360 points de large : un petit téléphone
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder f) =>
      tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);

  Map<String, dynamic> bodyOf(FakeServer s, String route) => jsonDecode(s.to(route).last.body) as Map<String, dynamic>;

  group('accueil', () {
    testWidgets('axe prêt, axe à télécharger, téléchargement', (tester) async {
      final app = fakeApp();
      await show(tester, HomeScreen(services: app.services));
      expect(find.text('Bonjour Awa'), findsOneWidget);
      expect(find.text('Prêt sans internet · 243 km'), findsOneWidget);
      await tap(tester, find.text('Télécharger'));
      expect(app.store.packages.keys, containsAll([1, 2])); // achat fermé : aucune limite
      expect(find.text('Préparer le trajet'), findsNWidgets(2));
    });

    testWidgets('hors connexion : les axes téléchargés restent utilisables', (tester) async {
      final app = fakeApp()..server.offline = true;
      await show(tester, HomeScreen(services: app.services));
      expect(find.text('Pas de connexion'), findsOneWidget);
      await tap(tester, find.text('Préparer le trajet'));
      expect(find.byType(PrepareScreen), findsOneWidget);
      expect(find.text('Signalements indisponibles sans internet'), findsOneWidget);
    });

    testWidgets('achat ouvert : un seul axe en gratuit, remplaçable', (tester) async {
      final app = fakeApp(server: FakeServer({'GET /billing/providers': (_) => ['mtn_momo']}), paymentsOpen: true);
      await show(tester, HomeScreen(services: app.services));
      await tap(tester, find.text('Télécharger'));
      expect(find.text('Un axe hors ligne en gratuit'), findsOneWidget);
      await tap(tester, find.text('Remplacer'));
      expect(app.store.packages.keys, [2]);
    });

    testWidgets('compte refusé par le serveur : retour à la connexion', (tester) async {
      final app = fakeApp(server: FakeServer({'GET /axes': (_) => reply({'detail': 'Compte inactif'}, 401)}));
      await show(tester, HomeScreen(services: app.services));
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });

  group('préparer le trajet', () {
    testWidgets('sens, GPS, signalements, puis accord demandé une fois', (tester) async {
      final app = fakeApp();
      await show(tester, PrepareScreen(services: app.services, pkg: testPackage()));
      expect(find.text('GPS prêt'), findsOneWidget);
      expect(find.text('Vers Douala'), findsOneWidget);
      expect(find.text('Vers Yaoundé'), findsOneWidget);
      expect(find.text('2 dangers sur la carte'), findsOneWidget); // la station-service n'en est pas un
      expect(find.text('1 signalement en cours'), findsOneWidget);
      await tap(tester, find.text('Vers Douala'));
      expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
      await tester.tap(find.text('Démarrer'));
      await tester.pumpAndSettle();
      expect(find.text('Aider à améliorer la carte ?'), findsOneWidget);
    });

    testWidgets('position à autoriser depuis l\'écran', (tester) async {
      final app = fakeApp()..gps.current = GpsStatus.notAllowed;
      await show(tester, PrepareScreen(services: app.services, pkg: testPackage()));
      await tap(tester, find.text('Autoriser'));
      expect(find.text('GPS prêt'), findsOneWidget);
    });
  });

  testWidgets('premier lancement : quatre étapes, voix testée, puis terminé', (tester) async {
    final app = fakeApp()..gps.current = GpsStatus.notAllowed;
    var done = false;
    await show(tester, OnboardingScreen(services: app.services, onDone: (_) => done = true));
    await tap(tester, find.text('Continuer'));
    await tap(tester, find.text('Autoriser'));
    expect(find.text('Position autorisée'), findsOneWidget);
    await tap(tester, find.text('Continuer'));
    expect(find.text('Ouvrir les réglages'), findsOneWidget);
    await tap(tester, find.text('Continuer'));
    await tap(tester, find.text('Écouter le guide'));
    expect(app.voice.said.single, contains('votre guide WakaJam'));
    await tap(tester, find.text('Terminer'));
    expect(done, isTrue);
    expect(app.store.ready, isTrue);
  });

  group('mon compte', () {
    testWidgets('partager son score active aussi les trajets, et inversement', (tester) async {
      final app = fakeApp();
      await show(tester, AccountScreen(services: app.services));
      await tap(tester, find.text('Partager mon score avec ma flotte'));
      expect(bodyOf(app.server, 'PUT /me/consents'), {'telemetry': true, 'score_sharing': true});
      expect(app.store.consent, isTrue);
      expect(app.services.recorder.enabled, isTrue);
      await tap(tester, find.text('Partager mes trajets'));
      expect(bodyOf(app.server, 'PUT /me/consents'), {'telemetry': false, 'score_sharing': false});
      expect(app.services.recorder.enabled, isFalse);
    });

    testWidgets('sans réseau, un refus est respecté tout de suite ; un accord attend', (tester) async {
      final app = fakeApp(server: FakeServer({'GET /me/consents': (_) => {'telemetry': true, 'score_sharing': false}}));
      app.store.consent = true;
      app.services.recorder.enabled = true;
      await show(tester, AccountScreen(services: app.services));
      app.server.offline = true;
      await tap(tester, find.text('Partager mes trajets'));
      expect(app.store.consent, isFalse);
      expect(app.services.recorder.enabled, isFalse);
      await tap(tester, find.text('Partager mes trajets'));
      expect(app.store.consent, isFalse);
    });

    testWidgets('quitter sa flotte', (tester) async {
      var member = true;
      final app = fakeApp(
        server: FakeServer({
          'GET /organizations/mine': (_) => [
                if (member) {'id': 'o1', 'type': 'flotte', 'name': 'Voyages Confort', 'role': 'chauffeur'},
              ],
          'DELETE /organizations/o1/members/u1': (_) {
            member = false;
            return reply(null, 204);
          },
        }),
      );
      await show(tester, AccountScreen(services: app.services));
      expect(find.text('Voyages Confort'), findsOneWidget);
      await tap(tester, find.text('Quitter'));
      await tap(tester, find.widgetWithText(FilledButton, 'Quitter'));
      expect(find.text('Voyages Confort'), findsNothing);
    });

    testWidgets('déconnexion : rien du compte ne reste sur le téléphone', (tester) async {
      final app = fakeApp();
      app.store.consent = true;
      await show(tester, AccountScreen(services: app.services));
      await scrollTo(tester, find.text('Se déconnecter'));
      await tap(tester, find.text('Se déconnecter'));
      await tap(tester, find.widgetWithText(FilledButton, 'Se déconnecter'));
      expect(app.store.cleared, isTrue);
      expect(app.auth.value, isNull);
      expect(app.store.packages, isNotEmpty);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('suppression : mauvais mot de passe, puis le bon', (tester) async {
      final app = fakeApp(
        server: FakeServer({
          'POST /me/delete': (r) => (jsonDecode(r.body) as Map)['password'] == 'motdepasse'
              ? reply(null, 204)
              : reply({'detail': 'Mot de passe incorrect'}, 403),
        }),
      );
      await show(tester, DeleteAccountScreen(services: app.services));
      await tester.enterText(find.byType(TextField), 'faux');
      await tester.pump();
      await tap(tester, find.text('Supprimer définitivement'));
      expect(find.text('Mot de passe incorrect'), findsOneWidget);
      expect(app.auth.value, isNotNull);
      await tester.enterText(find.byType(TextField), 'motdepasse');
      await tester.pump();
      await tap(tester, find.text('Supprimer définitivement'));
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(app.auth.value, isNull);
    });
  });

  group('mon offre', () {
    testWidgets('version Play Store : ni prix ni achat, même si le serveur vend', (tester) async {
      final app = fakeApp(server: FakeServer({'GET /billing/providers': (_) => ['mtn_momo']}));
      await show(tester, OffersScreen(services: app.services));
      expect(find.text('WakaJam gratuit'), findsOneWidget);
      expect(find.textContaining('FCFA'), findsNothing);
      expect(find.textContaining('Premium'), findsNothing);
    });

    testWidgets('achat par MoMo : attente, un seul paiement à la fois, succès', (tester) async {
      var state = 'en_attente';
      Map<String, Object?> pay(Object? _) => {
            'id': 'p1',
            'status': state,
            'instructions': 'Validez le paiement sur votre téléphone (menu MoMo *126#).',
            'failure_reason': null,
            'subscription_ends_at': state == 'reussi' ? '2027-02-04T08:00:00Z' : null,
          };
      final app = fakeApp(
        server: FakeServer({
          'GET /billing/providers': (_) => ['mtn_momo'],
          'POST /billing/checkout': (r) => reply(pay(r), 201),
          'GET /billing/payments/p1': pay,
        }),
        paymentsOpen: true,
      );
      await show(tester, OffersScreen(services: app.services));
      await tap(tester, find.text('Premium semaine'));
      await tester.ensureVisible(find.textContaining('Payer 1'));
      await tester.tap(find.textContaining('Payer 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(bodyOf(app.server, 'POST /billing/checkout'),
          {'plan_code': 'premium_semaine', 'provider': 'mtn_momo', 'phone': '677123456'});
      expect(find.text('Validez sur votre téléphone'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      state = 'reussi';
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Paiement reçu, merci'), findsOneWidget);
    });

    testWidgets('paiement refusé : la raison, et on peut recommencer', (tester) async {
      final app = fakeApp(
        server: FakeServer({
          'GET /billing/providers': (_) => ['mtn_momo', 'orange_money'],
          'POST /billing/checkout': (_) =>
              reply({'id': 'p1', 'status': 'echoue', 'failure_reason': 'Solde insuffisant'}, 201),
        }),
        paymentsOpen: true,
      );
      await show(tester, OffersScreen(services: app.services));
      await tap(tester, find.text('Orange Money'));
      await tap(tester, find.textContaining('Payer 3'));
      expect(bodyOf(app.server, 'POST /billing/checkout')['provider'], 'orange_money');
      expect(find.text('Solde insuffisant'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
    });
  });
}
