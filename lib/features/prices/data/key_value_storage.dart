import 'package:shared_preferences/shared_preferences.dart';

/// Stockage clé/valeur minimal, pour pouvoir remplacer SharedPreferences
/// (tests, stockage alternatif…).
abstract interface class KeyValueStorage {
  Future<String?> read(String key);

  Future<void> write(String key, String value);
}

class SharedPreferencesStorage implements KeyValueStorage {
  SharedPreferencesStorage([SharedPreferencesAsync? preferences])
      : _preferences = preferences ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  @override
  Future<String?> read(String key) => _preferences.getString(key);

  @override
  Future<void> write(String key, String value) =>
      _preferences.setString(key, value);
}

class InMemoryStorage implements KeyValueStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}
