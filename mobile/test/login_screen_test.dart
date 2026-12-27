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

  testWidgets('inscription : identification puis code SMS', (tester) async {
    await open(tester, (r) async {
      if (r.url.path == '/auth/code') {
        expect(jsonDecode(r.body), {'phone': '677123456', 'purpose': 'inscription'});
        return json({'phone': '677123456', 'expires_in': 600, 'resend_in': 60}, 202);
      }
      if (r.url.path == '/auth/register') return json({'access_token': 'jeton'}, 201);
      return json({'detail': 'inattendu'}, 500);
    }, mode: AuthMode.inscription);

    // Numéro invalide et nom manquant : rien n'est envoyé
    await tester.enterText(field('Numéro de téléphone'), '12345');
    await tap(tester, find.text('Recevoir le code par SMS'));
    await tester.pump();
    expect(find.text('Indiquez votre nom et votre prénom'), findsOneWidget);
    expect(calls, isEmpty);

    await tester.enterText(field('Nom et prénom'), 'Awa Bello');
    await tester.enterText(field('Numéro de téléphone'), '+237 677 12 34 56');
    await tester.enterText(field('Choisissez un mot de passe'), 'motdepasse');
    await tap(tester, find.text('Recevoir le code par SMS'));
    await tester.pump();
    expect(find.textContaining('Acceptez les conditions'), findsOneWidget);
    expect(calls, isEmpty);

    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('Recevoir le code par SMS'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Vérifier votre numéro'), findsOneWidget);
    expect(find.textContaining('677 12 34 56'), findsOneWidget);
    expect(find.textContaining('Renvoyer le code ('), findsOneWidget);

    await tester.enterText(field('Code à 6 chiffres'), '123456'); // envoi automatique au 6e chiffre
    await tester.pump();
    await tester.pump();
    final reg = jsonDecode(calls.last.body) as Map;
    expect(reg, {
      'phone': '677123456',
      'full_name': 'Awa Bello',
      'password': 'motdepasse',
      'code': '123456',
      'accept_terms': true,
    });
    expect(auth.value, 'jeton');
    expect(signedIn, isTrue);
  });

  testWidgets('code incorrect : message du serveur, pas de connexion', (tester) async {
    await open(tester, (r) async {
      if (r.url.path == '/auth/code') return json({'phone': '677123456', 'expires_in': 600, 'resend_in': 0}, 202);
      return json({'detail': 'Code incorrect (4 essais restants)'}, 400);
    }, mode: AuthMode.inscription);
    await tester.enterText(field('Nom et prénom'), 'Awa Bello');
    await tester.enterText(field('Numéro de téléphone'), '677123456');
    await tester.enterText(field('Choisissez un mot de passe'), 'motdepasse');
    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('Recevoir le code par SMS'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Code à 6 chiffres'), '000000');
    await tester.pumpAndSettle();
    expect(find.text('Code incorrect (4 essais restants)'), findsOneWidget);
    expect(signedIn, isFalse);
    expect(find.text('Renvoyer le code'), findsOneWidget);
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

  testWidgets('mot de passe oublié', (tester) async {
    await open(tester, (r) async {
      if (r.url.path == '/auth/code') {
        expect(jsonDecode(r.body)['purpose'], 'mot_de_passe');
        return json({'phone': '699001122', 'expires_in': 600, 'resend_in': 60}, 202);
      }
      expect(r.url.path, '/auth/password/reset');
      expect(jsonDecode(r.body), {'phone': '699001122', 'code': '654321', 'new_password': 'nouveau-mdp'});
      return json({'access_token': 'jeton'});
    });
    await tap(tester, find.text('Mot de passe oublié'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Numéro de téléphone'), '699001122');
    await tap(tester, find.text('Recevoir le code par SMS'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.enterText(field('Code à 6 chiffres'), '654321');
    await tester.enterText(field('Nouveau mot de passe'), 'nouveau-mdp');
    await tap(tester, find.text('Changer le mot de passe'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(signedIn, isTrue);
  });
}
