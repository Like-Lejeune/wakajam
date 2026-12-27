import 'package:flutter/material.dart';

import 'app_services.dart';
import 'ui/axes_screen.dart';
import 'ui/login_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = AppServices.create();
  final loggedIn = await services.auth.token() != null;
  runApp(WakaJamApp(services: services, loggedIn: loggedIn));
}

class WakaJamApp extends StatelessWidget {
  const WakaJamApp({super.key, required this.services, required this.loggedIn});

  final AppServices services;
  final bool loggedIn;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WakaJam',
      debugShowCheckedModeBanner: false,
      theme: buildWakaTheme(Brightness.light),
      darkTheme: buildWakaTheme(Brightness.dark),
      home: loggedIn ? AxesScreen(services: services) : LoginScreen(api: services.api, onSignedIn: (c) => openHome(c, services)),
    );
  }
}
