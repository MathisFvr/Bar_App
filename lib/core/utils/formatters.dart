import '../../features/prices/domain/currency.dart';

/// Formate une distance : « 350 m » ou « 1,2 km » (ou « 1.2 km »).
String formatDistance(double meters, {String decimalSeparator = ','}) {
  if (meters < 1000) {
    final rounded = (meters / 10).round() * 10;
    return '$rounded m';
  }
  final km = meters / 1000;
  final text = km < 10 ? km.toStringAsFixed(1) : km.toStringAsFixed(0);
  return '${text.replaceAll('.', decimalSeparator)} km';
}

/// Formate un rayon de recherche : « 500 m », « 2 km ».
String formatRadius(int meters, {String decimalSeparator = ','}) {
  if (meters < 1000) return '$meters m';
  final km = meters / 1000;
  final text = km == km.roundToDouble()
      ? km.toStringAsFixed(0)
      : km.toStringAsFixed(1).replaceAll('.', decimalSeparator);
  return '$text km';
}

/// Formate un prix dans la devise donnée (« 6,50 € », « €6.50 », « 65 Kč »…).
String formatPrice(
  double amount, {
  AppCurrency currency = AppCurrency.eur,
  String decimalSeparator = ',',
  bool preferPrefixSymbol = false,
}) {
  final String number;
  if (!currency.alwaysShowDecimals && currency.isWholeAmount(amount)) {
    number = amount.round().toString();
  } else {
    number = amount.toStringAsFixed(2).replaceAll('.', decimalSeparator);
  }
  final usePrefix = preferPrefixSymbol && currency.symbolBeforeInEnglish;
  return usePrefix
      ? '${currency.symbol}$number'
      : '$number ${currency.symbol}';
}

/// Formate un prix en euros : « 6,50 € » ou « €6.50 ».
String formatEuro(
  double amount, {
  String decimalSeparator = ',',
  bool symbolBefore = false,
}) =>
    formatPrice(
      amount,
      currency: AppCurrency.eur,
      decimalSeparator: decimalSeparator,
      preferPrefixSymbol: symbolBefore,
    );

final RegExp _knownAmountCurrencyPattern = RegExp(
  r'(?:€|£|\$|kč|zł|(?<![a-z])(?:kc|zl|ft|kr|eur|czk|gbp|chf|pln|usd|huf|sek|dkk|nok)(?![a-z]))',
  caseSensitive: false,
);

/// Lit un montant saisi par l'utilisateur (« 6,5 », « 6.50 », « 6 € »,
/// « 65 Kč », « 65 CZK »). Renvoie `null` si la saisie n'est pas valide.
double? parseAmount(String input) {
  final cleaned = input
      .replaceAll('\u00A0', ' ')
      .replaceAll(_knownAmountCurrencyPattern, '')
      .replaceAll(' ', '')
      .replaceAll(',', '.')
      .trim();
  if (cleaned.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(cleaned)) return null;
  return double.tryParse(cleaned);
}

/// Extrait le premier nombre d'un texte libre (« 5.50 EUR » → 5.5).
double? extractFirstNumber(String text) {
  final match = RegExp(r'(\d+(?:[.,]\d+)?)').firstMatch(text);
  if (match == null) return null;
  return double.tryParse(match.group(1)!.replaceAll(',', '.'));
}

const Set<String> _nonCurrencyUpperTokens = {
  'MIN',
  'MAX',
  'PER',
  'AVG',
  'EST',
  'APP',
  'TAX',
  'VAT',
  'TTC',
  'NET',
  'FOR',
  'AND',
  'THE',
  'OFF',
  'DAY',
  'ALL',
};

final RegExp _knownIsoWordPattern = RegExp(
  r'(?<![a-z])(EUR|CZK|GBP|CHF|PLN|USD|HUF|SEK|DKK|NOK)(?![a-z])',
  caseSensitive: false,
);

final RegExp _adjacentUpperIsoPattern = RegExp(
  r'(?:\d(?:[.,]\d+)?(?:\s*,-)?\s*([A-Z]{3})(?![A-Za-z])|(?<![A-Za-z])([A-Z]{3})\s*\d)',
);

/// Détecte la devise mentionnée dans une chaîne de prix OSM (« 65 Kč »,
/// « 5.50 EUR », « £4.80 », « 25 RON »…), ou `null` si aucune n'est indiquée.
AppCurrency? detectCurrencyInText(String text) {
  if (text.contains('€')) return AppCurrency.eur;
  if (text.contains('£')) return AppCurrency.gbp;
  if (text.contains('\$')) return AppCurrency.usd;
  if (RegExp(r'(?:kč|(?<![a-z])kc(?![a-z]))', caseSensitive: false)
      .hasMatch(text)) {
    return AppCurrency.czk;
  }
  if (RegExp(r'(?:zł|(?<![a-z])zl(?![a-z]))', caseSensitive: false)
      .hasMatch(text)) {
    return AppCurrency.pln;
  }
  if (RegExp(r'(?<![a-z])ft(?![a-z])', caseSensitive: false).hasMatch(text)) {
    return AppCurrency.huf;
  }

  final knownMatch = _knownIsoWordPattern.firstMatch(text);
  if (knownMatch != null) {
    return AppCurrency.fromCode(knownMatch.group(1));
  }

  final genericMatch = _adjacentUpperIsoPattern.firstMatch(text);
  if (genericMatch != null) {
    final code = genericMatch.group(1) ?? genericMatch.group(2);
    if (code != null && !_nonCurrencyUpperTokens.contains(code)) {
      return AppCurrency.fromCode(code);
    }
  }

  return null;
}

/// Extrait le montant et la devise d'un tag de prix OpenStreetMap.
/// Utilise [fallbackCurrency] lorsqu'aucune devise n'est écrite dans le tag.
({double amount, AppCurrency currency})? parseOsmPrice(
  String text, {
  AppCurrency fallbackCurrency = AppCurrency.eur,
}) {
  final amount = extractFirstNumber(text);
  if (amount == null) return null;
  final currency = detectCurrencyInText(text) ?? fallbackCurrency;
  return (amount: amount, currency: currency);
}

/// Normalise un texte pour une recherche insensible à la casse et aux accents
/// (« L’Étoile Café » → « l'etoile cafe », « U Fleků » → « u fleku »).
String normalizeSearchText(String input) {
  final lower = input.toLowerCase().trim();
  if (lower.isEmpty) return '';
  final buffer = StringBuffer();
  for (final codeUnit in lower.codeUnits) {
    buffer.write(_foldSearchChar(codeUnit));
  }
  return buffer.toString();
}

String _foldSearchChar(int codeUnit) => switch (codeUnit) {
      0x00E0 ||
      0x00E1 ||
      0x00E2 ||
      0x00E3 ||
      0x00E4 ||
      0x00E5 ||
      0x0101 =>
        'a',
      0x00E6 => 'ae',
      0x00E7 || 0x010D => 'c',
      0x010F => 'd',
      0x00E8 || 0x00E9 || 0x00EA || 0x00EB || 0x0113 || 0x011B => 'e',
      0x0123 => 'g',
      0x00EC || 0x00ED || 0x00EE || 0x00EF || 0x012B => 'i',
      0x0137 => 'k',
      0x013C => 'l',
      0x00F1 || 0x0146 || 0x0148 => 'n',
      0x00F2 || 0x00F3 || 0x00F4 || 0x00F5 || 0x00F6 => 'o',
      0x0153 => 'oe',
      0x0159 => 'r',
      0x0161 => 's',
      0x0165 => 't',
      0x00F9 || 0x00FA || 0x00FB || 0x00FC || 0x016B || 0x016F => 'u',
      0x00FD || 0x00FF => 'y',
      0x017E => 'z',
      0x2018 || 0x2019 => "'",
      _ => String.fromCharCode(codeUnit),
    };
