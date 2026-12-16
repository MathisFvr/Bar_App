import 'dart:convert';

import 'package:bar_app/core/config/app_config.dart';
import 'package:bar_app/features/bars/data/bar_data_source.dart';
import 'package:bar_app/features/bars/data/nominatim_bar_source.dart';
import 'package:bar_app/features/bars/data/osm_tag_parser.dart';
import 'package:bar_app/features/bars/data/overpass_bar_source.dart';
import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('OsmTagParser', () {
    test('extracts name with language fallbacks', () {
      expect(OsmTagParser.name({'name': 'Le Zinc'}), 'Le Zinc');
      expect(OsmTagParser.name({'name:ga': 'An Pub'}), 'An Pub');
      expect(OsmTagParser.name({'name:cs': 'U Fleků'}), 'U Fleků');
      expect(OsmTagParser.name({'name:lv': 'Folkklubs ALA'}), 'Folkklubs ALA');
      expect(OsmTagParser.name({'brand': 'BrewDog'}), 'BrewDog');
      expect(OsmTagParser.name({}), OsmTagParser.unnamedBar);
      expect(OsmTagParser.countryCode({'addr:country': 'cz'}), 'CZ');
      expect(OsmTagParser.countryCode({'contact:country': 'LV'}), 'LV');
      expect(OsmTagParser.countryCode({'addr:country': 'invalid'}), isNull);
    });

    test('extracts address from addr:* and contact:* tags', () {
      expect(
        OsmTagParser.address({
          'addr:housenumber': '12',
          'addr:street': 'Rue de la Paix',
          'addr:postcode': '75002',
          'addr:city': 'Paris',
        }),
        '12 Rue de la Paix, 75002 Paris',
      );
      expect(
        OsmTagParser.address({
          'contact:street': 'Store Street',
          'contact:city': 'Dublin',
        }),
        'Store Street, Dublin',
      );
      expect(OsmTagParser.address({}), isNull);
    });

    test('normalizes URLs and splits multi-value phone numbers', () {
      expect(
        OsmTagParser.website({'website': 'example.ie/bar'}),
        'https://example.ie/bar',
      );
      expect(
        OsmTagParser.phone({'phone': '+33 1 42 00 00 00; +33 6 00 00 00 00'}),
        '+33 1 42 00 00 00',
      );
    });

    test('extracts drink prices while ignoring non-drink fees', () {
      final prices = OsmTagParser.prices({
        'price:pint': '6.50 EUR',
        'beer:price': '5.00 EUR',
        'charge': '10 EUR',
        'internet_access:fee': 'no',
        'toilets:fee': '0.50 EUR',
        'parking:price': '2 EUR',
      });
      expect(
        prices,
        const [
          OsmPrice(label: 'Bière', value: '5.00 EUR'),
          OsmPrice(label: 'Tarif', value: '10 EUR'),
          OsmPrice(label: 'Pinte', value: '6.50 EUR'),
        ],
      );
    });
  });

  group('OverpassBarSource', () {
    test('default config covers France, Ireland, the Czech Republic and Latvia', () {
      expect(AppConfig.supportedCountryCodes, ['FR', 'IE', 'CZ', 'LV']);
      final query = OverpassBarSource.buildQuery(
        const LatLng(56.9496, 24.1052),
        1000,
        AppConfig.supportedCountryCodes,
      );
      expect(
        query,
        contains('area["ISO3166-1"~"^(FR|IE|CZ|LV)\$"]["admin_level"="2"]'),
      );
    });

    test('buildQuery restricts results to France and Ireland', () {
      final query = OverpassBarSource.buildQuery(
        const LatLng(53.3498, -6.2603),
        1000,
        const ['FR', 'IE'],
      );
      expect(query, contains('area["ISO3166-1"~"^(FR|IE)\$"]["admin_level"="2"]'));
      expect(query, contains('around:1000,53.349800,-6.260300'));
      expect(query, contains('bar|pub|biergarten'));
    });

    test('parseResponse parses nodes, ways with center, and deduplicates', () {
      final body = jsonEncode({
        'elements': [
          {
            'type': 'node',
            'id': 101,
            'lat': 48.8566,
            'lon': 2.3522,
            'tags': {
              'amenity': 'bar',
              'name': 'Le Comptoir',
              'happy_hours': '17:00-20:00',
              'price:pint': '6.00 EUR',
            },
          },
          {
            'type': 'node',
            'id': 101,
            'lat': 48.8566,
            'lon': 2.3522,
            'tags': {'amenity': 'bar', 'name': 'Duplicate'},
          },
          {
            'type': 'way',
            'id': 202,
            'center': {'lat': 53.3477, 'lon': -6.2634},
            'tags': {'amenity': 'pub', 'name': 'The Temple Bar'},
          },
          {
            'type': 'node',
            'id': 303,
            'lat': 48.85,
            'lon': 2.35,
            'tags': {'amenity': 'restaurant', 'name': 'Ignored'},
          },
        ],
      });

      final bars = OverpassBarSource.parseResponse(body);
      expect(bars, isNotNull);
      expect(bars, hasLength(2));
      expect(bars![0].id, 'node/101');
      expect(bars[0].happyHours, '17:00-20:00');
      expect(bars[0].osmPrices.single.value, '6.00 EUR');
      expect(bars[1].id, 'way/202');
      expect(bars[1].category, BarCategory.pub);
    });

    test('parseResponse returns null on HTML or Overpass error payload', () {
      expect(OverpassBarSource.parseResponse('<html>502</html>'), isNull);
      expect(
        OverpassBarSource.parseResponse(
          jsonEncode({'elements': [], 'remark': 'runtime error: timeout'}),
        ),
        isNull,
      );
    });

    test('fetchNearby falls back to next endpoint on HTTP 502', () async {
      final calls = <String>[];
      final client = MockClient((request) async {
        calls.add(request.url.toString());
        if (calls.length == 1) {
          return http.Response('502 Gateway Timeout', 502);
        }
        return http.Response(
          jsonEncode({
            'elements': [
              {
                'type': 'node',
                'id': 1,
                'lat': 48.8566,
                'lon': 2.3522,
                'tags': {'amenity': 'bar', 'name': 'Bar Secours'},
              },
            ],
          }),
          200,
        );
      });

      final source = OverpassBarSource(
        client: client,
        endpoints: const ['https://e1.test/api', 'https://e2.test/api'],
        maxRounds: 1,
        retryDelay: Duration.zero,
      );
      final bars = await source.fetchNearby(const LatLng(48.8566, 2.3522), 500);
      expect(calls, ['https://e1.test/api', 'https://e2.test/api']);
      expect(bars.single.name, 'Bar Secours');
    });

    test('fetchNearby throws BarSourceException when all endpoints fail', () async {
      final client = MockClient((_) async => http.Response('Busy', 429));
      final source = OverpassBarSource(
        client: client,
        endpoints: const ['https://e1.test/api'],
        maxRounds: 1,
        retryDelay: Duration.zero,
      );
      expect(
        () => source.fetchNearby(const LatLng(48.8566, 2.3522), 500),
        throwsA(isA<BarSourceException>()),
      );
    });
  });

  group('NominatimBarSource', () {
    test('parseResponse parses jsonv2 bars and pubs', () {
      final body = jsonEncode([
        {
          'osm_type': 'node',
          'osm_id': 999,
          'lat': '53.3498',
          'lon': '-6.2603',
          'category': 'amenity',
          'type': 'pub',
          'name': 'The Cobblestone',
          'address': {
            'house_number': '77',
            'road': 'King Street North',
            'city': 'Dublin',
            'country_code': 'ie',
          },
          'extratags': {
            'opening_hours': 'Mo-Su 12:00-23:30',
            'price:pint': '6.20 EUR',
          },
        },
        {
          'osm_type': 'node',
          'osm_id': 1001,
          'lat': '50.0755',
          'lon': '14.4378',
          'category': 'amenity',
          'type': 'pub',
          'name': 'Lokál',
          'address': {
            'city': 'Praha',
            'country_code': 'cz',
          },
          'extratags': {
            'price:pint': '65 CZK',
          },
        },
      ]);
      final bars = NominatimBarSource.parseResponse(body);
      expect(bars, isNotNull);
      expect(bars, hasLength(2));
      expect(bars![0].id, 'node/999');
      expect(bars[0].countryCode, 'IE');
      expect(bars[0].address, '77 King Street North, Dublin');
      expect(bars[0].openingHours, 'Mo-Su 12:00-23:30');
      expect(bars[0].osmPrices.single.value, '6.20 EUR');
      expect(bars[1].id, 'node/1001');
      expect(bars[1].countryCode, 'CZ');
      expect(bars[1].osmPrices.single.value, '65 CZK');
    });

    test('fetchNearby filters out bars outside radius and deduplicates', () async {
      final client = MockClient((request) async {
        expect(request.url.queryParameters['countrycodes'], 'fr,ie,cz,lv');
        return http.Response(
          jsonEncode([
            {
              'osm_type': 'node',
              'osm_id': 1,
              'lat': '48.8567',
              'lon': '2.3522',
              'category': 'amenity',
              'type': 'bar',
              'name': 'Proche',
            },
            {
              'osm_type': 'node',
              'osm_id': 2,
              'lat': '48.9000',
              'lon': '2.3522',
              'category': 'amenity',
              'type': 'bar',
              'name': 'Trop Loin',
            },
          ]),
          200,
        );
      });

      final source = NominatimBarSource(
        client: client,
        minDelayBetweenRequests: Duration.zero,
      );
      final bars = await source.fetchNearby(const LatLng(48.8566, 2.3522), 500);
      expect(bars.map((b) => b.name), ['Proche']);
    });
  });
}
