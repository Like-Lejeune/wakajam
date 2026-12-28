import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wakajam/app_services.dart';
import 'package:wakajam/data/api_client.dart';
import 'package:wakajam/data/auth_store.dart';
import 'package:wakajam/data/local_store.dart';
import 'package:wakajam/domain/models.dart';
import 'package:wakajam/domain/voice_prefs.dart';
import 'package:wakajam/services/gps_service.dart';
import 'package:wakajam/services/telemetry_recorder.dart';
import 'package:wakajam/services/voice_service.dart';

/// Jeton en mémoire.
class MemoryAuth extends AuthStore {
  String? value = 'jeton';
  @override
  Future<String?> token() async => value;
  @override
  Future<void> saveToken(String token) async => value = token;
  @override
  Future<void> clear() async => value = null;
}

/// Base locale en mémoire.
class MemoryStore extends LocalStore {
  final Map<int, AxisPackage> packages = {};
  bool? consent;
  bool ready = false;
  bool cleared = false;
  VoicePrefs? prefs;

  @override
  Future<Map<int, DownloadedAxis>> downloaded() async => {
        for (final p in packages.values)
          p.axisId: DownloadedAxis(axisId: p.axisId, version: p.version, name: p.axisName, savedAt: DateTime(2027)),
      };
  @override
  Future<AxisPackage> savePackage(String json) async {
    final p = AxisPackage.fromJson(jsonDecode(json) as Map<String, dynamic>);
    return packages[p.axisId] = p;
  }

  @override
  Future<AxisPackage?> loadPackage(int axisId) async => packages[axisId];
  @override
  Future<void> removePackage(int axisId) async => packages.remove(axisId);
  @override
  Future<bool?> loadTelemetryConsent() async => consent;
  @override
  Future<void> saveTelemetryConsent(bool value) async => consent = value;
  @override
  Future<bool> hasPrefs() async => prefs != null;
  @override
  Future<VoicePrefs> loadPrefs() async => prefs ?? const VoicePrefs();
  @override
  Future<void> savePrefs(VoicePrefs p) async => prefs = p;
  @override
  Future<bool> onboardingDone() async => ready;
  @override
  Future<void> saveOnboardingDone() async => ready = true;
  @override
  Future<int> pendingPointCount() async => 0;
  @override
  Future<List<Map<String, dynamic>>> pendingReports() async => [];
  @override
  Future<PendingBatch?> nextBatch({int limit = 500}) async => null;
  @override
  Future<String> loadDriveView() async => 'route';
  @override
  Future<void> clearAccountData() async {
    cleared = true;
    consent = null;
    prefs = null;
  }
}

class FakeVoice extends VoiceService {
  final List<String> said = [];
  bool french = true;
  @override
  Future<void> init() async {}
  @override
  Future<bool> frenchAvailable() async => french;
  @override
  void sayText(String text, {bool safety = false}) => said.add(text);
  @override
  Future<void> stop() async {}
}

class FakeGps extends GpsService {
  FakeGps([this.current = GpsStatus.ready, this.accuracy = 8]);
  GpsStatus current;
  double? accuracy;
  @override
  Future<GpsStatus> status() async => current;
  @override
  Future<GpsStatus> request() async => current = GpsStatus.ready;
  @override
  Future<double?> currentAccuracyM() async => accuracy;
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<void> openLocationSettings() async {}
}

http.Response reply(Object? body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(body == null ? '' : jsonEncode(body)), status, headers: {'content-type': 'application/json'});

/// Petit serveur en mémoire : réponses par « MÉTHODE /chemin », et journal des appels.
class FakeServer {
  FakeServer([Map<String, Object? Function(http.Request)>? extra]) {
    routes.addAll(extra ?? {});
  }

  final List<http.Request> calls = [];
  bool offline = false;

  late final Map<String, Object? Function(http.Request)> routes = {
    'GET /auth/me': (_) => {'id': 'u1', 'phone': '677123456', 'full_name': 'Awa Bello', 'phone_verified_at': null},
    'GET /me/consents': (_) => {'telemetry': false, 'score_sharing': false},
    'PUT /me/consents': (_) => {'telemetry': true, 'score_sharing': true},
    'GET /me/preferences': (_) => {'profile': 'voyageur', 'detail_level': 'standard', 'enabled_categories': <String>[]},
    'GET /me/entitlements': (_) => {
          'features': ['alertes_securite', 'signalements', 'hors_ligne_un_axe'],
          'sources': <Object>[],
        },
    'GET /organizations/mine': (_) => <Object>[],
    'GET /billing/providers': (_) => <String>[],
    'GET /plans': (_) => [
          {'code': 'pass_voyage', 'name': 'Pass voyage (24 h)', 'price_xaf': 200, 'period_days': 1},
          {'code': 'premium_semaine', 'name': 'Premium semaine', 'price_xaf': 1000, 'period_days': 7},
          {'code': 'premium_mois', 'name': 'Premium mois', 'price_xaf': 3000, 'period_days': 30},
        ],
    'GET /axes': (_) => [
          {'id': 1, 'code': 'YDE-DLA', 'name': 'Yaoundé – Douala (N3)', 'length_m': 243000, 'package_version': 3},
          {'id': 2, 'code': 'YDE-BAF', 'name': 'Yaoundé – Bafoussam (N4)', 'length_m': 292000, 'package_version': 1},
        ],
    'GET /axes/1/reports': (_) => [
          {'id': 'r1', 'pk_m': 82000, 'category': 'danger', 'label': 'véhicule en panne', 'status': 'confirme', 'lon': 11.0, 'lat': 3.9},
        ],
    'GET /axes/2/package': (_) => packageJson(2, 'Yaoundé – Bafoussam (N4)'),
  };

  Iterable<http.Request> to(String route) => calls.where((r) => '${r.method} ${r.url.path}' == route);

  late final http.Client client = MockClient((r) async {
    if (offline) throw http.ClientException('hors ligne');
    calls.add(r);
    final h = routes['${r.method} ${r.url.path}'];
    if (h == null) return reply({'detail': 'route inattendue ${r.method} ${r.url.path}'}, 500);
    final out = h(r);
    return out is http.Response ? out : reply(out);
  });
}

Map<String, dynamic> packageJson(int id, String name) => {
      'format': 1,
      'version': id == 1 ? 3 : 1,
      'axis': {'id': id, 'code': 'A$id', 'name': name, 'length_m': 243000},
      'vertices': [
        [11.50, 3.87, 0],
        [9.70, 4.05, 243000],
      ],
      'segments': <Object>[],
      'annotations': [
        for (final (i, c) in ['virage', 'nid_de_poule', 'station_service'].indexed)
          {'id': 'a$i', 'category': c, 'pk_m': 10000 * (i + 1), 'direction': 'both', 'attributes': {}, 'lon': 11.0, 'lat': 3.9},
      ],
    };

AxisPackage testPackage() => AxisPackage.fromJson(packageJson(1, 'Yaoundé – Douala (N3)'));

({AppServices services, FakeServer server, MemoryStore store, FakeVoice voice, FakeGps gps, MemoryAuth auth}) fakeApp({
  FakeServer? server,
  bool paymentsOpen = false,
}) {
  final srv = server ?? FakeServer();
  final auth = MemoryAuth();
  final api = ApiClient(baseUrl: 'http://api', auth: auth, client: srv.client);
  final store = MemoryStore()..packages[1] = testPackage();
  final voice = FakeVoice();
  final gps = FakeGps();
  return (
    services: AppServices(
      auth: auth,
      api: api,
      store: store,
      voice: voice,
      recorder: TelemetryRecorder(api: api, store: store),
      gps: gps,
      paymentsOpen: paymentsOpen,
    ),
    server: srv,
    store: store,
    voice: voice,
    gps: gps,
    auth: auth,
  );
}
