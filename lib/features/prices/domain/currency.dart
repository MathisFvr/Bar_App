import 'package:latlong2/latlong.dart';

/// Devise monétaire (ISO 4217) prise en charge pour l'affichage, la saisie
/// et la comparaison des prix.
class AppCurrency {
  const AppCurrency({
    required this.code,
    required this.symbol,
    this.symbolBeforeInEnglish = false,
    this.alwaysShowDecimals = true,
    this.defaultUnitsPerEur,
    this.maxPriceAmount = 100000,
    this.exampleInputFr = '10',
    this.exampleInputEn = '10',
  });

  /// Code ISO 4217 sur 3 lettres majuscules (`EUR`, `CZK`, `GBP`…).
  final String code;

  /// Symbole ou libellé court affiché (`€`, `Kč`, `£`, `CHF`…).
  final String symbol;

  /// En anglais, place le symbole avant le montant sans espace (`€6.50`, `£5.50`).
  final bool symbolBeforeInEnglish;

  /// Affiche toujours 2 décimales (ex. `6,00 €`) même pour les montants entiers.
  /// Faux pour les devises où les prix entiers sont usuels (ex. `65 Kč`).
  final bool alwaysShowDecimals;

  /// Taux indicatif par défaut : combien d'unités de cette devise valent 1 EUR.
  /// `null` pour une devise ISO inconnue.
  final double? defaultUnitsPerEur;

  /// Plafond raisonnable pour la saisie d'un prix dans cette devise.
  final double maxPriceAmount;

  final String exampleInputFr;
  final String exampleInputEn;

  static const String defaultCode = 'EUR';

  static const AppCurrency eur = AppCurrency(
    code: 'EUR',
    symbol: '€',
    symbolBeforeInEnglish: true,
    alwaysShowDecimals: true,
    defaultUnitsPerEur: 1.0,
    maxPriceAmount: 500,
    exampleInputFr: '6,50',
    exampleInputEn: '6.50',
  );

  static const AppCurrency czk = AppCurrency(
    code: 'CZK',
    symbol: 'Kč',
    symbolBeforeInEnglish: false,
    alwaysShowDecimals: false,
    defaultUnitsPerEur: 25.0,
    maxPriceAmount: 15000,
    exampleInputFr: '65',
    exampleInputEn: '65',
  );

  static const AppCurrency gbp = AppCurrency(
    code: 'GBP',
    symbol: '£',
    symbolBeforeInEnglish: true,
    alwaysShowDecimals: true,
    defaultUnitsPerEur: 0.85,
    maxPriceAmount: 500,
    exampleInputFr: '5,50',
    exampleInputEn: '5.50',
  );

  static const AppCurrency chf = AppCurrency(
    code: 'CHF',
    symbol: 'CHF',
    symbolBeforeInEnglish: false,
    alwaysShowDecimals: true,
    defaultUnitsPerEur: 0.94,
    maxPriceAmount: 500,
    exampleInputFr: '8,50',
    exampleInputEn: '8.50',
  );

  static const AppCurrency pln = AppCurrency(
    code: 'PLN',
    symbol: 'zł',
    symbolBeforeInEnglish: false,
    alwaysShowDecimals: false,
    defaultUnitsPerEur: 4.25,
    maxPriceAmount: 2500,
    exampleInputFr: '18',
    exampleInputEn: '18',
  );

  static const AppCurrency usd = AppCurrency(
    code: 'USD',
    symbol: '\$',
    symbolBeforeInEnglish: true,
    alwaysShowDecimals: true,
    defaultUnitsPerEur: 1.08,
    maxPriceAmount: 500,
    exampleInputFr: '7,00',
    exampleInputEn: '7.00',
  );

  static const AppCurrency huf = AppCurrency(
    code: 'HUF',
    symbol: 'Ft',
    symbolBeforeInEnglish: false,
    alwaysShowDecimals: false,
    defaultUnitsPerEur: 400.0,
    maxPriceAmount: 200000,
    exampleInputFr: '1200',
    exampleInputEn: '1200',
  );

  static const AppCurrency sek = AppCurrency(
    code: 'SEK',
    symbol: 'kr',
    symbolBeforeInEnglish: false,
    alwaysShowDecimals: false,
    defaultUnitsPerEur: 11.4,
    maxPriceAmount: 6000,
    exampleInputFr: '75',
    exampleInputEn: '75',
  );

  static const AppCurrency dkk = AppCurrency(
    code: 'DKK',
    symbol: 'kr',
    symbolBeforeInEnglish: false,
    alwaysShowDecimals: false,
    defaultUnitsPerEur: 7.46,
    maxPriceAmount: 4000,
    exampleInputFr: '55',
    exampleInputEn: '55',
  );

  static const AppCurrency nok = AppCurrency(
    code: 'NOK',
    symbol: 'kr',
    symbolBeforeInEnglish: false,
    alwaysShowDecimals: false,
    defaultUnitsPerEur: 11.7,
    maxPriceAmount: 6000,
    exampleInputFr: '95',
    exampleInputEn: '95',
  );

  /// Devises proposées dans les sélecteurs (paramètres et saisie de prix).
  static const List<AppCurrency> selectableCurrencies = [
    eur,
    czk,
    gbp,
    chf,
    pln,
    usd,
  ];

  /// Toutes les devises prédéfinies connues.
  static const List<AppCurrency> knownCurrencies = [
    eur,
    czk,
    gbp,
    chf,
    pln,
    usd,
    huf,
    sek,
    dkk,
    nok,
  ];

  static final Map<String, AppCurrency> _byCode = {
    for (final c in knownCurrencies) c.code: c,
  };

  /// Associe un code pays ISO 3166-1 alpha-2 à sa devise locale.
  static const Map<String, String> countryDefaultCurrencyCodes = {
    'FR': 'EUR',
    'IE': 'EUR',
    'LV': 'EUR',
    'CZ': 'CZK',
    'GB': 'GBP',
    'UK': 'GBP',
    'CH': 'CHF',
    'PL': 'PLN',
    'HU': 'HUF',
    'SE': 'SEK',
    'DK': 'DKK',
    'NO': 'NOK',
    'US': 'USD',
  };

  static final RegExp _isoCodePattern = RegExp(r'^[A-Z]{3}$');

  /// Normalise un code ISO 4217 (`'czk'` → `'CZK'`), ou renvoie `null` s'il
  /// est invalide.
  static String? normalizeCode(String? raw) {
    if (raw == null) return null;
    final upper = raw.trim().toUpperCase();
    return _isoCodePattern.hasMatch(upper) ? upper : null;
  }

  /// Renvoie la devise correspondant à [code] (ou [eur] si invalide/absent).
  /// Les codes ISO 4217 valides non prédéfinis sont pris en charge tels quels.
  static AppCurrency fromCode(String? code) {
    final normalized = normalizeCode(code);
    if (normalized == null) return eur;
    final known = _byCode[normalized];
    if (known != null) return known;
    return AppCurrency(
      code: normalized,
      symbol: normalized,
      alwaysShowDecimals: true,
      maxPriceAmount: 100000,
    );
  }

  /// Devise locale par défaut pour un code pays ISO 3166-1 alpha-2.
  static AppCurrency forCountryCode(String? countryCode) {
    final normalized = countryCode?.trim().toUpperCase();
    if (normalized == null || normalized.isEmpty) return eur;
    return fromCode(countryDefaultCurrencyCodes[normalized]);
  }

  /// Estime le code pays parmi les pays couverts (`FR`, `IE`, `CZ`, `LV`) à
  /// partir des coordonnées GPS lorsque les tags OSM ne précisent pas
  /// `addr:country`.
  static String? inferSupportedCountryCode(LatLng position) {
    final lat = position.latitude;
    final lon = position.longitude;
    // République tchèque : ~48.55..51.06 N, 12.09..18.86 E
    if (lat >= 48.50 && lat <= 51.10 && lon >= 12.05 && lon <= 18.90) {
      return 'CZ';
    }
    // Lettonie : ~55.67..58.09 N, 20.97..28.24 E
    if (lat >= 55.60 && lat <= 58.15 && lon >= 20.90 && lon <= 28.30) {
      return 'LV';
    }
    // Irlande : ~51.35..55.45 N, -10.75..-5.95 W
    if (lat >= 51.35 && lat <= 55.45 && lon >= -10.75 && lon <= -5.95) {
      return 'IE';
    }
    // France métropolitaine : ~41.30..51.15 N, -5.20..9.60 E
    if (lat >= 41.30 && lat <= 51.15 && lon >= -5.20 && lon <= 9.60) {
      return 'FR';
    }
    return null;
  }

  /// Conversion indicative vers l'euro avec les taux par défaut.
  double? approxToEur(double amount) {
    final rate = defaultUnitsPerEur;
    if (rate == null || rate <= 0) return null;
    return amount / rate;
  }

  /// Conversion indicative vers une autre devise avec les taux par défaut.
  double? approxConvertTo(double amount, AppCurrency target) {
    if (code == target.code) return amount;
    final fromRate = defaultUnitsPerEur;
    final toRate = target.defaultUnitsPerEur;
    if (fromRate == null || toRate == null || fromRate <= 0 || toRate <= 0) {
      return null;
    }
    return amount / fromRate * toRate;
  }

  /// Indique si le montant est considéré comme entier (à 0,005 près).
  bool isWholeAmount(double amount) =>
      (amount - amount.roundToDouble()).abs() < 0.005;

  @override
  bool operator ==(Object other) => other is AppCurrency && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => 'AppCurrency($code)';
}
