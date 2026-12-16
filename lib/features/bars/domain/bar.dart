import 'package:latlong2/latlong.dart';

import '../../../core/utils/formatters.dart';
import '../../prices/domain/currency.dart';

/// Type d'établissement (correspond au tag OSM `amenity`).
enum BarCategory {
  bar('bar', 'Bar'),
  pub('pub', 'Pub'),
  biergarten('biergarten', 'Biergarten');

  const BarCategory(this.osmValue, this.label);

  final String osmValue;
  final String label;

  static BarCategory? fromOsm(String? value) {
    for (final category in values) {
      if (category.osmValue == value) return category;
    }
    return null;
  }
}

/// Prix publié dans OpenStreetMap (texte brut, ex. « 6.50 EUR »).
class OsmPrice {
  const OsmPrice({required this.label, required this.value});

  final String label;
  final String value;

  Map<String, Object> toJson() => {'label': label, 'value': value};

  static OsmPrice? fromJson(Object? json) {
    if (json is! Map) return null;
    final label = json['label'];
    final value = json['value'];
    if (label is! String || value is! String) return null;
    return OsmPrice(label: label, value: value);
  }

  @override
  bool operator ==(Object other) =>
      other is OsmPrice && other.label == label && other.value == value;

  @override
  int get hashCode => Object.hash(label, value);
}

/// Un bar, tel que fourni par les sources de données.
class Bar {
  const Bar({
    required this.id,
    required this.name,
    required this.category,
    required this.position,
    this.countryCode,
    this.address,
    this.openingHours,
    this.happyHours,
    this.phone,
    this.website,
    this.menuUrl,
    this.osmPrices = const [],
  });

  /// Identifiant OSM stable, ex. `node/123456`.
  final String id;
  final String name;
  final BarCategory category;
  final LatLng position;

  /// Code pays ISO 3166-1 alpha-2 majuscule (`FR`, `IE`, `CZ`, `LV`…), si connu.
  final String? countryCode;
  final String? address;
  final String? openingHours;
  final String? happyHours;
  final String? phone;
  final String? website;
  final String? menuUrl;
  final List<OsmPrice> osmPrices;

  /// Devise locale présumée de ce bar (d'après le pays, les tags de prix OSM
  /// ou la position géographique).
  AppCurrency get defaultCurrency {
    if (countryCode != null && countryCode!.isNotEmpty) {
      return AppCurrency.forCountryCode(countryCode);
    }
    for (final price in osmPrices) {
      final detected = detectCurrencyInText(price.value);
      if (detected != null) return detected;
    }
    return AppCurrency.forCountryCode(
      AppCurrency.inferSupportedCountryCode(position),
    );
  }

  /// Lien vers la fiche OpenStreetMap (pour consulter ou compléter les
  /// informations, y compris les prix).
  Uri get osmUrl => Uri.parse('https://www.openstreetmap.org/$id');

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'category': category.osmValue,
        'lat': position.latitude,
        'lon': position.longitude,
        if (countryCode != null) 'countryCode': countryCode,
        if (address != null) 'address': address,
        if (openingHours != null) 'openingHours': openingHours,
        if (happyHours != null) 'happyHours': happyHours,
        if (phone != null) 'phone': phone,
        if (website != null) 'website': website,
        if (menuUrl != null) 'menuUrl': menuUrl,
        if (osmPrices.isNotEmpty)
          'osmPrices': [for (final price in osmPrices) price.toJson()],
      };

  static Bar? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final category = BarCategory.fromOsm(json['category']?.toString());
    final lat = json['lat'];
    final lon = json['lon'];
    if (id is! String ||
        id.isEmpty ||
        name is! String ||
        name.isEmpty ||
        category == null ||
        lat is! num ||
        lon is! num) {
      return null;
    }
    final latitude = lat.toDouble();
    final longitude = lon.toDouble();
    if (latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }

    String? optString(String key) {
      final value = json[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final rawPrices = json['osmPrices'];
    final prices = <OsmPrice>[];
    if (rawPrices is List) {
      for (final item in rawPrices) {
        final parsed = OsmPrice.fromJson(item);
        if (parsed != null) prices.add(parsed);
      }
    }

    return Bar(
      id: id,
      name: name,
      category: category,
      position: LatLng(latitude, longitude),
      countryCode: optString('countryCode')?.toUpperCase(),
      address: optString('address'),
      openingHours: optString('openingHours'),
      happyHours: optString('happyHours'),
      phone: optString('phone'),
      website: optString('website'),
      menuUrl: optString('menuUrl'),
      osmPrices: prices,
    );
  }

  /// Combine deux descriptions du même bar : les valeurs de `this` sont
  /// prioritaires, les champs manquants sont complétés par [other].
  Bar mergeWith(Bar other) {
    return Bar(
      id: id,
      name: name,
      category: category,
      position: position,
      countryCode: countryCode ?? other.countryCode,
      address: address ?? other.address,
      openingHours: openingHours ?? other.openingHours,
      happyHours: happyHours ?? other.happyHours,
      phone: phone ?? other.phone,
      website: website ?? other.website,
      menuUrl: menuUrl ?? other.menuUrl,
      osmPrices: osmPrices.isNotEmpty ? osmPrices : other.osmPrices,
    );
  }
}
