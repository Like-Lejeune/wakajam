/// Adresse de l'API, fixée à la compilation :
///   flutter run --dart-define=API_URL=http://192.168.1.20:8000
/// Par défaut, 10.0.2.2 est l'adresse de la machine hôte vue depuis l'émulateur Android.
const String apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:8000');

/// Achat du Premium dans l'application (MTN MoMo, Orange Money). Coupé par défaut :
/// Google Play impose sa propre facturation pour ce type d'achat, et le Cameroun n'a pas encore d'exception.
/// À activer seulement pour un APK distribué hors du Play Store : --dart-define=PAIEMENT_APP=true
const bool paymentsInApp = bool.fromEnvironment('PAIEMENT_APP');

/// Positions GPS moins précises que ce seuil (mètres) sont ignorées.
const double maxGpsAccuracyM = 50;
