import 'dart:async';
import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';
import 'package:uuid/uuid.dart';

import '../data/api_client.dart';
import '../data/local_store.dart';
import '../domain/models.dart';

/// Enregistre la trace du trajet (sur l'axe seulement) et les signalements,
/// les garde dans SQLite et les envoie dès que le réseau le permet.
class TelemetryRecorder {
  TelemetryRecorder({required this.api, required this.store});

  final ApiClient api;
  final LocalStore store;

  static const Duration flushEvery = Duration(seconds: 60);

  /// Faux tant que le conducteur n'a pas accepté le partage de ses trajets : rien n'est enregistré.
  bool enabled = false;

  Map<String, dynamic>? _trip;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;
  Timer? _timer;
  bool _flushing = false;

  double _accelPeak = 0; // pic d'accélération depuis le dernier point (m/s², hors gravité)
  DateTime? _prevTime;
  double? _prevSpeedMs;

  String? get tripId => _trip?['id'] as String?;

  Future<void> startTrip(int axisId) async {
    if (!enabled) return;
    _trip = {
      'id': const Uuid().v4(),
      'axis_id': axisId,
      'direction': 'unknown',
      'started_at': DateTime.now().toUtc().toIso8601String(),
      'ended_at': null,
    };
    await store.saveTrip(_trip!);
    _prevTime = null;
    _prevSpeedMs = null;
    _accelPeak = 0;
    _accelSub = userAccelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
      (e) {
        final m = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
        if (m > _accelPeak) _accelPeak = m;
      },
      onError: (Object _) {}, // pas d'accéléromètre : on s'en passe
    );
    _timer = Timer.periodic(flushEvery, (_) => flush());
  }

  /// Point GPS sur l'axe. La décélération est déduite de deux vitesses GPS successives.
  Future<void> addPoint({
    required DateTime time,
    required double lon,
    required double lat,
    required double speedMs,
    double? heading,
    double? accuracyM,
  }) async {
    final trip = _trip;
    if (trip == null) return;
    double? decel;
    final pt = _prevTime;
    final pv = _prevSpeedMs;
    if (pt != null && pv != null) {
      final dt = time.difference(pt).inMilliseconds / 1000;
      if (dt > 0 && dt <= 5) {
        final a = (speedMs - pv) / dt;
        if (a < 0) decel = math.max(-100.0, a);
      }
    }
    _prevTime = time;
    _prevSpeedMs = speedMs;

    final point = <String, dynamic>{
      't': time.toUtc().toIso8601String(),
      'lon': lon,
      'lat': lat,
      'speed_kmh': math.min(300.0, speedMs * 3.6),
      if (heading != null && heading >= 0) 'heading': heading,
      if (accuracyM != null) 'accuracy_m': accuracyM,
      'accel_peak': math.min(200.0, _accelPeak),
      if (decel != null) 'decel_min': decel,
    };
    _accelPeak = 0;
    await store.addPoint(trip['id'] as String, point);
  }

  /// Après une coupure de l'axe, la décélération ne doit pas relier deux points éloignés.
  void breakContinuity() {
    _prevTime = null;
    _prevSpeedMs = null;
  }

  Future<void> updateDirection(TravelDirection d) async {
    final trip = _trip;
    if (trip == null || d == TravelDirection.unknown || trip['direction'] == d.name) return;
    trip['direction'] = d.name;
    await store.saveTrip(trip);
  }

  Future<void> endTrip() async {
    _timer?.cancel();
    _timer = null;
    await _accelSub?.cancel();
    _accelSub = null;
    final trip = _trip;
    if (trip == null) return;
    trip['ended_at'] = DateTime.now().toUtc().toIso8601String();
    await store.saveTrip(trip);
    _trip = null;
    unawaited(flush());
  }

  /// Signalement fait depuis la route. Gardé en file si le réseau manque.
  Future<void> queueReport({
    required int axisId,
    required String category,
    String? label,
    required double lon,
    required double lat,
  }) async {
    await store.addReport({
      'client_id': const Uuid().v4(),
      'axis_id': axisId,
      'category': category,
      if (label != null) 'label': label,
      'lon': lon,
      'lat': lat,
      'observed_at': DateTime.now().toUtc().toIso8601String(),
    });
    unawaited(flush());
  }

  /// Envoie tout ce qui attend. S'arrête à la première erreur réseau (on réessaiera).
  Future<void> flush() async {
    if (_flushing) return;
    _flushing = true;
    try {
      for (final r in await store.pendingReports()) {
        try {
          await api.sendReport(r);
          await store.removeReport(r['client_id'] as String);
        } on ApiException catch (e) {
          // Refus définitif (hors axe, catégorie…) : inutile de réessayer
          if (e.status >= 400 && e.status < 500 && e.status != 401 && e.status != 429) {
            await store.removeReport(r['client_id'] as String);
          } else {
            return;
          }
        }
      }
      while (true) {
        final batch = await store.nextBatch();
        if (batch == null) break;
        try {
          await api.sendTelemetry(batch.trip, batch.points);
        } on ApiException catch (e) {
          if (e.status == 404 || e.status == 403 || e.status == 422 || e.status == 451) {
            await store.ackBatch(batch); // lot invalide : on le jette pour ne pas bloquer la file
            continue;
          }
          return;
        }
        await store.ackBatch(batch);
        if (batch.points.isEmpty) break;
      }
    } catch (_) {
      // Pas de réseau : la file attend le prochain essai.
    } finally {
      _flushing = false;
    }
  }
}
