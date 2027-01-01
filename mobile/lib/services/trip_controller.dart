import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../config.dart';
import '../data/api_client.dart';
import '../domain/alert_engine.dart';
import '../domain/axis_locator.dart';
import '../domain/models.dart';
import '../domain/phrases.dart';
import '../domain/road_scene.dart';
import '../domain/trip_stats.dart';
import '../domain/voice_prefs.dart';
import 'telemetry_recorder.dart';
import 'voice_service.dart';

class LocationUnavailable implements Exception {
  LocationUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Ce qu'un conducteur peut signaler d'un geste.
class QuickReport {
  const QuickReport(this.label, this.category, [this.spokenLabel]);

  final String label;
  final String category;

  /// Texte lu aux autres conducteurs (attribut « label » d'un danger).
  final String? spokenLabel;

  static const all = [
    QuickReport('Nid-de-poule', 'nid_de_poule'),
    QuickReport('Chaussée dégradée', 'chaussee_degradee'),
    QuickReport('Accident', 'danger', 'accident'),
    QuickReport('Véhicule en panne', 'danger', 'véhicule en panne'),
    QuickReport('Obstacle sur la route', 'danger', 'obstacle sur la route'),
    QuickReport('Autre danger', 'danger'),
  ];
}

/// Relie le GPS, la localisation sur l'axe, le moteur d'alertes, la voix et l'enregistrement.
class TripController extends ChangeNotifier {
  TripController({
    required this.pkg,
    required VoicePrefs prefs,
    required this.voice,
    required this.api,
    required this.recorder,
    TravelDirection plannedDirection = TravelDirection.unknown,
  })  : _locator = AxisLocator(pkg.vertices),
        _planned = plannedDirection,
        _engine = AlertEngine(pkg, prefs);

  final AxisPackage pkg;
  final VoiceService voice;
  final ApiClient api;
  final TelemetryRecorder recorder;
  final AxisLocator _locator;
  final AlertEngine _engine;
  final DirectionTracker _direction = DirectionTracker();

  /// Sens choisi avant le départ, utilisé tant que le GPS ne l'a pas mesuré. La mesure l'emporte toujours.
  TravelDirection _planned;

  /// Résumé du trajet en cours (ou du dernier).
  TripStats stats = TripStats();
  StreamSubscription<Position>? _sub;
  Timer? _liveTimer;
  bool _disposed = false;

  static const Duration liveRefreshEvery = Duration(minutes: 5);

  bool running = false;
  bool onAxis = false;
  double? pk;
  double speedKmh = 0;
  double? distanceToAxisM;
  double? accuracyM;
  int? currentLimit;
  TravelDirection direction = TravelDirection.unknown;
  String? lastAlert;
  DateTime? lastAlertAt;
  Position? _lastFix;

  /// Pour la vue route : heure du dernier point sur l'axe (le dessin avance entre deux points GPS),
  /// éléments visibles autour du conducteur, virage à venir et prochain danger.
  DateTime? pkAt;
  List<SceneItem> scene = const [];
  double bendDeg = 0;
  ({RoadAnnotation annotation, double distanceM})? nextHazard;

  /// Signalement passé à l'instant, à confirmer ou infirmer par le conducteur.
  RoadAnnotation? pendingConfirmation;

  set prefs(VoicePrefs value) => _engine.prefs = value;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (running) return;
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw LocationUnavailable('Activez la localisation du téléphone.');
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      throw LocationUnavailable('Autorisez l\'accès à la position dans les réglages.');
    }

    final LocationSettings settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 1),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'WakaJam',
              notificationText: 'Guidage vocal actif',
              enableWakeLock: true,
              setOngoing: true,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.bestForNavigation, distanceFilter: 0);

    await voice.init();
    _direction.reset();
    stats = TripStats();
    direction = _planned;
    onAxis = false;
    running = true;
    await recorder.startTrip(pkg.axisId);
    unawaited(_refreshLive());
    _liveTimer = Timer.periodic(liveRefreshEvery, (_) => _refreshLive());
    _notify();
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
      _onPosition,
      onError: (Object e) {
        lastAlert = 'Erreur GPS : $e';
        lastAlertAt = DateTime.now();
        _notify();
      },
    );
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _liveTimer?.cancel();
    _liveTimer = null;
    if (running) await recorder.endTrip();
    running = false;
    pendingConfirmation = null;
    await voice.stop();
    _notify();
  }

  /// Télécharge les signalements en cours ; sans réseau, on garde les précédents.
  Future<void> _refreshLive() async {
    try {
      final reports = await api.activeReports(pkg.axisId);
      _engine.live = [
        for (final r in reports)
          if (RoadAnnotation.fromReport(r) case final a?) a,
      ];
    } catch (_) {}
  }

  void _onPosition(Position p) {
    accuracyM = p.accuracy;
    if (p.accuracy > maxGpsAccuracyM) {
      _notify();
      return;
    }
    _lastFix = p;
    final speedMs = math.max(0.0, p.speed);
    speedKmh = speedMs * 3.6;

    final pos = _locator.locate(p.longitude, p.latitude, accuracyM: p.accuracy);
    distanceToAxisM = pos.distanceM;

    if (!pos.onAxis) {
      if (onAxis) {
        voice.sayText(Phrases.axisLeft);
        _direction.reset();
        recorder.breakContinuity();
        stats.breakContinuity();
      }
      onAxis = false;
      currentLimit = null;
      scene = const [];
      nextHazard = null;
      bendDeg = 0;
      _notify();
      return;
    }
    if (!onAxis) voice.sayText(Phrases.axisJoined(pkg.axisName));
    onAxis = true;
    pk = pos.pk;
    pkAt = DateTime.now();

    // Trace enregistrée seulement sur l'axe (rien en ville, rien ailleurs)
    unawaited(recorder.addPoint(
      time: p.timestamp,
      lon: p.longitude,
      lat: p.latitude,
      speedMs: speedMs,
      heading: p.heading,
      accuracyM: p.accuracy,
    ));

    final detected = _direction.update(pos, headingDeg: p.heading, speedMs: speedMs);
    if (detected != TravelDirection.unknown) {
      unawaited(recorder.updateDirection(detected)); // n'écrit que si le sens change
      _planned = detected;
    }
    direction = _planned;

    for (final alert in _engine.update(pk: pos.pk, speedKmh: speedKmh, direction: direction)) {
      lastAlert = alert.text;
      lastAlertAt = DateTime.now();
      voice.say(alert);
      stats.alertsSpoken++;
    }
    currentLimit = _engine.currentLimit(pos.pk, direction);
    stats.addPoint(time: p.timestamp, pk: pos.pk, speedKmh: speedKmh, limit: currentLimit);
    scene = RoadScene.fromEngine(_engine, pos.pk, direction);
    bendDeg = _locator.bendAhead(pos.pk, direction);
    nextHazard = _engine.nextHazard(pos.pk, direction);

    final toConfirm = _engine.reportToConfirm(pos.pk, direction);
    if (toConfirm != null && pendingConfirmation == null) {
      pendingConfirmation = toConfirm;
      voice.sayText('Le signalement est-il toujours là ? Répondez sur l\'écran.');
    }
    _notify();
  }

  /// Signalement d'un geste, à la position actuelle.
  Future<bool> report(QuickReport r) async {
    final fix = _lastFix;
    if (fix == null || !onAxis) {
      voice.sayText('Signalement impossible : vous n\'êtes pas sur l\'axe.', safety: true);
      return false;
    }
    await recorder.queueReport(
      axisId: pkg.axisId,
      category: r.category,
      label: r.spokenLabel,
      lon: fix.longitude,
      lat: fix.latitude,
    );
    stats.reportsSent++;
    voice.sayText('Merci, signalement enregistré.', safety: true);
    return true;
  }

  /// Réponse à « toujours là ? ». Sans réseau, la réponse est simplement abandonnée.
  Future<void> answerConfirmation(bool stillThere) async {
    final a = pendingConfirmation;
    pendingConfirmation = null;
    _notify();
    if (a == null || !a.isReport) return;
    try {
      await api.voteReport(a.reportId, stillThere);
    } catch (_) {}
  }

  void dismissConfirmation() {
    pendingConfirmation = null;
    _notify();
  }

  void askNextHazard() {
    final at = pk;
    final text = at == null || !onAxis
        ? 'Vous n\'êtes pas sur l\'axe.'
        : _engine.nextHazardPhrase(at, direction);
    lastAlert = text;
    lastAlertAt = DateTime.now();
    voice.sayText(text, safety: true);
    _notify();
  }

  void askCurrentLimit() {
    final limit = currentLimit;
    voice.sayText(
      limit == null ? 'Limite inconnue sur ce tronçon.' : 'Limite actuelle : $limit kilomètres heure.',
      safety: true,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _sub = null;
    _liveTimer?.cancel();
    if (running) recorder.endTrip();
    voice.stop();
    super.dispose();
  }
}
