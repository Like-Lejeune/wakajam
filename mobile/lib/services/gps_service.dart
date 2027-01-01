import 'package:geolocator/geolocator.dart';

enum GpsStatus { ready, serviceOff, notAllowed, blocked }

/// Accès au GPS du téléphone pour les écrans de préparation (remplaçable dans les tests).
class GpsService {
  const GpsService();

  Future<GpsStatus> status() async {
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.deniedForever) return GpsStatus.blocked;
    if (perm == LocationPermission.denied || perm == LocationPermission.unableToDetermine) return GpsStatus.notAllowed;
    if (!await Geolocator.isLocationServiceEnabled()) return GpsStatus.serviceOff;
    return GpsStatus.ready;
  }

  Future<GpsStatus> request() async {
    if (await Geolocator.checkPermission() == LocationPermission.denied) await Geolocator.requestPermission();
    return status();
  }

  /// Précision du point actuel en mètres ; null si aucun point n'arrive dans le délai.
  Future<double?> currentAccuracyM() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          timeLimit: Duration(seconds: 30),
        ),
      );
      return p.accuracy;
    } catch (_) {
      return null;
    }
  }

  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
  Future<void> openAppSettings() => Geolocator.openAppSettings();
}
