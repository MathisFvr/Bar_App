import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/user_price.dart';

/// Stockage clé/valeur minimal, pour pouvoir remplacer SharedPreferences
/// (tests, futur stockage distant…).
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

/// Prix relevés par l'utilisateur, persistés sur le téléphone.
class UserPriceStore extends ChangeNotifier {
  UserPriceStore(this._storage, {this._clock = DateTime.now});

  static const String storageKey = 'user_prices_v1';

  final KeyValueStorage _storage;
  final DateTime Function() _clock;
  final Map<String, List<UserPrice>> _byBar = {};
  int _idCounter = 0;

  Future<void> load() async {
    String? raw;
    try {
      raw = await _storage.read(storageKey);
    } catch (error) {
      debugPrint('Lecture des prix impossible : $error');
    }
    _byBar.clear();
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final price = UserPrice.fromJson(item);
            if (price != null) {
              _byBar.putIfAbsent(price.barId, () => []).add(price);
            }
          }
        }
      } on FormatException catch (error) {
        debugPrint('Prix enregistrés illisibles, ignorés : $error');
      }
    }
    for (final prices in _byBar.values) {
      prices.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    }
    notifyListeners();
  }

  /// Prix d'un bar, du plus récent au plus ancien.
  List<UserPrice> pricesFor(String barId) =>
      List.unmodifiable(_byBar[barId] ?? const <UserPrice>[]);

  Future<UserPrice> add({
    required String barId,
    required DrinkType drink,
    required double amount,
  }) async {
    final now = _clock();
    final price = UserPrice(
      id: '${now.microsecondsSinceEpoch}-${_idCounter++}',
      barId: barId,
      drink: drink,
      amount: amount,
      recordedAt: now,
    );
    _byBar.putIfAbsent(barId, () => []).insert(0, price);
    notifyListeners();
    await _persist();
    return price;
  }

  Future<void> remove(UserPrice price) async {
    final prices = _byBar[price.barId];
    if (prices == null) return;
    prices.removeWhere((p) => p.id == price.id);
    if (prices.isEmpty) _byBar.remove(price.barId);
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    final all = [
      for (final prices in _byBar.values)
        for (final price in prices) price.toJson(),
    ];
    try {
      await _storage.write(storageKey, jsonEncode(all));
    } catch (error) {
      debugPrint('Enregistrement des prix impossible : $error');
    }
  }
}
