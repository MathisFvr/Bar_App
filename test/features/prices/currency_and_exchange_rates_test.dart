import 'dart:convert';

import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/prices/data/exchange_rate_service.dart';
import 'package:bar_app/features/prices/data/key_value_storage.dart';
import 'package:bar_app/features/prices/domain/currency.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('AppCurrency', () {
    test('maps supported countries to their local currencies', () {
      expect(AppCurrency.forCountryCode('FR'), AppCurrency.eur);
      expect(AppCurrency.forCountryCode('IE'), AppCurrency.eur);
      expect(AppCurrency.forCountryCode('LV'), AppCurrency.eur);
      expect(AppCurrency.forCountryCode('CZ'), AppCurrency.czk);
      expect(AppCurrency.forCountryCode('cz'), AppCurrency.czk);
      expect(AppCurrency.forCountryCode('GB'), AppCurrency.gbp);
      expect(AppCurrency.forCountryCode('CH'), AppCurrency.chf);
      expect(AppCurrency.forCountryCode('PL'), AppCurrency.pln);
      expect(AppCurrency.forCountryCode(null), AppCurrency.eur);
    });

    test('infers supported country code from coordinates', () {
      expect(
        AppCurrency.inferSupportedCountryCode(const LatLng(48.8566, 2.3522)),
        'FR',
      );
      expect(
        AppCurrency.inferSupportedCountryCode(const LatLng(53.3498, -6.2603)),
        'IE',
      );
      expect(
        AppCurrency.inferSupportedCountryCode(const LatLng(50.0755, 14.4378)),
        'CZ',
      );
      expect(
        AppCurrency.inferSupportedCountryCode(const LatLng(56.9496, 24.1052)),
        'LV',
      );
    });

    test('resolves known and custom ISO 4217 currency codes', () {
      expect(AppCurrency.fromCode('czk'), AppCurrency.czk);
      expect(AppCurrency.fromCode('EUR'), AppCurrency.eur);
      final ron = AppCurrency.fromCode('ron');
      expect(ron.code, 'RON');
      expect(ron.symbol, 'RON');
      expect(AppCurrency.fromCode('invalid'), AppCurrency.eur);
      expect(AppCurrency.fromCode(null), AppCurrency.eur);
    });

    test('infers Bar.defaultCurrency from countryCode, OSM prices or coordinates', () {
      const pragueBar = Bar(
        id: 'node/cz1',
        name: 'U Fleků',
        category: BarCategory.pub,
        position: LatLng(50.0789, 14.4170),
      );
      expect(pragueBar.defaultCurrency, AppCurrency.czk);

      const rigaBar = Bar(
        id: 'node/lv1',
        name: 'Folkklubs ALA',
        category: BarCategory.pub,
        position: LatLng(56.9475, 24.1095),
      );
      expect(rigaBar.defaultCurrency, AppCurrency.eur);

      const explicitCountryBar = Bar(
        id: 'node/ch1',
        name: 'Border Bar',
        category: BarCategory.bar,
        position: LatLng(46.2044, 6.1432),
        countryCode: 'CH',
      );
      expect(explicitCountryBar.defaultCurrency, AppCurrency.chf);
    });
  });

  group('ExchangeRateStore', () {
    test('uses default fallback rates offline and converts cleanly', () {
      final store = ExchangeRateStore(InMemoryStorage());
      expect(store.hasLiveRates, isFalse);
      expect(store.convert(50, from: 'CZK', to: 'EUR'), closeTo(2.0, 0.01));
      expect(store.convert(2, from: 'EUR', to: 'CZK'), closeTo(50.0, 0.01));
      expect(store.convert(10, from: 'EUR', to: 'EUR'), 10.0);
      expect(store.convert(10, from: 'ZZZ', to: 'EUR'), isNull);
    });

    test('fetches live rates, persists them, and reloads without network', () async {
      final storage = InMemoryStorage();
      var now = DateTime.utc(2026, 12, 16, 9, 0);
      var networkCalls = 0;

      final client = MockClient((request) async {
        networkCalls++;
        expect(request.url.toString(), 'https://rates.test/latest?base=EUR');
        return http.Response(
          jsonEncode({
            'base': 'EUR',
            'date': '2026-12-16',
            'rates': {'CZK': 25.5, 'GBP': 0.84, 'RON': 5.0},
          }),
          200,
        );
      });

      final store = ExchangeRateStore(
        storage,
        client: client,
        endpoint: 'https://rates.test/latest?base=EUR',
        cacheTtl: const Duration(hours: 24),
        clock: () => now,
      );

      await store.refreshIfStale();
      expect(networkCalls, 1);
      expect(store.hasLiveRates, isTrue);
      expect(store.ratePerEur('CZK'), 25.5);
      expect(store.convert(51, from: 'CZK', to: 'EUR'), closeTo(2.0, 0.001));
      expect(store.convert(25, from: 'RON', to: 'EUR'), closeTo(5.0, 0.001));

      // Within TTL: no second HTTP call.
      now = now.add(const Duration(hours: 2));
      await store.refreshIfStale();
      expect(networkCalls, 1);

      // Fresh instance reloads cached rates with 0 network calls.
      final reloaded = ExchangeRateStore(
        storage,
        client: client,
        endpoint: 'https://rates.test/latest?base=EUR',
        cacheTtl: const Duration(hours: 24),
        clock: () => now,
      );
      await reloaded.load();
      expect(reloaded.hasLiveRates, isTrue);
      expect(reloaded.ratePerEur('CZK'), 25.5);
      await reloaded.refreshIfStale();
      expect(networkCalls, 1);
    });

    test('fails silently offline and keeps fallback rates', () async {
      final client = MockClient((_) async => http.Response('Down', 503));
      final store = ExchangeRateStore(
        InMemoryStorage(),
        client: client,
        endpoint: 'https://rates.test/latest',
      );

      await store.refreshIfStale();
      expect(store.hasLiveRates, isFalse);
      expect(store.convert(25, from: 'CZK', to: 'EUR'), closeTo(1.0, 0.01));
    });
  });
}
