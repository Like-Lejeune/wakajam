// Filme la vraie application, image par image, avec un serveur et un GPS simulés.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:wakajam/app_services.dart';
import 'package:wakajam/data/api_client.dart';
import 'package:wakajam/domain/alert_engine.dart';
import 'package:wakajam/domain/models.dart';
import 'package:wakajam/main.dart';
import 'package:wakajam/services/gps_service.dart';
import 'package:wakajam/services/telemetry_recorder.dart';

import '../support/fakes.dart';

class SlowClient extends http.BaseClient {
  SlowClient(this.inner);
  final http.Client inner;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    final ms = r.url.path.endsWith('/package') ? 1500 : (r.url.path == '/auth/login' ? 600 : 120);
    await Future<void>.delayed(Duration(milliseconds: ms));
    return inner.send(r);
  }
}

class DemoRecorder extends TelemetryRecorder {
  DemoRecorder({required super.api, required super.store});
  @override
  Future<void> startTrip(int axisId) async {}
  @override
  Future<void> endTrip() async {}
  @override
  Future<void> addPoint({
    required DateTime time,
    required double lon,
    required double lat,
    required double speedMs,
    double? heading,
    double? accuracyM,
  }) async {}
  @override
  Future<void> updateDirection(TravelDirection d) async {}
  @override
  void breakContinuity() {}
  @override
  Future<void> flush() async {}
}

class DemoVoice extends FakeVoice {
  late void Function(String) onSay;
  @override
  void say(RoadAlert alert) => onSay(alert.text);
  @override
  void sayText(String text, {bool safety = false}) => onSay(text);
}

class DemoGps extends FakeGps {
  DemoGps() : super(GpsStatus.notAllowed, 6);
  @override
  Future<double?> currentAccuracyM() async {
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    return 6;
  }
}

class DemoGeo extends GeolocatorPlatform {
  final ctrl = StreamController<Position>.broadcast();
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.whileInUse;
  @override
  Future<LocationPermission> requestPermission() async => LocationPermission.whileInUse;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) => ctrl.stream;
}

/// Tracé avec virages : un sommet tous les 20 m. [heading] en degrés.
class Track {
  Track() {
    var x = 0.0, y = 0.0;
    for (var i = 0; i <= 160; i++) {
      final s = i * 20.0;
      pts.add((x, y, pk0 + s));
      final h = headingAt(s) * math.pi / 180;
      x += 20 * math.sin(h);
      y += 20 * math.cos(h);
    }
  }
  static const pk0 = 41200.0, lat0 = 4.35, lon0 = 11.20;
  final pts = <(double, double, double)>[];

  static double _s(double v, double a, double b) {
    final t = ((v - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// Virage à droite vers 480 m, puis à gauche vers 950 m.
  static double headingAt(double s) => 300 + 34 * _s(s, 420, 620) - 26 * _s(s, 900, 1150);

  (double, double) lonLat(double x, double y) =>
      (lon0 + x / (111320 * math.cos(lat0 * math.pi / 180)), lat0 + y / 110540);

  List<List<double>> vertices() => [
        for (final (x, y, pk) in pts) [lonLat(x, y).$1, lonLat(x, y).$2, pk],
      ];

  (double, double, double) at(double pk) {
    final s = (pk - pk0) / 20;
    final i = s.floor().clamp(0, pts.length - 2);
    final t = s - i;
    final (ax, ay, _) = pts[i];
    final (bx, by, _) = pts[i + 1];
    final (lon, lat) = lonLat(ax + (bx - ax) * t, ay + (by - ay) * t);
    return (lon, lat, headingAt(i * 20.0) % 360);
  }
}

Map<String, dynamic> demoPackage(int id, String name, double len, Track tr) => {
      'format': 1,
      'version': 1,
      'axis': {'id': id, 'code': 'A$id', 'name': name, 'length_m': len},
      'vertices': tr.vertices(),
      'segments': [
        {'index': 0, 'pk_start_m': 0, 'pk_end_m': len, 'speed_limit_kmh': 90},
      ],
      'annotations': [
        for (final (i, (c, pk, at)) in [
          ('virage', 41735.0, {'side': 'droite', 'dangerous': true, 'advised_kmh': 60}),
          ('limitation_vitesse', 41905.0, {'limit_kmh': 50}),
          ('village', 60000.0, <String, Object>{}),
          ('pont', 74000.0, {'narrow': true}),
          ('nid_de_poule', 91000.0, <String, Object>{}),
          ('chaussee_degradee', 118000.0, <String, Object>{}),
          ('virage', 152000.0, {'side': 'gauche', 'dangerous': true}),
        ].indexed)
          {'id': 'a$i', 'category': c, 'pk_m': pk, 'direction': 'both', 'attributes': at, 'lon': 11.2, 'lat': 4.3},
      ],
    };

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
    await loadFont('MaterialIcons',
        ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  testWidgets('film', (tester) async {
    debugDisableShadows = false;
    const fps = 30;
    const dpr = 2.4; // 390 x 844 -> 936 x 2026 (arrondi pair)
    const w = 936, h = 2026;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = const Size(936, 2026);
    tester.view.padding = const FakeViewPadding(top: 40 * dpr, bottom: 18 * dpr);
    tester.view.viewPadding = const FakeViewPadding(top: 40 * dpr, bottom: 18 * dpr);

    final track = Track();
    var paid = false;
    var polls = 0;
    final server = FakeServer({
      'POST /auth/login': (_) => {'access_token': 'jeton'},
      'GET /axes': (_) => [
            {'id': 1, 'code': 'N3', 'name': 'Yaoundé – Douala (N3)', 'length_m': 243000, 'package_version': 1},
            {'id': 2, 'code': 'N4', 'name': 'Yaoundé – Bafoussam (N4)', 'length_m': 292000, 'package_version': 1},
          ],
      'GET /axes/1/package': (_) => demoPackage(1, 'Yaoundé – Douala (N3)', 243000, track),
      'GET /axes/2/package': (_) => demoPackage(2, 'Yaoundé – Bafoussam (N4)', 292000, track),
      'GET /axes/2/reports': (_) => [
            {'id': 'r1', 'pk_m': 42010, 'category': 'danger', 'label': 'véhicule en panne', 'status': 'confirme', 'lon': 11.2, 'lat': 4.3},
          ],
      'GET /billing/providers': (_) => ['mtn_momo', 'orange_money'],
      'GET /me/entitlements': (_) => paid
          ? {
              'features': ['hors_ligne_tous_axes'],
              'sources': [
                {'plan': 'premium_mois', 'name': 'Premium mois', 'ends_at': '2027-02-04T08:00:00Z', 'organization': null},
              ],
            }
          : {'features': ['hors_ligne_un_axe'], 'sources': <Object>[]},
      'POST /billing/checkout': (_) => reply({
            'id': 'p1',
            'status': 'en_attente',
            'instructions': 'Validez le paiement avec votre code secret MoMo.',
          }, 201),
      'GET /billing/payments/p1': (_) {
        if (++polls >= 1) paid = true;
        return {'id': 'p1', 'status': 'reussi', 'subscription_ends_at': '2027-02-04T08:00:00Z'};
      },
    });
    final auth = MemoryAuth()..value = null;
    final api = ApiClient(baseUrl: 'http://api', auth: auth, client: SlowClient(server.client));
    final store = MemoryStore();
    final voice = DemoVoice();
    final geo = DemoGeo();
    GeolocatorPlatform.instance = geo;
    final services = AppServices(
      auth: auth,
      api: api,
      store: store,
      voice: voice,
      recorder: DemoRecorder(api: api, store: store),
      gps: DemoGps(),
      paymentsOpen: true,
    );

    final key = GlobalKey();
    final touch = ValueNotifier<(Offset, double)?>(null);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(children: [
          WakaJamApp(services: services, loggedIn: false, ready: false),
          IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: touch,
              builder: (_, t, __) => t == null
                  ? const SizedBox.expand()
                  : CustomPaint(size: Size.infinite, painter: _Touch(t.$1, t.$2)),
            ),
          ),
        ]),
      ),
    ));
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pumpAndSettle();

    late final Process ff;
    await tester.runAsync(() async {
      ff = await Process.start('ffmpeg', [
        '-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', '${w}x$h', '-r', '$fps', '-i', '-', //
        '-c:v', 'libx264', '-preset', 'fast', '-crf', '17', '-pix_fmt', 'yuv420p', '/tmp/film.mp4',
      ]);
      ff.stderr.transform(utf8.decoder).listen(stderr.write);
    });

    var frame = 0;
    final marks = <Map<String, Object>>[];
    final voix = <Map<String, Object>>[];
    double now() => frame / fps;
    void mark(String n) => marks.add({'t': now(), 'nom': n});
    voice.onSay = (t) => voix.add({'t': now(), 'texte': t});

    Future<void> grab() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = b.toImageSync(pixelRatio: dpr);
      await tester.runAsync(() async {
        final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        ff.stdin.add(data!.buffer.asUint8List());
        await ff.stdin.flush();
      });
      img.dispose();
      frame++;
    }

    Future<void> roll(double seconds, [void Function(double t)? each]) async {
      final n = (seconds * fps).round();
      for (var i = 0; i < n; i++) {
        each?.call(i / fps);
        await tester.pump(Duration(microseconds: 1000000 ~/ fps));
        await grab();
      }
    }

    Future<void> tap(Finder f, {double after = 0.6}) async {
      expect(f, findsOneWidget);
      final box = tester.getRect(f);
      final c = box.center;
      for (var i = 0; i < 8; i++) {
        touch.value = (c, i / 8);
        await tester.pump(const Duration(microseconds: 33333));
        await grab();
      }
      final g = await tester.startGesture(c);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(microseconds: 33333));
        await grab();
      }
      await g.up();
      for (var i = 6; i >= 0; i--) {
        touch.value = i == 0 ? null : (c, i / 8);
        await tester.pump(const Duration(microseconds: 33333));
        await grab();
      }
      await roll(after);
    }

    Future<void> type(Finder f, String text, {double pause = 0.07}) async {
      await tap(f, after: 0.15);
      for (var i = 1; i <= text.length; i++) {
        await tester.enterText(f, text.substring(0, i));
        await roll(pause);
      }
      await roll(0.25);
    }

    Future<void> reveal(Finder f) async {
      unawaited(Scrollable.ensureVisible(tester.element(f),
          duration: const Duration(milliseconds: 500), curve: Curves.easeInOut, alignment: 0.9));
      await roll(0.6);
    }

    // ---- 1. Connexion
    mark('connexion');
    await roll(1.4);
    await type(find.widgetWithText(TextFormField, 'Numéro de téléphone'), '677 12 34 56');
    await type(find.widgetWithText(TextFormField, 'Mot de passe'), 'motdepasse', pause: 0.05);
    FocusManager.instance.primaryFocus?.unfocus();
    await roll(0.3);
    await tap(find.text('Se connecter'), after: 1.2);

    // ---- 2. Premier lancement
    mark('lancement');
    await roll(2.2);
    await tap(find.text('Continuer'), after: 1.0);
    await tap(find.text('Autoriser'), after: 1.1);
    await tap(find.text('Continuer'), after: 2.0);
    await tap(find.text('Continuer'), after: 0.7);
    await tap(find.text('Écouter le guide'), after: 5.2);
    await tap(find.text('Terminer'), after: 1.2);

    // ---- 3. Accueil : premier axe gratuit
    mark('accueil');
    await roll(1.4);
    await tap(find.text('Télécharger').first, after: 2.6);
    await roll(0.8);
    ScaffoldMessenger.of(tester.element(find.text('Où allez-vous ?'))).hideCurrentSnackBar();
    await roll(0.4);
    mark('limite');
    await tap(find.text('Télécharger'), after: 2.6);
    await tap(find.text('Voir le Premium'), after: 1.4);

    // ---- 4. Paiement
    mark('paiement');
    await roll(1.0);
    await tap(find.text('Premium semaine'), after: 0.4);
    await tap(find.text('Premium mois'), after: 0.5);
    await tap(find.text('MTN MoMo'), after: 0.4);
    await reveal(find.textContaining('Payer'));
    await tap(find.textContaining('Payer'), after: 0.4);
    await reveal(find.text('Validez sur votre téléphone'));
    mark('validation');
    await roll(2.2);
    for (var i = 0; i < 60 && find.text('Paiement reçu, merci').evaluate().isEmpty; i++) {
      await roll(1 / fps);
    }
    mark('paye');
    await roll(0.3);
    await reveal(find.text('Paiement reçu, merci'));
    await roll(2.0);
    await tap(find.byType(BackButton), after: 1.2);

    // ---- 5. Téléchargement du deuxième axe
    mark('telechargement');
    await roll(0.4);
    await tap(find.text('Télécharger'), after: 2.6);
    await roll(0.8);
    ScaffoldMessenger.of(tester.element(find.text('Où allez-vous ?'))).hideCurrentSnackBar();
    await roll(0.4);
    await tap(find.text('Préparer le trajet').last, after: 0.8);

    // ---- 6. Préparation
    mark('preparation');
    await roll(2.2);
    await tap(find.text('Vers Bafoussam'), after: 1.4);
    await tap(find.text('Démarrer'), after: 2.6);
    mark('accord');
    await roll(0.6);
    await tap(find.text('J\'accepte'), after: 0.9);

    // ---- 7. Route
    mark('route');
    var pk = 41215.0;
    double speedAt(double t) {
      double s(double a, double b) => Track._s(t, a, b);
      return 62 - 6 * s(7, 11) - 9 * s(16, 21) - 9 * s(27, 32);
    }

    void fix(double t) {
      final (lon, lat, head) = track.at(pk);
      geo.ctrl.add(Position(
        longitude: lon,
        latitude: lat,
        timestamp: DateTime(2027, 1, 5, 7).add(Duration(milliseconds: (t * 1000).round())),
        accuracy: 5,
        altitude: 700,
        altitudeAccuracy: 5,
        heading: head,
        headingAccuracy: 3,
        speed: speedAt(t) / 3.6,
        speedAccuracy: 0.5,
      ));
    }

    for (var t = 0; t < 36; t++) {
      fix(t.toDouble());
      await roll(1);
      pk += speedAt(t.toDouble()) / 3.6;
    }
    mark('fin');

    await tester.runAsync(() async {
      await ff.stdin.close();
      expect(await ff.exitCode, 0);
      await File('/tmp/film.json').writeAsString(jsonEncode({'fps': fps, 'images': frame, 'marques': marks, 'voix': voix}));
    });
    // ignore: avoid_print
    print(jsonEncode({'images': frame, 'marques': marks, 'voix': voix}));
    await tester.pumpWidget(const SizedBox());
    tester.view.reset();
    debugDisableShadows = true;
  }, timeout: Timeout.none);
}

class _Touch extends CustomPainter {
  _Touch(this.c, this.a);
  final Offset c;
  final double a;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(c, 26 - 4 * a, Paint()..color = const Color(0xFFF2B705).withValues(alpha: 0.45 * a));
    canvas.drawCircle(
        c,
        26 - 4 * a,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = Colors.white.withValues(alpha: 0.9 * a));
  }

  @override
  bool shouldRepaint(_Touch o) => o.c != c || o.a != a;
}
