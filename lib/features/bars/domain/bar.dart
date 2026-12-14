import 'package:latlong2/latlong.dart';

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
  final String? address;
  final String? openingHours;
  final String? happyHours;
  final String? phone;
  final String? website;
  final String? menuUrl;
  final List<OsmPrice> osmPrices;

  /// Lien vers la fiche OpenStreetMap (pour consulter ou compléter les
  /// informations, y compris les prix).
  Uri get osmUrl => Uri.parse('https://www.openstreetmap.org/$id');

  /// Combine deux descriptions du même bar : les valeurs de `this` sont
  /// prioritaires, les champs manquants sont complétés par [other].
  Bar mergeWith(Bar other) {
    return Bar(
      id: id,
      name: name,
      category: category,
      position: position,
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
