import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/models.dart';
import '../domain/voice_prefs.dart';
import 'auth_store.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => message;
}

/// Vérification de numéro par bip en cours.
class BipCheck {
  BipCheck({required this.checkId, required this.secret, required this.phone, required this.bipNumber, this.simulation = false});

  factory BipCheck.fromJson(Map<String, dynamic> j) => BipCheck(
        checkId: j['check_id'] as String,
        secret: j['secret'] as String,
        phone: j['phone'] as String,
        bipNumber: j['bip_number'] as String,
        simulation: j['simulation'] as bool? ?? false,
      );

  final String checkId;
  final String secret;

  /// Numéro à partir duquel biper (celui du compte).
  final String phone;

  /// Numéro WakaJam à biper.
  final String bipNumber;

  /// Serveur de démonstration : le bip peut être simulé.
  final bool simulation;
}

class Account {
  Account({required this.phone, required this.fullName, required this.phoneVerified});

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        phone: j['phone'] as String,
        fullName: j['full_name'] as String?,
        phoneVerified: j['phone_verified_at'] != null,
      );

  final String phone;
  final String? fullName;
  final bool phoneVerified;
}

class ApiClient {
  ApiClient({required this.baseUrl, required this.auth, http.Client? client})
      : _http = client ?? http.Client();

  final String baseUrl;
  final AuthStore auth;
  final http.Client _http;

  static const _timeout = Duration(seconds: 20);
  static const _packageTimeout = Duration(seconds: 90);

  Uri _u(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Future<Map<String, String>> _headers({bool json = false}) async {
    final token = await auth.token();
    return {
      if (json) 'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  dynamic _decode(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes));

  Future<void> _check(http.Response r) async {
    if (r.statusCode < 400) return;
    if (r.statusCode == 401) await auth.clear();
    var message = 'Erreur ${r.statusCode}';
    try {
      final body = _decode(r);
      if (body is Map && body['detail'] is String) message = body['detail'] as String;
    } catch (_) {}
    throw ApiException(r.statusCode, message);
  }

  Future<Map<String, dynamic>> _publicPost(String path, Map<String, dynamic> body) async {
    final r = await _http
        .post(_u(path), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
        .timeout(_timeout);
    await _check(r);
    return (_decode(r) as Map).cast<String, dynamic>();
  }

  Future<void> login(String phone, String password) async {
    final body = await _publicPost('/auth/login', {'phone': phone, 'password': password});
    await auth.saveToken(body['access_token'] as String);
  }

  /// Inscription libre : nom, numéro, mot de passe, conditions acceptées.
  /// Le numéro sera vérifié plus tard (bip ou paiement mobile money).
  Future<void> register({required String phone, required String fullName, required String password}) async {
    final body = await _publicPost('/auth/register', {
      'phone': phone,
      'full_name': fullName,
      'password': password,
      'accept_terms': true,
    });
    await auth.saveToken(body['access_token'] as String);
  }

  /// Compte connecté : nom, numéro, numéro vérifié ou non.
  Future<Account> me() async {
    final r = await _http.get(_u('/auth/me'), headers: await _headers()).timeout(_timeout);
    await _check(r);
    return Account.fromJson((_decode(r) as Map).cast<String, dynamic>());
  }

  /// Vérifier son numéro : renvoie le numéro WakaJam à biper.
  Future<BipCheck> startPhoneVerification() async {
    final r = await _http.post(_u('/me/phone/verify'), headers: await _headers()).timeout(_timeout);
    await _check(r);
    return BipCheck.fromJson((_decode(r) as Map).cast<String, dynamic>());
  }

  /// Mot de passe oublié, étape 1 : bip depuis le numéro du compte.
  Future<BipCheck> startPasswordBip(String phone) async =>
      BipCheck.fromJson(await _publicPost('/auth/password/bip', {'phone': phone}));

  /// `en_attente`, `confirmee`, `expiree` ou `utilisee`.
  Future<String> bipState(BipCheck check) async {
    final r = await _http
        .get(_u('/auth/bip/${check.checkId}', {'secret': check.secret}))
        .timeout(_timeout);
    await _check(r);
    return (_decode(r) as Map)['state'] as String;
  }

  /// Serveur de démonstration seulement : fait comme si le bip avait été reçu.
  Future<String> simulateBip(BipCheck check) async =>
      (await _publicPost('/auth/bip/${check.checkId}/simulate', {'secret': check.secret}))['state'] as String;

  /// Mot de passe oublié, étape 2 : après le bip.
  Future<void> resetPassword({required BipCheck check, required String newPassword}) async {
    final body = await _publicPost('/auth/password/reset', {
      'check_id': check.checkId,
      'secret': check.secret,
      'new_password': newPassword,
    });
    await auth.saveToken(body['access_token'] as String);
  }

  Future<List<AxisSummary>> listAxes() async {
    final r = await _http.get(_u('/axes'), headers: await _headers()).timeout(_timeout);
    await _check(r);
    return (_decode(r) as List)
        .map((e) => AxisSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Renvoie le texte JSON du paquet, ou null si la version locale est déjà à jour.
  Future<String?> fetchPackageJson(int axisId, {int? sinceVersion}) async {
    final r = await _http
        .get(
          _u('/axes/$axisId/package', {if (sinceVersion != null) 'since_version': '$sinceVersion'}),
          headers: await _headers(),
        )
        .timeout(_packageTimeout);
    if (r.statusCode == 304) return null;
    await _check(r);
    return utf8.decode(r.bodyBytes);
  }

  Future<VoicePrefs> getPreferences() async {
    final r = await _http.get(_u('/me/preferences'), headers: await _headers()).timeout(_timeout);
    await _check(r);
    return VoicePrefs.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<void> putPreferences(VoicePrefs prefs) async {
    final r = await _http
        .put(_u('/me/preferences'), headers: await _headers(json: true), body: jsonEncode(prefs.toJson()))
        .timeout(_timeout);
    await _check(r);
  }

  Future<Map<String, dynamic>> _postJson(String path, Map<String, dynamic> body) async {
    final r = await _http
        .post(_u(path), headers: await _headers(json: true), body: jsonEncode(body))
        .timeout(_timeout);
    await _check(r);
    return _decode(r) as Map<String, dynamic>;
  }

  /// Lot de points d'un trajet (rejouable sans doublon côté serveur).
  Future<Map<String, dynamic>> sendTelemetry(Map<String, dynamic> trip, List<Map<String, dynamic>> points) =>
      _postJson('/telemetry/batch', {'trip': trip, 'points': points});

  Future<Map<String, dynamic>> sendReport(Map<String, dynamic> report) => _postJson('/reports', report);

  Future<Map<String, dynamic>> voteReport(String reportId, bool stillThere) =>
      _postJson('/reports/$reportId/vote', {'still_there': stillThere});

  /// Signalements en cours sur l'axe.
  Future<List<Map<String, dynamic>>> activeReports(int axisId) async {
    final r = await _http.get(_u('/axes/$axisId/reports'), headers: await _headers()).timeout(_timeout);
    await _check(r);
    return (_decode(r) as List).map((e) => e as Map<String, dynamic>).toList();
  }

  Future<void> putConsents({bool? telemetry, bool? scoreSharing}) async {
    final r = await _http
        .put(
          _u('/me/consents'),
          headers: await _headers(json: true),
          body: jsonEncode({
            if (telemetry != null) 'telemetry': telemetry,
            if (scoreSharing != null) 'score_sharing': scoreSharing,
          }),
        )
        .timeout(_timeout);
    await _check(r);
  }

  /// Droits du compte (gratuit, premium, flotte…), pour adapter l'interface.
  Future<Set<String>> entitlements() async {
    final r = await _http.get(_u('/me/entitlements'), headers: await _headers()).timeout(_timeout);
    await _check(r);
    return ((_decode(r) as Map)['features'] as List).map((e) => e as String).toSet();
  }
}
