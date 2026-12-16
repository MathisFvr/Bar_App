import 'package:bar_app/core/config/app_config.dart';
import 'package:bar_app/core/utils/formatters.dart';
import 'package:bar_app/core/utils/geo.dart';
import 'package:bar_app/features/prices/domain/currency.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('formatters', () {
    test('formatDistance rounds meters and formats kilometers in French', () {
      expect(formatDistance(0), '0 m');
      expect(formatDistance(14), '10 m');
      expect(formatDistance(356), '360 m');
      expect(formatDistance(1000), '1,0 km');
      expect(formatDistance(2450), '2,5 km');
      expect(formatDistance(12400), '12 km');
    });

    test('formatRadius formats meters and kilometers cleanly', () {
      expect(formatRadius(500), '500 m');
      expect(formatRadius(1000), '1 km');
      expect(formatRadius(1500), '1,5 km');
      expect(formatRadius(5000), '5 km');
      expect(formatRadius(10000), '10 km');
      expect(AppConfig.radiusOptionsMeters, contains(10000));
    });

    test('formatEuro formats with comma decimal separator', () {
      expect(formatEuro(6), '6,00 €');
      expect(formatEuro(6.5), '6,50 €');
      expect(formatEuro(7.25), '7,25 €');
    });

    test('formatPrice formats multiple currencies in French and English', () {
      expect(formatPrice(65, currency: AppCurrency.czk), '65 Kč');
      expect(
        formatPrice(65.5, currency: AppCurrency.czk, decimalSeparator: ','),
        '65,50 Kč',
      );
      expect(
        formatPrice(
          65,
          currency: AppCurrency.czk,
          decimalSeparator: '.',
          preferPrefixSymbol: true,
        ),
        '65 Kč',
      );
      expect(
        formatPrice(
          5.5,
          currency: AppCurrency.gbp,
          decimalSeparator: '.',
          preferPrefixSymbol: true,
        ),
        '£5.50',
      );
      expect(
        formatPrice(18, currency: AppCurrency.pln),
        '18 zł',
      );
      expect(
        formatPrice(25, currency: AppCurrency.fromCode('RON')),
        '25,00 RON',
      );
    });

    test('parseAmount accepts French, English and foreign currency formats', () {
      expect(parseAmount('6,50'), 6.5);
      expect(parseAmount('6.5'), 6.5);
      expect(parseAmount(' 7 € '), 7.0);
      expect(parseAmount('65 Kč'), 65.0);
      expect(parseAmount('65 CZK'), 65.0);
      expect(parseAmount('£5.20'), 5.2);
      expect(parseAmount('18 zł'), 18.0);
      expect(parseAmount(''), isNull);
      expect(parseAmount('abc'), isNull);
      expect(parseAmount('65 abc'), isNull);
      expect(parseAmount('-5'), isNull);
      expect(parseAmount('5.123'), isNull);
    });

    test('extractFirstNumber and parseOsmPrice parse multi-currency OSM values', () {
      expect(extractFirstNumber('6.50 EUR'), 6.5);
      expect(extractFirstNumber('€5,80'), 5.8);
      expect(extractFirstNumber('approx 7€'), 7.0);
      expect(extractFirstNumber('free'), isNull);

      final czkSymbol = parseOsmPrice('65,- Kč');
      expect(czkSymbol?.amount, 65.0);
      expect(czkSymbol?.currency, AppCurrency.czk);

      final czkCode = parseOsmPrice('55 CZK');
      expect(czkCode?.amount, 55.0);
      expect(czkCode?.currency, AppCurrency.czk);

      final fallback = parseOsmPrice('59', fallbackCurrency: AppCurrency.czk);
      expect(fallback?.amount, 59.0);
      expect(fallback?.currency, AppCurrency.czk);

      final gbp = parseOsmPrice('£5.40');
      expect(gbp?.amount, 5.4);
      expect(gbp?.currency, AppCurrency.gbp);

      final custom = parseOsmPrice('25 RON');
      expect(custom?.amount, 25.0);
      expect(custom?.currency.code, 'RON');
    });

    test('normalizeSearchText folds French, Czech and Latvian diacritics', () {
      expect(normalizeSearchText('  L’Étoile Café  '), "l'etoile cafe");
      expect(normalizeSearchText('Au Cœur de Bière'), 'au coeur de biere');
      expect(normalizeSearchText('U Fleků Žižkov'), 'u fleku zizkov');
      expect(normalizeSearchText('Āgenskalns Alus Darbnīca'), 'agenskalns alus darbnica');
      expect(normalizeSearchText('   '), '');
    });
  });

  group('geo', () {
    test('distanceInMeters returns 0 for identical points', () {
      const paris = LatLng(48.8566, 2.3522);
      expect(distanceInMeters(paris, paris), closeTo(0, 0.001));
    });

    test('distanceInMeters computes Paris to Dublin accurately', () {
      const paris = LatLng(48.8566, 2.3522);
      const dublin = LatLng(53.3498, -6.2603);
      final distanceKm = distanceInMeters(paris, dublin) / 1000;
      expect(distanceKm, closeTo(780, 10));
    });

    test('boundsAround creates a symmetric box covering the radius', () {
      const dublin = LatLng(53.3498, -6.2603);
      final bounds = boundsAround(dublin, 1000);
      expect(bounds.north, greaterThan(dublin.latitude));
      expect(bounds.south, lessThan(dublin.latitude));
      expect(bounds.east, greaterThan(dublin.longitude));
      expect(bounds.west, lessThan(dublin.longitude));

      final northDist =
          distanceInMeters(dublin, LatLng(bounds.north, dublin.longitude));
      final eastDist =
          distanceInMeters(dublin, LatLng(dublin.latitude, bounds.east));
      expect(northDist, closeTo(1000, 20));
      expect(eastDist, closeTo(1000, 20));
    });

    test('boundsAround clamps coordinates to valid lat/lon limits on huge radii', () {
      const paris = LatLng(48.8566, 2.3522);
      final bounds = boundsAround(paris, 20020000);
      expect(bounds.south, greaterThanOrEqualTo(-90));
      expect(bounds.north, lessThanOrEqualTo(90));
      expect(bounds.west, greaterThanOrEqualTo(-180));
      expect(bounds.east, lessThanOrEqualTo(180));
    });
  });
}
