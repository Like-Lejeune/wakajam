import 'config.dart';
import 'data/api_client.dart';
import 'data/auth_store.dart';
import 'data/local_store.dart';
import 'services/telemetry_recorder.dart';
import 'services/voice_service.dart';

/// Services partagés par les écrans.
class AppServices {
  AppServices._(this.auth, this.api, this.store, this.voice, this.recorder);

  factory AppServices.create() {
    final auth = AuthStore();
    final api = ApiClient(baseUrl: apiUrl, auth: auth);
    final store = LocalStore();
    return AppServices._(auth, api, store, VoiceService(), TelemetryRecorder(api: api, store: store));
  }

  final AuthStore auth;
  final ApiClient api;
  final LocalStore store;
  final VoiceService voice;

  /// Envoie les traces et signalements en attente (au démarrage, au retour du réseau…).
  final TelemetryRecorder recorder;
}
