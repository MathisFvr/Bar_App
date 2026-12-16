import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/geo.dart';
import '../../prices/domain/currency.dart';
import '../domain/bar.dart';
import 'bar_data_source.dart';
import 'osm_tag_parser.dart';

/// Source rapide : recherche Nominatim (OpenStreetMap). Résultats en une à
/// deux secondes mais limités à 40 lieux par requête : sert à afficher
/// quelque chose rapidement, et de secours si Overpass est indisponible.
///
/// Respecte la politique d'usage de Nominatim (1 requête par seconde max,
/// User-Agent identifiant l'application).
class NominatimBarSource implements BarDataSource {
  NominatimBarSource({
    required this._client,
    this._searchUrl = AppConfig.nominatimSearchUrl,
    List<String> countryCodes = AppConfig.supportedCountryCodes,
    this.requestTimeout = const Duration(seconds: 15),
    this.minDelayBetweenRequests = const Duration(milliseconds: 1100),
  }) : _countryCodes = List.unmodifiable(countryCodes);

  final http.Client _client;
  final String _searchUrl;
  final List<String> _countryCodes;
  final Duration requestTimeout;
  final Duration minDelayBetweenRequests;

  /// File d'attente garantissant l'espacement entre deux requêtes.
  Future<void> _queue = Future<void>.value();
  DateTime? _lastRequestAt;

  static const List<String> _searchedAmenities = ['bar', 'pub'];

  @override
  String get name => 'Nominatim';

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) async {
    final bounds = boundsAround(center, radiusMeters);
    final byId = <String, Bar>{};
    final errors = <String>[];
    var successes = 0;

    for (final amenity in _searchedAmenities) {
      try {
        final bars = await _throttled(() => _search(amenity, bounds));
        successes++;
        for (final bar in bars) {
          if (distanceInMeters(center, bar.position) <= radiusMeters) {
            byId.putIfAbsent(bar.id, () => bar);
          }
        }
      } on TimeoutException {
        errors.add('$amenity: délai dépassé');
      } catch (error) {
        errors.add('$amenity: $error');
      }
    }

    if (successes == 0) {
      throw BarSourceException('Nominatim indisponible (${errors.join(' ; ')})');
    }
    return byId.values.toList();
  }

  Future<List<Bar>> _search(String amenity, GeoBounds bounds) async {
    final uri = Uri.parse(_searchUrl).replace(queryParameters: {
      'amenity': amenity,
      'format': 'jsonv2',
      'viewbox': '${bounds.west},${bounds.north},${bounds.east},${bounds.south}',
      'bounded': '1',
      'limit': '40',
      'countrycodes': _countryCodes.map((c) => c.toLowerCase()).join(','),
      'addressdetails': '1',
      'extratags': '1',
    });
    final response = await _client.get(uri, headers: const {
      'User-Agent': AppConfig.userAgent,
      'Accept': 'application/json',
      'Accept-Language': 'fr,en',
    }).timeout(requestTimeout);
    if (response.statusCode != 200) {
      throw BarSourceException('HTTP ${response.statusCode}');
    }
    final bars = parseResponse(utf8.decode(response.bodyBytes));
    if (bars == null) throw const BarSourceException('réponse invalide');
    return bars;
  }

  Future<T> _throttled<T>(Future<T> Function() task) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      final last = _lastRequestAt;
      if (last != null) {
        final wait = minDelayBetweenRequests - DateTime.now().difference(last);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
      _lastRequestAt = DateTime.now();
      try {
        completer.complete(await task());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  /// Analyse une réponse Nominatim (`format=jsonv2`). Renvoie `null` si la
  /// réponse n'est pas une liste JSON.
  static List<Bar>? parseResponse(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! List) return null;

    final bars = <Bar>[];
    for (final item in decoded) {
      final bar = _parseItem(item);
      if (bar != null) bars.add(bar);
    }
    return bars;
  }

  static Bar? _parseItem(Object? item) {
    if (item is! Map) return null;
    if (item['category'] != 'amenity') return null;
    final category = BarCategory.fromOsm(item['type']?.toString());
    if (category == null) return null;

    final osmType = item['osm_type'];
    final osmId = item['osm_id'];
    if (osmType is! String || osmId == null) return null;
    final id = int.tryParse(osmId.toString());
    if (id == null) return null;

    final lat = double.tryParse(item['lat']?.toString() ?? '');
    final lon = double.tryParse(item['lon']?.toString() ?? '');
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
      return null;
    }

    final extra = OsmTagParser.stringTags(item['extratags']);
    final address = OsmTagParser.stringTags(item['address']);
    final rawName = item['name']?.toString().trim();

    final position = LatLng(lat, lon);
    final rawCountryCode = address['country_code']?.trim();
    final nominatimCountry =
        rawCountryCode != null && RegExp(r'^[A-Za-z]{2}$').hasMatch(rawCountryCode)
            ? rawCountryCode.toUpperCase()
            : null;

    return Bar(
      id: '$osmType/$id',
      name: (rawName == null || rawName.isEmpty)
          ? OsmTagParser.name(extra)
          : rawName,
      category: category,
      position: position,
      countryCode: nominatimCountry ??
          OsmTagParser.countryCode(extra) ??
          AppCurrency.inferSupportedCountryCode(position),
      address: _formatAddress(address),
      openingHours: OsmTagParser.openingHours(extra),
      happyHours: OsmTagParser.happyHours(extra),
      phone: OsmTagParser.phone(extra),
      website: OsmTagParser.website(extra),
      menuUrl: OsmTagParser.menuUrl(extra),
      osmPrices: OsmTagParser.prices(extra),
    );
  }

  static String? _formatAddress(Map<String, String> address) {
    final street = address['road'] ?? address['pedestrian'] ?? address['square'];
    final number = address['house_number'];
    final city = address['city'] ??
        address['town'] ??
        address['village'] ??
        address['municipality'];
    final postcode = address['postcode'];

    final firstLine = [number, street].whereType<String>().join(' ');
    final secondLine = [postcode, city].whereType<String>().join(' ');
    final result =
        [firstLine, secondLine].where((part) => part.isNotEmpty).join(', ');
    return result.isEmpty ? null : result;
  }
}
