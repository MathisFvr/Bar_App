import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/config/app_config.dart';
import '../domain/currency.dart';
import 'key_value_storage.dart';

/// Taux de change par rapport à l'euro (base BCE via Frankfurter) avec cache
/// local et taux de repli hors-ligne.
class ExchangeRateStore extends ChangeNotifier {
  ExchangeRateStore(
    this._storage, {
    this._client,
    this._endpoint = AppConfig.exchangeRatesUrl,
    this._cacheTtl = AppConfig.exchangeRatesCacheTtl,
    this._requestTimeout = const Duration(seconds: 8),
    this._clock = DateTime.now,
  }) : _ratesPerEur = {
          for (final currency in AppCurrency.knownCurrencies)
            if (currency.defaultUnitsPerEur != null)
              currency.code: currency.defaultUnitsPerEur!,
        };

  static const String storageKey = 'exchange_rates_v1';

  final KeyValueStorage _storage;
  final http.Client? _client;
  final String _endpoint;
  final Duration _cacheTtl;
  final Duration _requestTimeout;
  final DateTime Function() _clock;

  final Map<String, double> _ratesPerEur;
  DateTime? _updatedAt;
  Future<void>? _refreshInFlight;

  /// Date de dernière mise à jour des taux en ligne (`null` si seuls les taux
  /// par défaut sont utilisés).
  DateTime? get updatedAt => _updatedAt;

  /// `true` si des taux de change en ligne ont été chargés ou mis en cache.
  bool get hasLiveRates => _updatedAt != null;

  /// Nombre d'unités de [currencyCode] pour 1 EUR, ou `null` si inconnu.
  double? ratePerEur(String currencyCode) {
    final code = AppCurrency.normalizeCode(currencyCode);
    if (code == null) return null;
    if (code == AppCurrency.eur.code) return 1.0;
    return _ratesPerEur[code] ?? AppCurrency.fromCode(code).defaultUnitsPerEur;
  }

  /// Convertit [amount] de la devise [from] vers la devise [to], ou renvoie
  /// `null` si l'un des deux taux est inconnu.
  double? convert(
    double amount, {
    required String from,
    required String to,
  }) {
    final fromCode = AppCurrency.normalizeCode(from);
    final toCode = AppCurrency.normalizeCode(to);
    if (fromCode == null || toCode == null) return null;
    if (fromCode == toCode) return amount;
    final fromRate = ratePerEur(fromCode);
    final toRate = ratePerEur(toCode);
    if (fromRate == null || toRate == null || fromRate <= 0 || toRate <= 0) {
      return null;
    }
    return amount / fromRate * toRate;
  }

  /// Convertit [amount] dans la devise [currencyCode] vers son équivalent EUR.
  double? toEur(double amount, String currencyCode) =>
      convert(amount, from: currencyCode, to: AppCurrency.eur.code);

  /// Charge les taux précédemment mis en cache sur l'appareil.
  Future<void> load() async {
    String? raw;
    try {
      raw = await _storage.read(storageKey);
    } catch (error) {
      debugPrint('Lecture des taux de change impossible : $error');
      return;
    }
    if (raw == null || raw.isEmpty) return;

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (error) {
      debugPrint('Taux de change en cache illisibles, ignorés : $error');
      return;
    }
    if (decoded is! Map) return;

    final rawRates = decoded['rates'];
    if (rawRates is! Map) return;

    final updatedAtRaw = decoded['updatedAt']?.toString();
    final updatedAt =
        updatedAtRaw == null ? null : DateTime.tryParse(updatedAtRaw)?.toLocal();

    var loadedAny = false;
    rawRates.forEach((key, value) {
      if (key is! String || value is! num) return;
      final code = AppCurrency.normalizeCode(key);
      final rate = value.toDouble();
      if (code != null && rate.isFinite && rate > 0) {
        _ratesPerEur[code] = rate;
        loadedAny = true;
      }
    });
    _ratesPerEur[AppCurrency.eur.code] = 1.0;
    if (loadedAny) {
      _updatedAt = updatedAt;
      notifyListeners();
    }
  }

  /// Actualise les taux en ligne si le cache est absent ou expiré (échoue
  /// silencieusement hors-ligne en conservant les taux en cache / par défaut).
  Future<void> refreshIfStale({bool force = false}) {
    final existing = _refreshInFlight;
    if (existing != null) return existing;
    final task = _doRefresh(force: force);
    _refreshInFlight = task;
    return task.whenComplete(() {
      if (identical(_refreshInFlight, task)) {
        _refreshInFlight = null;
      }
    });
  }

  Future<void> _doRefresh({required bool force}) async {
    final client = _client;
    if (client == null) return;

    final now = _clock();
    final updatedAt = _updatedAt;
    if (!force && updatedAt != null && now.difference(updatedAt) < _cacheTtl) {
      return;
    }

    try {
      final response = await client.get(
        Uri.parse(_endpoint),
        headers: const {
          'User-Agent': AppConfig.userAgent,
          'Accept': 'application/json',
        },
      ).timeout(_requestTimeout);
      if (response.statusCode != 200) return;

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) return;
      final rawRates = decoded['rates'];
      if (rawRates is! Map) return;

      var updated = false;
      rawRates.forEach((key, value) {
        if (key is! String || value is! num) return;
        final code = AppCurrency.normalizeCode(key);
        final rate = value.toDouble();
        if (code != null && rate.isFinite && rate > 0) {
          _ratesPerEur[code] = rate;
          updated = true;
        }
      });
      if (!updated) return;

      _ratesPerEur[AppCurrency.eur.code] = 1.0;
      _updatedAt = _clock();
      notifyListeners();
      await _persist();
    } catch (error) {
      debugPrint('Mise à jour des taux de change ignorée : $error');
    }
  }

  Future<void> _persist() async {
    try {
      await _storage.write(
        storageKey,
        jsonEncode({
          'updatedAt': (_updatedAt ?? _clock()).toUtc().toIso8601String(),
          'rates': _ratesPerEur,
        }),
      );
    } catch (error) {
      debugPrint('Enregistrement des taux de change impossible : $error');
    }
  }
}
