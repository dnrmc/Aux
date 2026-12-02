import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api/navidrome_client.dart';

class SessionStore {
  static const _storage = FlutterSecureStorage();
  static const _serverKey = 'server';
  static const _usernameKey = 'username';
  static const _passwordKey = 'password';

  static Future<Credentials?> load() async {
    final server = await _storage.read(key: _serverKey);
    final username = await _storage.read(key: _usernameKey);
    final password = await _storage.read(key: _passwordKey);
    if (server == null || username == null || password == null) return null;
    return Credentials(server: server, username: username, password: password);
  }

  static Future<void> save(Credentials credentials) async {
    await _storage.write(key: _serverKey, value: credentials.server);
    await _storage.write(key: _usernameKey, value: credentials.username);
    await _storage.write(key: _passwordKey, value: credentials.password);
  }

  static Future<void> clear() async {
    await _storage.delete(key: _passwordKey);
  }

  static Future<String?> lastServer() => _readOrNull(_serverKey);

  static Future<String?> lastUsername() => _readOrNull(_usernameKey);

  static Future<String?> _readOrNull(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }
}
