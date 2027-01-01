import 'package:flutter/material.dart';

import 'app_services.dart';
import 'ui/home_screen.dart';
import 'ui/login_screen.dart';
import 'ui/onboarding_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = AppServices.create();
  final loggedIn = await services.auth.token() != null;
  final ready = await services.store.onboardingDone();
  runApp(WakaJamApp(services: services, loggedIn: loggedIn, ready: ready));
}

class WakaJamApp extends StatelessWidget {
  const WakaJamApp({super.key, required this.services, required this.loggedIn, required this.ready});

  final AppServices services;
  final bool loggedIn;

  /// Téléphone déjà préparé (premier lancement passé).
  final bool ready;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WakaJam',
      debugShowCheckedModeBanner: false,
      theme: buildWakaTheme(Brightness.light),
      darkTheme: buildWakaTheme(Brightness.dark),
      home: !loggedIn
          ? LoginScreen(api: services.api, onSignedIn: (c) => openHome(c, services))
          : ready
              ? HomeScreen(services: services)
              : OnboardingScreen(services: services, onDone: (c) => openHome(c, services)),
    );
  }
}
