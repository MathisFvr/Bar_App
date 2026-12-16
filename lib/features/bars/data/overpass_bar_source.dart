import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../prices/domain/currency.dart';
import '../domain/bar.dart';
import 'bar_data_source.dart';
import 'osm_tag_parser.dart';

/// Source principale : API Overpass (OpenStreetMap). Données complètes
/// (horaires, happy hours, prix éventuels) mais serveurs parfois saturés,
/// d'où la rotation entre plusieurs serveurs et les nouvelles tentatives.
class OverpassBarSource implements BarDataSource {
  OverpassBarSource({
    required this._client,
    List<String> endpoints = AppConfig.overpassEndpoints,
    List<String> countryCodes = AppConfig.supportedCountryCodes,
    this.requestTimeout = const Duration(seconds: 45),
    this.maxRounds = 2,
    this.retryDelay = const Duration(seconds: 3),
  })  : _endpoints = List.unmodifiable(endpoints),
        _countryCodes = List.unmodifiable(countryCodes);

  final http.Client _client;
  final List<String> _endpoints;
  final List<String> _countryCodes;
  final Duration requestTimeout;
  final int maxRounds;
  final Duration retryDelay;

  @override
  String get name => 'Overpass';

  /// Requête Overpass QL : bars, pubs et biergartens autour du point,
  /// restreints aux pays couverts.
  static String buildQuery(
    LatLng center,
    int radiusMeters,
    List<String> countryCodes,
  ) {
    final countries = countryCodes.map((c) => c.toUpperCase()).join('|');
    final lat = center.latitude.toStringAsFixed(6);
    final lon = center.longitude.toStringAsFixed(6);
    return '[out:json][timeout:25];'
        'area["ISO3166-1"~"^($countries)\$"]["admin_level"="2"]->.countries;'
        'nwr["amenity"~"^(bar|pub|biergarten)\$"]'
        '(around:$radiusMeters,$lat,$lon)(area.countries);'
        'out center tags;';
  }

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) async {
    final query = buildQuery(center, radiusMeters, _countryCodes);
    final errors = <String>[];

    for (var round = 0; round < maxRounds; round++) {
      if (round > 0) await Future<void>.delayed(retryDelay * round);
      for (final endpoint in _endpoints) {
        try {
          final response = await _client
              .post(
                Uri.parse(endpoint),
                headers: const {
                  'User-Agent': AppConfig.userAgent,
                  'Accept': 'application/json',
                },
                body: {'data': query},
              )
              .timeout(requestTimeout);
          if (response.statusCode != 200) {
            errors.add('$endpoint: HTTP ${response.statusCode}');
            continue;
          }
          final bars = parseResponse(utf8.decode(response.bodyBytes));
          if (bars != null) return bars;
          errors.add('$endpoint: réponse invalide');
        } on TimeoutException {
          errors.add('$endpoint: délai dépassé');
        } catch (error) {
          errors.add('$endpoint: $error');
        }
      }
    }
    throw BarSourceException('Overpass indisponible (${errors.join(' ; ')})');
  }

  /// Analyse une réponse Overpass. Renvoie `null` si la réponse n'est pas
  /// exploitable (page d'erreur HTML, erreur d'exécution…).
  static List<Bar>? parseResponse(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final elements = decoded['elements'];
    if (elements is! List) return null;

    final remark = decoded['remark'];
    if (elements.isEmpty && remark is String && remark.contains('error')) {
      return null;
    }

    final bars = <Bar>[];
    final seen = <String>{};
    for (final element in elements) {
      final bar = _parseElement(element);
      if (bar != null && seen.add(bar.id)) bars.add(bar);
    }
    return bars;
  }

  static Bar? _parseElement(Object? element) {
    if (element is! Map) return null;
    final type = element['type'];
    final id = element['id'];
    if (type is! String || id is! num) return null;

    final tags = OsmTagParser.stringTags(element['tags']);
    final category = BarCategory.fromOsm(tags['amenity']);
    if (category == null) return null;

    final position = _position(element);
    if (position == null) return null;

    return Bar(
      id: '$type/${id.toInt()}',
      name: OsmTagParser.name(tags),
      category: category,
      position: position,
      countryCode: OsmTagParser.countryCode(tags) ??
          AppCurrency.inferSupportedCountryCode(position),
      address: OsmTagParser.address(tags),
      openingHours: OsmTagParser.openingHours(tags),
      happyHours: OsmTagParser.happyHours(tags),
      phone: OsmTagParser.phone(tags),
      website: OsmTagParser.website(tags),
      menuUrl: OsmTagParser.menuUrl(tags),
      osmPrices: OsmTagParser.prices(tags),
    );
  }

  static LatLng? _position(Map<dynamic, dynamic> element) {
    final Object? source = element.containsKey('lat') ? element : element['center'];
    if (source is! Map) return null;
    final lat = source['lat'];
    final lon = source['lon'];
    if (lat is! num || lon is! num) return null;
    final latitude = lat.toDouble();
    final longitude = lon.toDouble();
    if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
      return null;
    }
    return LatLng(latitude, longitude);
  }
}
