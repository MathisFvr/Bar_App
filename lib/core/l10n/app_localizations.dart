import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/bars/data/osm_tag_parser.dart';
import '../../features/bars/domain/bar.dart';
import '../../features/compass/compass_math.dart' as compass_math;
import '../../features/location/location_service.dart';
import '../../features/prices/data/exchange_rate_service.dart';
import '../../features/prices/domain/currency.dart';
import '../../features/prices/domain/price_highlight.dart';
import '../../features/prices/domain/user_price.dart';
import '../config/app_config.dart';
import '../utils/formatters.dart' as formatters;

/// Langues prises en charge par l'application.
enum AppLanguage {
  fr('fr', 'Français'),
  en('en', 'English');

  const AppLanguage(this.code, this.nativeName);

  /// Code ISO 639-1 persisté dans le stockage local.
  final String code;

  /// Nom natif de la langue (affiché tel quel dans le sélecteur).
  final String nativeName;

  Locale get locale => Locale(code);

  static AppLanguage fromCode(String? code) {
    final normalized = code?.trim().toLowerCase();
    for (final language in values) {
      if (language.code == normalized) return language;
    }
    return AppLanguage.fr;
  }
}

/// Traductions et formatage localisé de l'application (Français / Anglais).
class AppLocalizations {
  const AppLocalizations(this.language);

  final AppLanguage language;

  bool get isEnglish => language == AppLanguage.en;

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static const List<Locale> supportedLocales = [
    Locale('fr'),
    Locale('en'),
  ];

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      const AppLocalizations(AppLanguage.fr);

  String _t(String fr, String en) => switch (language) {
        AppLanguage.fr => fr,
        AppLanguage.en => en,
      };

  // --- Formatage ---

  String get _decimalSeparator => isEnglish ? '.' : ',';

  String formatDistance(double meters) =>
      formatters.formatDistance(meters, decimalSeparator: _decimalSeparator);

  String formatCompassDistance(double meters) =>
      compass_math.formatCompassDistance(
        meters,
        decimalSeparator: _decimalSeparator,
      );

  String formatRadius(int meters) =>
      formatters.formatRadius(meters, decimalSeparator: _decimalSeparator);

  String formatPrice(
    double amount,
    AppCurrency currency, {
    bool approximate = false,
  }) {
    final formatted = formatters.formatPrice(
      amount,
      currency: currency,
      decimalSeparator: _decimalSeparator,
      preferPrefixSymbol: isEnglish,
    );
    return approximate ? '≈ $formatted' : formatted;
  }

  String formatEuro(double amount) => formatPrice(amount, AppCurrency.eur);

  /// Formate un prix selon la préférence d'affichage (`null` = devise d'origine
  /// du bar, sinon conversion indicative dans [preferredCurrency]).
  String formatDisplayPrice(
    double amount,
    AppCurrency sourceCurrency, {
    AppCurrency? preferredCurrency,
    ExchangeRateStore? exchangeRates,
  }) {
    final converted = formatConvertedEstimate(
      amount,
      sourceCurrency,
      preferredCurrency: preferredCurrency,
      exchangeRates: exchangeRates,
    );
    return converted ?? formatPrice(amount, sourceCurrency);
  }

  /// Renvoie l'équivalent converti (ex. « ≈ 2,60 € ») uniquement si
  /// [preferredCurrency] est défini, différent de [sourceCurrency], et qu'un
  /// taux de change est disponible.
  String? formatConvertedEstimate(
    double amount,
    AppCurrency sourceCurrency, {
    AppCurrency? preferredCurrency,
    ExchangeRateStore? exchangeRates,
  }) {
    if (preferredCurrency == null ||
        preferredCurrency.code == sourceCurrency.code) {
      return null;
    }
    final converted = exchangeRates?.convert(
          amount,
          from: sourceCurrency.code,
          to: preferredCurrency.code,
        ) ??
        sourceCurrency.approxConvertTo(amount, preferredCurrency);
    if (converted == null) return null;
    return formatPrice(converted, preferredCurrency, approximate: true);
  }

  String currencyName(AppCurrency currency) => switch (currency.code) {
        'EUR' => 'Euro',
        'CZK' => _t('Couronne tchèque', 'Czech koruna'),
        'GBP' => _t('Livre sterling', 'British pound'),
        'CHF' => _t('Franc suisse', 'Swiss franc'),
        'PLN' => _t('Złoty polonais', 'Polish złoty'),
        'USD' => _t('Dollar américain', 'US dollar'),
        'HUF' => _t('Forint hongrois', 'Hungarian forint'),
        'SEK' => _t('Couronne suédoise', 'Swedish krona'),
        'DKK' => _t('Couronne danoise', 'Danish krone'),
        'NOK' => _t('Couronne norvégienne', 'Norwegian krone'),
        _ => currency.code,
      };

  String currencyChipLabel(AppCurrency currency) =>
      currency.symbol == currency.code
          ? currency.code
          : '${currency.code} (${currency.symbol})';

  String formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year}';
  }

  String barDisplayName(Bar bar) => bar.name == OsmTagParser.unnamedBar
      ? _t('Bar sans nom', 'Unnamed bar')
      : bar.name;

  String categoryLabel(BarCategory category) => switch (category) {
        BarCategory.bar => 'Bar',
        BarCategory.pub => 'Pub',
        BarCategory.biergarten => _t('Biergarten', 'Beer garden'),
      };

  String drinkLabel(DrinkType drink) => switch (drink) {
        DrinkType.pint => _t('Pinte', 'Pint'),
        DrinkType.halfPint => _t('Demi', 'Half pint'),
        DrinkType.bottledBeer => _t('Bière bouteille', 'Bottled beer'),
        DrinkType.wine => _t('Verre de vin', 'Glass of wine'),
        DrinkType.cocktail => 'Cocktail',
        DrinkType.softDrink => _t('Soft', 'Soft drink'),
        DrinkType.coffee => _t('Café', 'Coffee'),
        DrinkType.other => _t('Autre', 'Other'),
      };

  static const Map<String, String> _osmLabelToEnglish = {
    'bière': 'beer',
    'pinte': 'pint',
    'demi': 'half pint',
    'pression': 'draught',
    'bouteille': 'bottle',
    'vin': 'wine',
    'verre': 'glass',
    'cocktail': 'cocktail',
    'café': 'coffee',
    'thé': 'tea',
    'soft': 'soft drink',
    'boisson': 'drink',
    'boissons': 'drinks',
    'eau': 'water',
    'cidre': 'cider',
    'alcool': 'spirits',
    'fort': '',
    'entrée': 'entry',
    'tarif': 'fee',
    'prix': 'price',
  };

  /// Traduit un libellé de prix OSM issu de [OsmTagParser] dans la langue active.
  String osmPriceLabel(String rawLabel) {
    if (!isEnglish) return rawLabel;
    final trimmed = rawLabel.trim();
    if (trimmed.isEmpty) return 'Price';
    if (trimmed.toLowerCase() == 'alcool fort') return 'Spirits';

    final words = trimmed.split(RegExp(r'\s+'));
    final translated = <String>[];
    for (final word in words) {
      final mapped = _osmLabelToEnglish[word.toLowerCase()];
      if (mapped == null) {
        translated.add(word);
      } else if (mapped.isNotEmpty) {
        translated.add(mapped);
      }
    }
    if (translated.isEmpty) return trimmed;
    final joined = translated.join(' ');
    return joined[0].toUpperCase() + joined.substring(1);
  }

  String formatPriceHighlight(
    PriceHighlight highlight, {
    AppCurrency? preferredCurrency,
    ExchangeRateStore? exchangeRates,
  }) {
    final String label;
    if (highlight.drink != null) {
      final base = drinkLabel(highlight.drink!);
      label = highlight.isHappyHour ? '$base (HH)' : base;
    } else {
      label = osmPriceLabel(highlight.label);
    }
    final priceText = formatDisplayPrice(
      highlight.amount,
      highlight.currency,
      preferredCurrency: preferredCurrency,
      exchangeRates: exchangeRates,
    );
    return '$label $priceText';
  }

  // --- Navigation & général ---

  String get supportedCountries => _t(
        'France, Irlande, République tchèque et Lettonie',
        'France, Ireland, the Czech Republic and Latvia',
      );

  String get homeTitle => _t('Bars à proximité', 'Nearby bars');
  String get settingsTitle => _t('Paramètres', 'Settings');

  String get tabList => _t('Liste', 'List');
  String get tabMap => _t('Carte', 'Map');
  String get tabCompass => _t('Boussole', 'Compass');
  String get tabSettings => _t('Paramètres', 'Settings');

  String get locateMeTooltip => _t('Me localiser', 'Locate me');
  String get refreshTooltip => _t('Actualiser', 'Refresh');
  String get aboutTooltip => _t('À propos', 'About');

  String get searchHint => _t(
        'Rechercher un bar dans le secteur…',
        'Search for a bar in this area…',
      );
  String get clearSearch => _t('Effacer la recherche', 'Clear search');

  String get retry => _t('Réessayer', 'Retry');
  String get close => _t('Fermer', 'Close');
  String get cancel => _t('Annuler', 'Cancel');
  String get save => _t('Enregistrer', 'Save');
  String get delete => _t('Supprimer', 'Delete');

  // --- Bannières d'état & localisation ---

  String get locatingInProgress => _t('Localisation en cours…', 'Locating…');
  String get pickOnMap => _t('Choisir sur la carte', 'Pick on map');
  String get enable => _t('Activer', 'Enable');
  String get deviceSettings => _t('Réglages', 'Settings');
  String get refiningResults => _t(
        'Premiers résultats affichés, recherche complète en cours…',
        'Initial results shown, full search in progress…',
      );
  String get degradedListWarning => _t(
        'Serveur principal saturé : liste peut-être incomplète.',
        'Primary server busy: list may be incomplete.',
      );
  String get degradedClosestWarning => _t(
        'Serveur principal saturé : un bar plus proche pourrait exister.',
        'Primary server busy: a closer bar may exist.',
      );

  String locationIssueMessage(LocationIssue issue) => switch (issue) {
        LocationIssue.serviceDisabled => _t(
            'La localisation du téléphone est désactivée.',
            'Device location is turned off.',
          ),
        LocationIssue.permissionDenied => _t(
            'L\'accès à la position a été refusé. Il est nécessaire pour '
                'trouver les bars autour de vous.',
            'Location access was denied. It is required to find bars near you.',
          ),
        LocationIssue.permissionDeniedForever => _t(
            'L\'accès à la position est bloqué. Autorisez-le dans les réglages '
                'de l\'application.',
            'Location access is blocked. Allow it in the app settings.',
          ),
        LocationIssue.unavailable => _t(
            'Position introuvable pour le moment (signal GPS faible ?).',
            'Unable to determine your location right now (weak GPS signal?).',
          ),
      };

  // --- Boîte de dialogue À propos ---

  String get aboutPricesShared => _t(
        'Prix : partagés par la communauté (Firebase) et complétés par '
            'OpenStreetMap lorsqu\'ils sont renseignés.',
        'Prices: shared by the community (Firebase) and supplemented by '
            'OpenStreetMap when available.',
      );

  String get aboutPricesLocal => _t(
        'Prix : affichés lorsqu\'ils sont renseignés dans OpenStreetMap, '
            'ou lorsque vous les avez notés vous-même (enregistrés uniquement '
            'sur votre téléphone).',
        'Prices: shown when available in OpenStreetMap, or when you record '
            'them yourself (stored only on your device).',
      );

  String get customFirebaseProject => _t('personnalisée', 'custom');

  String aboutFirebaseActive(String project) => _t(
        'Synchronisation Firebase : active ($project)',
        'Firebase sync: active ($project)',
      );

  String aboutPendingSync(int count) => _t(
        'En attente de partage : $count',
        'Pending upload: $count',
      );

  String aboutLastSyncError(String error) => _t(
        'Dernière erreur de synchro : $error',
        'Last sync error: $error',
      );

  String aboutBody({
    required bool isSharedEnabled,
    required String statusBlock,
  }) {
    final pricesDescription =
        isSharedEnabled ? aboutPricesShared : aboutPricesLocal;
    return _t(
      'Trouve les bars, pubs et biergartens les plus proches '
          '($supportedCountries).\n\n'
          'Données : © contributeurs OpenStreetMap (licence ODbL).\n\n'
          '$pricesDescription$statusBlock',
      'Find the nearest bars, pubs and beer gardens '
          '($supportedCountries).\n\n'
          'Data: © OpenStreetMap contributors (ODbL license).\n\n'
          '$pricesDescription$statusBlock',
    );
  }

  String get syncAction => _t('Synchroniser', 'Sync');
  String get osmLicense => _t('Licence OSM', 'OSM License');

  // --- Vue Liste ---

  String get searchingNearbyBars => _t(
        'Recherche des bars à proximité…',
        'Searching for nearby bars…',
      );

  String get barsFetchError => _t(
        'Impossible de récupérer les bars pour le moment. Vérifiez votre '
            'connexion internet puis réessayez.',
        'Unable to load bars right now. Check your internet connection '
            'and try again.',
      );

  String get closestSearchError => _t(
        'Impossible de rechercher le bar le plus proche pour le moment.',
        'Unable to search for the closest bar right now.',
      );

  String get closestBarTitle => _t('Le bar le plus proche', 'Closest bar');

  String outsideZoneBadge(int radiusMeters) => _t(
        'Hors zone (${formatRadius(radiusMeters)})',
        'Outside area (${formatRadius(radiusMeters)})',
      );

  String get noBarsFoundInCountries => _t(
        'Aucun bar trouvé en $supportedCountries autour de ce point.',
        'No bars found in $supportedCountries around this location.',
      );

  String happyHourLine(String hours) =>
      _t('Happy hour : $hours', 'Happy hour: $hours');

  String beyondRadiusLabel(int radiusMeters) => _t(
        'Au-delà du rayon de ${formatRadius(radiusMeters)}',
        'Beyond ${formatRadius(radiusMeters)} radius',
      );

  String get shortestDistanceLabel =>
      _t('Distance la plus courte', 'Shortest distance');

  String get guideAction => _t('Guider', 'Guide');
  String get directionsAction => _t('Itinéraire', 'Directions');

  String get cannotOpenDirections => _t(
        'Impossible d\'ouvrir l\'itinéraire.',
        'Unable to open directions.',
      );

  String searchingClosestOutsideZone(
    int radiusMeters,
    int? probedRadiusMeters,
  ) {
    final scope = switch (probedRadiusMeters) {
      null => '',
      final r when r >= AppConfig.globalFallbackRadiusMeters =>
        _t(' en $supportedCountries', ' in $supportedCountries'),
      final r =>
        _t(' (jusqu\'à ${formatRadius(r)})', ' (up to ${formatRadius(r)})'),
    };
    return _t(
      'Aucun bar dans ${formatRadius(radiusMeters)}. '
          'Recherche du bar le plus proche$scope…',
      'No bars within ${formatRadius(radiusMeters)}. '
          'Searching for the closest bar$scope…',
    );
  }

  String get searchResultsTitle =>
      _t('Résultats dans le secteur', 'Results in this area');

  String searchResultsSubtitle({
    required int displayed,
    required int total,
    required int radiusMeters,
  }) {
    final radius = formatRadius(radiusMeters);
    if (displayed == 0) {
      return _t('Aucun résultat · $radius', 'No results · $radius');
    }
    if (total > displayed) {
      return _t(
        '$displayed affichés sur $total résultats · $radius',
        'Showing $displayed of $total results · $radius',
      );
    }
    final count = displayed == 1
        ? _t('1 résultat', '1 result')
        : _t('$displayed résultats', '$displayed results');
    return '$count · $radius';
  }

  String get sortDistance => _t('Distance', 'Distance');
  String get sortPrice => _t('Prix', 'Price');

  String noSearchResultsFor(String query, int radiusMeters) => _t(
        'Aucun bar trouvé pour « $query » dans un rayon de ${formatRadius(radiusMeters)}.',
        'No bars found for "$query" within ${formatRadius(radiusMeters)}.',
      );

  String expandRadiusTo(int radiusMeters) => _t(
        'Élargir à ${formatRadius(radiusMeters)}',
        'Expand to ${formatRadius(radiusMeters)}',
      );

  String get otherBarsNearYou =>
      _t('Autres bars autour de vous', 'Other bars near you');

  String get otherBarsInArea =>
      _t('Autres bars dans la zone', 'Other bars in this area');

  String zoneBarsSubtitle({
    required int displayed,
    required int total,
    required int radiusMeters,
  }) {
    final radius = formatRadius(radiusMeters);
    if (displayed == 0) {
      return _t('Rayon de $radius', '$radius radius');
    }
    if (total > displayed) {
      return _t(
        '$displayed affichés sur $total · $radius',
        'Showing $displayed of $total · $radius',
      );
    }
    final count = displayed == 1
        ? _t('1 autre bar', '1 other bar')
        : _t('$displayed autres bars', '$displayed other bars');
    return '$count · $radius';
  }

  String noOtherBarsInRadius(int radiusMeters) => _t(
        'Aucun autre bar dans un rayon de ${formatRadius(radiusMeters)}.',
        'No other bars within ${formatRadius(radiusMeters)}.',
      );

  String noBarsInRadius(int radiusMeters) => _t(
        'Aucun bar dans un rayon de ${formatRadius(radiusMeters)}.',
        'No bars within ${formatRadius(radiusMeters)}.',
      );

  String get coverageLabel =>
      _t('Couverture : $supportedCountries.', 'Coverage: $supportedCountries.');

  String get whereToSearchTitle =>
      _t('Où souhaitez-vous chercher ?', 'Where would you like to search?');

  String get whereToSearchSubtitle => _t(
        'Activez la localisation ou sélectionnez un lieu en $supportedCountries.',
        'Enable location or pick a place in $supportedCountries.',
      );

  String get locateMeAction => _t('Me localiser', 'Locate me');
  String get mapAction => _t('Carte', 'Map');

  // --- Vue Carte ---

  String get searchThisArea =>
      _t('Chercher dans cette zone', 'Search this area');

  String noBarsForQuery(String query) =>
      _t('Aucun bar pour « $query »', 'No bars for "$query"');

  String get searchingClosestShort => _t(
        'Recherche du bar le plus proche…',
        'Searching for the closest bar…',
      );

  String get closestBarOutsideZoneMap => _t(
        'Bar le plus proche (hors zone)',
        'Closest bar (outside area)',
      );

  String get showOnMapTooltip => _t('Voir sur la carte', 'Show on map');

  // --- Fiche bar & ajout de prix ---

  String get pricesSectionTitle => _t('Prix', 'Prices');
  String get addPriceAction => _t('Noter un prix', 'Add a price');

  String get noPricesSharedDescription => _t(
        'Aucun prix disponible pour ce bar pour le moment. '
            'Vous pouvez noter un prix constaté sur place : il '
            'sera partagé avec les autres utilisateurs.',
        'No prices available for this bar yet. '
            'You can record a price you saw here: it '
            'will be shared with other users.',
      );

  String get noPricesLocalDescription => _t(
        'Aucun prix disponible pour ce bar pour le moment. '
            'Vous pouvez noter un prix constaté sur place : il '
            'sera enregistré sur votre téléphone.',
        'No prices available for this bar yet. '
            'You can record a price you saw here: it '
            'will be saved on your device.',
      );

  String get osmSourceSubtitle =>
      _t('Source : OpenStreetMap', 'Source: OpenStreetMap');

  String drinkHappyHourTitle(DrinkType drink) =>
      '${drinkLabel(drink)} · Happy hour';

  String get retryUploadTooltip => _t('Réessayer le partage', 'Retry upload');

  String get informationSectionTitle => _t('Informations', 'Information');
  String get addressLabel => _t('Adresse', 'Address');
  String get openingHoursLabel => _t('Horaires', 'Opening hours');
  String get happyHoursLabel => 'Happy hours';
  String get phoneLabel => _t('Téléphone', 'Phone');
  String get websiteLabel => _t('Site web', 'Website');
  String get menuLabel => _t('Carte / Menu', 'Menu');

  String get noAdditionalOsmInfo => _t(
        'Aucune information complémentaire renseignée sur OpenStreetMap.',
        'No additional information listed on OpenStreetMap.',
      );

  String get viewOrEditOnOsm => _t(
        'Voir ou compléter sur OpenStreetMap',
        'View or edit on OpenStreetMap',
      );

  String get priceSavedLocallyOffline => _t(
        'Prix enregistré localement. Il sera partagé dès le retour de la connexion.',
        'Price saved locally. It will be shared once you are back online.',
      );

  String pricePendingUploadWithDetail(String detail) => _t(
        'En attente de partage ($detail)',
        'Pending upload ($detail)',
      );

  String get priceSharedWithCommunity => _t(
        'Prix partagé avec la communauté.',
        'Price shared with the community.',
      );

  String get pricesSharedWithCommunity => _t(
        'Prix partagés avec la communauté.',
        'Prices shared with the community.',
      );

  String uploadStillPending(String? detail) {
    final reason = detail ?? _t('réseau indisponible', 'network unavailable');
    return _t(
      'Partage toujours en attente ($reason)',
      'Upload still pending ($reason)',
    );
  }

  String priceSubtitlePending(DateTime date) => _t(
        'Noté le ${formatDate(date)} · En attente de partage',
        'Recorded on ${formatDate(date)} · Pending upload',
      );

  String priceSubtitleSharedByYou(DateTime date) => _t(
        'Noté par vous le ${formatDate(date)} · Partagé',
        'Recorded by you on ${formatDate(date)} · Shared',
      );

  String priceSubtitleSharedByCommunity(DateTime date) => _t(
        'Partagé par la communauté le ${formatDate(date)}',
        'Shared by the community on ${formatDate(date)}',
      );

  String priceSubtitleLocal(DateTime date) => _t(
        'Noté le ${formatDate(date)} (sur cet appareil)',
        'Recorded on ${formatDate(date)} (on this device)',
      );

  String get callAction => _t('Appeler', 'Call');
  String get menuQuickAction => _t('Carte', 'Menu');
  String get websiteQuickAction => _t('Site', 'Website');

  String get invalidPriceError => invalidPriceForCurrencyError(AppCurrency.eur);

  String invalidPriceForCurrencyError(AppCurrency currency) {
    final example = priceInputHintFor(currency);
    return _t(
      'Indiquez un prix valide en ${currency.code} (ex. $example).',
      'Enter a valid price in ${currency.code} (e.g. $example).',
    );
  }

  String get currencyLabel => _t('Devise', 'Currency');
  String get happyHourPriceChip => _t('Tarif Happy hour', 'Happy hour price');
  String get priceInEurosLabel => priceInCurrencyLabel(AppCurrency.eur);
  String priceInCurrencyLabel(AppCurrency currency) => _t(
        'Prix (${currency.code})',
        'Price (${currency.code})',
      );
  String get priceInputHint => priceInputHintFor(AppCurrency.eur);
  String priceInputHintFor(AppCurrency currency) =>
      isEnglish ? currency.exampleInputEn : currency.exampleInputFr;

  String get priceWillBeSharedNote => _t(
        'Ce prix sera partagé avec les autres utilisateurs.',
        'This price will be shared with other users.',
      );

  String get priceSavedLocallyNote => _t(
        'Enregistré uniquement sur cet appareil.',
        'Saved only on this device.',
      );

  String get cannotOpenLink =>
      _t('Impossible d\'ouvrir ce lien.', 'Unable to open this link.');

  // --- Vue Boussole ---

  List<String> get compassRoseLabels => isEnglish
      ? const ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW']
      : const ['N', 'NE', 'E', 'SE', 'S', 'SO', 'O', 'NO'];

  String cardinalDirectionLabel(double bearingDeg) {
    final labels = isEnglish
        ? const [
            'North',
            'Northeast',
            'East',
            'Southeast',
            'South',
            'Southwest',
            'West',
            'Northwest',
          ]
        : const [
            'Nord',
            'Nord-Est',
            'Est',
            'Sud-Est',
            'Sud',
            'Sud-Ouest',
            'Ouest',
            'Nord-Ouest',
          ];
    return labels[compass_math.cardinalDirectionIndex(bearingDeg)];
  }

  String relativeDirectionHint(double relativeDegrees) =>
      switch (compass_math.relativeDirection(relativeDegrees)) {
        compass_math.RelativeDirection.straightAhead =>
          _t('Tout droit', 'Straight ahead'),
        compass_math.RelativeDirection.slightlyRight =>
          _t('Légèrement à droite', 'Slightly right'),
        compass_math.RelativeDirection.right => _t('À droite', 'Turn right'),
        compass_math.RelativeDirection.slightlyLeft =>
          _t('Légèrement à gauche', 'Slightly left'),
        compass_math.RelativeDirection.left => _t('À gauche', 'Turn left'),
        compass_math.RelativeDirection.behind =>
          _t('Derrière vous', 'Behind you'),
      };

  String compassArrivedTitle(int arrivalMeters) => _t(
        'Vous y êtes ! (< $arrivalMeters m)',
        'You\'re here! (< $arrivalMeters m)',
      );

  String get compassArrivedSubtitle => _t(
        'La boussole s\'affole : le bar est juste là !',
        'The compass is spinning wild: the bar is right here!',
      );

  String get compassBearingFromAreaChip => _t(
        'Cap depuis la zone recherchée · Me localiser',
        'Bearing from searched area · Locate me',
      );

  String get locatingAndSearching => _t(
        'Localisation et recherche en cours…',
        'Locating and searching…',
      );

  String get noCompassTargetTitle => _t(
        'Aucun bar ciblé pour la boussole',
        'No target bar for the compass',
      );

  String get noCompassTargetSubtitle => _t(
        'Activez votre position GPS ou sélectionnez un lieu sur la carte '
            'pour pointer vers le bar le plus proche.',
        'Enable GPS location or pick a spot on the map '
            'to point toward the closest bar.',
      );

  String get compassSensorUnavailableNorthUp => _t(
        'Capteur boussole indisponible · Nord en haut',
        'Compass sensor unavailable · North up',
      );

  String compassHeadingNorthUp(double bearingDeg) => _t(
        'Direction ${cardinalDirectionLabel(bearingDeg)} · Nord en haut',
        'Heading ${cardinalDirectionLabel(bearingDeg)} · North up',
      );

  String closestBarOutsideZoneCompass(int radiusMeters) => _t(
        'Bar le plus proche (hors zone ${formatRadius(radiusMeters)})',
        'Closest bar (outside ${formatRadius(radiusMeters)} area)',
      );

  String get closestBarLabel => _t('Bar le plus proche', 'Closest bar');

  // --- Vue Paramètres ---

  String get appearanceSectionTitle => _t('Apparence', 'Appearance');
  String get themeTitle => _t('Thème', 'Theme');

  String themeModeLabel(ThemeMode mode) => switch (mode) {
        ThemeMode.light => _t('Clair', 'Light'),
        ThemeMode.dark => _t('Foncé', 'Dark'),
        ThemeMode.system => _t('Système', 'System'),
      };

  String themeModeDescription(ThemeMode mode) => switch (mode) {
        ThemeMode.light => _t('Mode clair activé', 'Light mode active'),
        ThemeMode.dark => _t('Mode foncé activé', 'Dark mode active'),
        ThemeMode.system =>
          _t('Suit le thème de l\'appareil', 'Follows device theme'),
      };

  String get languageSectionTitle => _t('Langue', 'Language');
  String get languageDescription => _t(
        'Choisissez la langue de l\'application',
        'Choose the application language',
      );

  String languageLocalizedName(AppLanguage lang) => switch (lang) {
        AppLanguage.fr => _t('Français', 'French'),
        AppLanguage.en => _t('Anglais', 'English'),
      };

  String get currencySectionTitle => _t('Devise', 'Currency');
  String get currencyTitle =>
      _t('Devise d\'affichage', 'Display currency');

  String get localCurrencyChipLabel => _t('Locale', 'Local');

  String currencyModeDescription(AppCurrency? preferredCurrency) {
    if (preferredCurrency == null) {
      return _t(
        'Devise locale de chaque pays (EUR, CZK…)',
        'Local currency of each country (EUR, CZK…)',
      );
    }
    return _t(
      'Converti en ${currencyName(preferredCurrency)} (${preferredCurrency.code})',
      'Converted to ${currencyName(preferredCurrency)} (${preferredCurrency.code})',
    );
  }

  String get convertedCurrencyNote => _t(
        'Conversion indicative basée sur les taux de change BCE.',
        'Indicative conversion based on ECB exchange rates.',
      );

  String get applicationSectionTitle => _t('Application', 'Application');
  String get aboutTileTitle => _t('À propos de ${AppConfig.appName}', 'About ${AppConfig.appName}');
  String get aboutTileSubtitle => _t(
        'Sources OpenStreetMap et synchronisation des prix',
        'OpenStreetMap sources and price sync',
      );
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'fr' || locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) => SynchronousFuture(
        AppLocalizations(AppLanguage.fromCode(locale.languageCode)),
      );

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
