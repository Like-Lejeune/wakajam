import 'config.dart';
import 'data/api_client.dart';
import 'data/auth_store.dart';
import 'data/local_store.dart';
import 'services/gps_service.dart';
import 'services/telemetry_recorder.dart';
import 'services/voice_service.dart';

/// Services partagés par les écrans.
class AppServices {
  AppServices({
    required this.auth,
    required this.api,
    required this.store,
    required this.voice,
    required this.recorder,
    this.gps = const GpsService(),
    this.paymentsOpen = paymentsInApp,
  });

  factory AppServices.create() {
    final auth = AuthStore();
    final api = ApiClient(baseUrl: apiUrl, auth: auth);
    final store = LocalStore();
    return AppServices(
      auth: auth,
      api: api,
      store: store,
      voice: VoiceService(),
      recorder: TelemetryRecorder(api: api, store: store),
    );
  }

  final AuthStore auth;
  final ApiClient api;
  final LocalStore store;
  final VoiceService voice;

  /// Envoie les traces et signalements en attente (au démarrage, au retour du réseau…).
  final TelemetryRecorder recorder;
  final GpsService gps;

  /// Achat dans l'application autorisé pour cette version (voir config.dart).
  final bool paymentsOpen;

  /// Déconnexion : rien du compte ne reste pour la personne suivante sur ce téléphone
  /// (accord de partage, trajets en attente, préférences). Les axes téléchargés restent.
  Future<void> signOut({bool sendPending = true}) async {
    if (sendPending) await recorder.flush();
    recorder.enabled = false;
    await store.clearAccountData();
    await auth.clear();
  }
}
