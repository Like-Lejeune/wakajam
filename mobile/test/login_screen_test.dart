import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wakajam/data/api_client.dart';
import 'package:wakajam/data/auth_store.dart';
import 'package:wakajam/ui/login_screen.dart';

/// Jeton gardé en mémoire (pas de stockage chiffré dans les tests).
class MemoryAuth extends AuthStore {
  String? value;
  @override
  Future<String?> token() async => value;
  @override
  Future<void> saveToken(String token) async => value = token;
  @override
  Future<void> clear() async => value = null;
}

http.Response json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

void main() {
  late List<http.Request> calls;
  late MemoryAuth auth;
  late bool signedIn;

  Future<void> open(WidgetTester tester, Future<http.Response> Function(http.Request) handler,
      {AuthMode mode = AuthMode.connexion}) async {
    calls = [];
    auth = MemoryAuth();
    signedIn = false;
    final api = ApiClient(
      baseUrl: 'http://api',
      auth: auth,
      client: MockClient((r) {
        calls.add(r);
        return handler(r);
      }),
    );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: LoginScreen(api: api, initialMode: mode, onSignedIn: (_) => signedIn = true),
    ));
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  /// Fait défiler jusqu'à l'élément avant de le toucher (le formulaire peut dépasser l'écran).
  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
  }

  Map<String, dynamic> bip(String phone) =>
      {'check_id': 'c1', 'secret': 's3cret', 'phone': phone, 'bip_number': '690000000', 'expires_in': 600};

  testWidgets('inscription libre : nom, numéro, mot de passe, conditions', (tester) async {
    await open(tester, (r) async {
      expect(r.url.path, '/auth/register');
      return json({'access_token': 'jeton'}, 201);
    }, mode: AuthMode.inscription);

    await tester.enterText(field('Numéro de téléphone'), '12345');
    await tap(tester, find.text('Créer mon compte'));
    await tester.pump();
    expect(find.text('Indiquez votre nom et votre prénom'), findsOneWidget);
    expect(calls, isEmpty);

    await tester.enterText(field('Nom et prénom'), 'Awa Bello');
    await tester.enterText(field('Numéro de téléphone'), '+237 677 12 34 56');
    await tester.enterText(field('Choisissez un mot de passe'), 'motdepasse');
    await tap(tester, find.text('Créer mon compte'));
    await tester.pump();
    expect(find.textContaining('Acceptez les conditions'), findsOneWidget);
    expect(calls, isEmpty);

    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('Créer mon compte'));
    await tester.pumpAndSettle();
    expect(jsonDecode(calls.single.body), {
      'phone': '677123456',
      'full_name': 'Awa Bello',
      'password': 'motdepasse',
      'accept_terms': true,
    });
    expect(auth.value, 'jeton');
    expect(signedIn, isTrue);
  });

  testWidgets('numéro déjà inscrit : message du serveur', (tester) async {
    await open(tester, (r) async => json({'detail': 'Ce numéro a déjà un compte : connectez-vous'}, 409),
        mode: AuthMode.inscription);
    await tester.enterText(field('Nom et prénom'), 'Awa Bello');
    await tester.enterText(field('Numéro de téléphone'), '677123456');
    await tester.enterText(field('Choisissez un mot de passe'), 'motdepasse');
    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('Créer mon compte'));
    await tester.pumpAndSettle();
    expect(find.text('Ce numéro a déjà un compte : connectez-vous'), findsOneWidget);
    expect(signedIn, isFalse);
  });

  testWidgets('connexion avec un numéro écrit à la camerounaise', (tester) async {
    await open(tester, (r) async {
      expect(r.url.path, '/auth/login');
      expect(jsonDecode(r.body)['phone'], '699001122');
      return json({'access_token': 'jeton'});
    });
    await tester.enterText(field('Numéro de téléphone'), '+237 699 00 11 22');
    await tester.enterText(field('Mot de passe'), 'secret');
    await tap(tester, find.text('Se connecter'));
    await tester.pumpAndSettle();
    expect(signedIn, isTrue);
  });

  testWidgets('mot de passe oublié : bip puis nouveau mot de passe', (tester) async {
    var polls = 0;
    await open(tester, (r) async {
      switch (r.url.path) {
        case '/auth/password/bip':
          expect(jsonDecode(r.body), {'phone': '699001122'});
          return json(bip('699001122'), 201);
        case '/auth/bip/c1':
          expect(r.url.queryParameters['secret'], 's3cret');
          return json({'state': ++polls < 2 ? 'en_attente' : 'confirmee'});
        case '/auth/password/reset':
          expect(jsonDecode(r.body), {'check_id': 'c1', 'secret': 's3cret', 'new_password': 'nouveau-mdp'});
          return json({'access_token': 'jeton'});
      }
      return json({'detail': 'inattendu'}, 500);
    });
    await tap(tester, find.text('Mot de passe oublié'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Numéro de téléphone'), '699 00 11 22');
    await tap(tester, find.text('Continuer'));
    await tester.pump();
    await tester.pump();
    expect(find.text('690 00 00 00'), findsOneWidget);
    expect(find.text('Biper maintenant'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3)); // en attente
    expect(find.text('En attente de votre bip…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3)); // confirmé
    await tester.pump();
    expect(find.text('Bip reçu. Choisissez votre nouveau mot de passe.'), findsOneWidget);
    await tester.enterText(field('Nouveau mot de passe'), 'nouveau-mdp');
    await tap(tester, find.text('Changer le mot de passe'));
    await tester.pumpAndSettle();
    expect(signedIn, isTrue);
  });

  testWidgets('le bouton « Biper maintenant » ouvre le composeur', (tester) async {
    String? dialed;
    calls = [];
    auth = MemoryAuth();
    final api = ApiClient(
      baseUrl: 'http://api',
      auth: auth,
      client: MockClient((r) async => r.url.path == '/auth/password/bip'
          ? json(bip('699001122'), 201)
          : json({'state': 'en_attente'})),
    );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: LoginScreen(
        api: api,
        initialMode: AuthMode.oubli,
        onSignedIn: (_) {},
        dialer: (n) async {
          dialed = n;
          return true;
        },
      ),
    ));
    await tester.enterText(field('Numéro de téléphone'), '699001122');
    await tap(tester, find.text('Continuer'));
    await tester.pump();
    await tester.pump();
    await tap(tester, find.text('Biper maintenant'));
    await tester.pump();
    expect(dialed, '690000000');
    await tester.pumpWidget(const SizedBox());
  });
}
