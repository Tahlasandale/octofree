import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Interface abstraite de stockage chiffré des secrets par profil d'imprimante
/// (clés API OctoPrint et mots de passe Basic Auth).
abstract class SecretStore {
  Future<String?> readApiKey(String profileId);
  Future<void> writeApiKey(String profileId, String key);
  Future<String?> readBasicAuthPassword(String profileId);
  Future<void> writeBasicAuthPassword(String profileId, String password);
  Future<void> deleteSecretsForProfile(String profileId);
}

/// Implémentation de production basée sur [FlutterSecureStorage].
class SecureSecretStore implements SecretStore {
  const SecureSecretStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static String _apiKeyKey(String profileId) => 'octofree_api_key_$profileId';
  static String _basicAuthKey(String profileId) =>
      'octofree_basic_auth_pwd_$profileId';

  @override
  Future<String?> readApiKey(String profileId) {
    return _storage.read(key: _apiKeyKey(profileId));
  }

  @override
  Future<void> writeApiKey(String profileId, String key) {
    return _storage.write(key: _apiKeyKey(profileId), value: key);
  }

  @override
  Future<String?> readBasicAuthPassword(String profileId) {
    return _storage.read(key: _basicAuthKey(profileId));
  }

  @override
  Future<void> writeBasicAuthPassword(String profileId, String password) {
    return _storage.write(key: _basicAuthKey(profileId), value: password);
  }

  @override
  Future<void> deleteSecretsForProfile(String profileId) async {
    await _storage.delete(key: _apiKeyKey(profileId));
    await _storage.delete(key: _basicAuthKey(profileId));
  }
}

/// Implémentation en mémoire pour les tests unitaires et `testWidgets`.
class InMemorySecretStore implements SecretStore {
  final Map<String, String> _apiKeys = <String, String>{};
  final Map<String, String> _basicAuthPasswords = <String, String>{};

  @override
  Future<String?> readApiKey(String profileId) async => _apiKeys[profileId];

  @override
  Future<void> writeApiKey(String profileId, String key) async {
    _apiKeys[profileId] = key;
  }

  @override
  Future<String?> readBasicAuthPassword(String profileId) async =>
      _basicAuthPasswords[profileId];

  @override
  Future<void> writeBasicAuthPassword(String profileId, String password) async {
    _basicAuthPasswords[profileId] = password;
  }

  @override
  Future<void> deleteSecretsForProfile(String profileId) async {
    _apiKeys.remove(profileId);
    _basicAuthPasswords.remove(profileId);
  }
}
