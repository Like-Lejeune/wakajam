import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Jeton d'accès stocké de façon chiffrée sur le téléphone.
class AuthStore {
  AuthStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'access_token';
  final FlutterSecureStorage _storage;
  String? _cached;

  Future<String?> token() async => _cached ??= await _storage.read(key: _key);

  Future<void> saveToken(String token) async {
    _cached = token;
    await _storage.write(key: _key, value: token);
  }

  Future<void> clear() async {
    _cached = null;
    await _storage.delete(key: _key);
  }
}
