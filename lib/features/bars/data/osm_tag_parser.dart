import '../domain/bar.dart';

/// Fonctions de lecture des tags OpenStreetMap, partagées par toutes les
/// sources basées sur OSM (Overpass, Nominatim).
abstract final class OsmTagParser {
  static const String unnamedBar = 'Bar sans nom';

  /// Nom affichable du lieu.
  static String name(Map<String, String> tags) {
    for (final key in const [
      'name',
      'name:fr',
      'name:en',
      'name:ga',
      'name:cs',
      'name:lv',
      'brand',
    ]) {
      final value = tags[key]?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return unnamedBar;
  }

  /// Adresse courte, ex. « 12 Rue de la Paix, 75002 Paris ».
  static String? address(Map<String, String> tags) {
    String? read(String key) {
      final value = (tags['addr:$key'] ?? tags['contact:$key'])?.trim();
      return (value == null || value.isEmpty) ? null : value;
    }

    final street = read('street') ?? read('place');
    final number = read('housenumber');
    final postcode = read('postcode');
    final city = read('city');

    final firstLine = [number, street].whereType<String>().join(' ');
    final secondLine = [postcode, city].whereType<String>().join(' ');
    final parts = [firstLine, secondLine].where((part) => part.isNotEmpty);
    final result = parts.join(', ');
    return result.isEmpty ? null : result;
  }

  static String? phone(Map<String, String> tags) =>
      _firstNonEmpty(tags, const ['phone', 'contact:phone', 'contact:mobile']);

  static String? website(Map<String, String> tags) => _normalizeUrl(
        _firstNonEmpty(tags, const ['website', 'contact:website', 'url']),
      );

  static String? menuUrl(Map<String, String> tags) =>
      _normalizeUrl(_firstNonEmpty(tags, const ['website:menu', 'menu:url']));

  static String? openingHours(Map<String, String> tags) =>
      _firstNonEmpty(tags, const ['opening_hours']);

  static String? happyHours(Map<String, String> tags) =>
      _firstNonEmpty(tags, const ['happy_hours', 'opening_hours:happy_hours']);

  static final RegExp _countryCodePattern = RegExp(r'^[A-Za-z]{2}$');

  /// Code pays ISO 3166-1 alpha-2 majuscule (`FR`, `IE`, `CZ`, `LV`…) s'il est
  /// renseigné dans les tags OSM.
  static String? countryCode(Map<String, String> tags) {
    final raw =
        _firstNonEmpty(tags, const ['addr:country', 'contact:country', 'country']);
    if (raw == null) return null;
    final trimmed = raw.trim();
    return _countryCodePattern.hasMatch(trimmed) ? trimmed.toUpperCase() : null;
  }

  /// Prix éventuellement renseignés dans OSM. Il n'existe pas de convention
  /// unique : on accepte toute clé contenant un segment `price`
  /// (`price:beer`, `beer:price`, `price:pint`…) ou commençant par `charge`.
  static List<OsmPrice> prices(Map<String, String> tags) {
    final result = <OsmPrice>[];
    final keys = tags.keys.toList()..sort();
    for (final key in keys) {
      final value = tags[key]!.trim();
      if (value.isEmpty || !_isPriceKey(key)) continue;
      result.add(OsmPrice(label: priceLabel(key), value: value));
    }
    return result;
  }

  static final RegExp _priceSegment = RegExp(r'(^|[:_])price([:_]|$)');

  static bool _isPriceKey(String key) {
    final lower = key.toLowerCase();
    if (lower.contains('fee') || lower.contains('internet')) return false;
    if (lower.contains('toilets') || lower.contains('parking')) return false;
    return _priceSegment.hasMatch(lower) ||
        lower == 'charge' ||
        lower.startsWith('charge:');
  }

  static const Map<String, String> _labelTranslations = {
    'beer': 'Bière',
    'pint': 'Pinte',
    'half': 'Demi',
    'demi': 'Demi',
    'draught': 'pression',
    'draft': 'pression',
    'bottle': 'bouteille',
    'wine': 'Vin',
    'glass': 'verre',
    'cocktail': 'Cocktail',
    'coffee': 'Café',
    'espresso': 'Café',
    'tea': 'Thé',
    'soda': 'Soft',
    'soft': 'Soft',
    'drink': 'Boisson',
    'drinks': 'Boissons',
    'water': 'Eau',
    'cider': 'Cidre',
    'spirits': 'Alcool fort',
    'whiskey': 'Whiskey',
    'whisky': 'Whisky',
    'shot': 'Shot',
    'stout': 'Stout',
    'guinness': 'Guinness',
    'entry': 'Entrée',
    'entrance': 'Entrée',
  };

  /// Libellé lisible d'une clé de prix (« price:beer » → « Bière »).
  static String priceLabel(String key) {
    final tokens = key
        .toLowerCase()
        .split(RegExp(r'[:_]'))
        .where((token) => token.isNotEmpty && token != 'price' && token != 'charge')
        .map((token) => _labelTranslations[token] ?? token)
        .toList();
    if (tokens.isEmpty) {
      return key.toLowerCase().startsWith('charge') ? 'Tarif' : 'Prix';
    }
    final label = tokens.join(' ');
    return label[0].toUpperCase() + label.substring(1);
  }

  /// Convertit une map JSON quelconque en `Map<String, String>`.
  static Map<String, String> stringTags(Object? raw) {
    if (raw is! Map) return const {};
    final result = <String, String>{};
    raw.forEach((key, value) {
      if (key is String && value != null) result[key] = value.toString();
    });
    return result;
  }

  static String? _firstNonEmpty(Map<String, String> tags, List<String> keys) {
    for (final key in keys) {
      final value = tags[key]?.trim();
      if (value != null && value.isNotEmpty) {
        // OSM sépare parfois plusieurs valeurs par « ; ».
        return key.contains('phone') || key.contains('mobile')
            ? value.split(';').first.trim()
            : value;
      }
    }
    return null;
  }

  static String? _normalizeUrl(String? url) {
    if (url == null) return null;
    final first = url.split(';').first.trim();
    if (first.isEmpty) return null;
    final withScheme = first.startsWith(RegExp(r'https?://', caseSensitive: false))
        ? first
        : 'https://$first';
    final uri = Uri.tryParse(withScheme);
    return (uri == null || uri.host.isEmpty) ? null : withScheme;
  }
}
