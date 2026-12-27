// Aperçus des écrans de connexion et d'inscription, enregistrés en image par la CI.
@Tags(['apercu'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wakajam/data/api_client.dart';
import 'package:wakajam/data/auth_store.dart';
import 'package:wakajam/ui/login_screen.dart';
import 'package:wakajam/ui/theme.dart';

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(File('assets/fonts/$f').readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await loader.load();
}

Future<void> loadMaterialIcons() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (!f.existsSync()) return;
  final loader = FontLoader('MaterialIcons')..addFont(f.readAsBytes().then((b) => ByteData.view(b.buffer)));
  await loader.load();
}

void main() {
  setUpAll(() async {
    await loadFont('Sora', ['Sora-Bold.ttf', 'Sora-ExtraBold.ttf']);
    await loadFont('Inter', ['Inter-Regular.ttf', 'Inter-Medium.ttf', 'Inter-SemiBold.ttf']);
    await loadMaterialIcons();
  });

  ApiClient api() => ApiClient(
        baseUrl: 'http://api',
        auth: AuthStore(),
        client: MockClient((r) async => http.Response.bytes(
            utf8.encode(jsonEncode({'phone': '677123456', 'expires_in': 600, 'resend_in': 47})), 202,
            headers: {'content-type': 'application/json'})),
      );

  Future<void> show(WidgetTester tester, AuthMode mode) async {
    tester.view.physicalSize = const Size(780, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildWakaTheme(Brightness.light),
      home: LoginScreen(api: api(), initialMode: mode, onSignedIn: (_) {}),
    ));
    // Charge réellement le logo avant la capture
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pumpAndSettle();
  }

  /// Termine les animations (libellés des champs, case cochée) et retire le curseur.
  Future<void> settle(WidgetTester tester) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  }

  testWidgets('aperçu connexion', (tester) async {
    await show(tester, AuthMode.connexion);
    await tester.enterText(find.widgetWithText(TextFormField, 'Numéro de téléphone'), '677 12 34 56');
    await settle(tester);
    await expectLater(find.byType(LoginScreen), matchesGoldenFile('connexion.png'));
  });

  testWidgets('aperçu inscription', (tester) async {
    await show(tester, AuthMode.inscription);
    await tester.enterText(find.widgetWithText(TextFormField, 'Nom et prénom'), 'Awa Bello');
    await tester.enterText(find.widgetWithText(TextFormField, 'Numéro de téléphone'), '677 12 34 56');
    await tester.enterText(find.widgetWithText(TextFormField, 'Choisissez un mot de passe'), 'motdepasse');
    await tester.tap(find.byType(Checkbox));
    await settle(tester);
    await expectLater(find.byType(LoginScreen), matchesGoldenFile('inscription.png'));
  });

  testWidgets('aperçu code SMS', (tester) async {
    await show(tester, AuthMode.inscription);
    await tester.enterText(find.widgetWithText(TextFormField, 'Nom et prénom'), 'Awa Bello');
    await tester.enterText(find.widgetWithText(TextFormField, 'Numéro de téléphone'), '677 12 34 56');
    await tester.enterText(find.widgetWithText(TextFormField, 'Choisissez un mot de passe'), 'motdepasse');
    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Recevoir le code par SMS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.enterText(find.widgetWithText(TextFormField, 'Code à 6 chiffres'), '4821');
    await tester.pump(const Duration(milliseconds: 400));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(find.byType(LoginScreen), matchesGoldenFile('code_sms.png'));
    await tester.pumpWidget(const SizedBox());
  });
}
