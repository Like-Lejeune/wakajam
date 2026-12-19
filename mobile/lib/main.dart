import 'package:flutter/material.dart';

import 'app_services.dart';
import 'ui/axes_screen.dart';
import 'ui/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = AppServices.create();
  final loggedIn = await services.auth.token() != null;
  runApp(RouteGuideApp(services: services, loggedIn: loggedIn));
}

class RouteGuideApp extends StatelessWidget {
  const RouteGuideApp({super.key, required this.services, required this.loggedIn});

  final AppServices services;
  final bool loggedIn;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WakaJam',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF0B6E4F), useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF0B6E4F),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: loggedIn ? AxesScreen(services: services) : LoginScreen(services: services),
    );
  }
}
