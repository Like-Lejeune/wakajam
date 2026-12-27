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

/// Réponse à une demande de code SMS.
class CodeRequest {
  CodeRequest({required this.phone, required this.resendIn, this.debugCode});

  /// Numéro tel que le serveur l'enregistre.
  final String phone;
  final Duration resendIn;

  /// Rempli seulement si le serveur est en mode démonstration (OTP_DEBUG).
  final String? debugCode;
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

  /// Envoie un code par SMS. [purpose] : `inscription` ou `mot_de_passe`.
  Future<CodeRequest> requestCode(String phone, {String purpose = 'inscription'}) async {
    final body = await _publicPost('/auth/code', {'phone': phone, 'purpose': purpose});
    return CodeRequest(
      phone: body['phone'] as String,
      resendIn: Duration(seconds: (body['resend_in'] as num).toInt()),
      debugCode: body['debug_code'] as String?,
    );
  }

  /// Inscription : nom, numéro prouvé par le code SMS, mot de passe, conditions acceptées.
  Future<void> register({
    required String phone,
    required String fullName,
    required String password,
    required String code,
  }) async {
    final body = await _publicPost('/auth/register', {
      'phone': phone,
      'full_name': fullName,
      'password': password,
      'code': code,
      'accept_terms': true,
    });
    await auth.saveToken(body['access_token'] as String);
  }

  Future<void> resetPassword({required String phone, required String code, required String newPassword}) async {
    final body = await _publicPost('/auth/password/reset', {'phone': phone, 'code': code, 'new_password': newPassword});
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
