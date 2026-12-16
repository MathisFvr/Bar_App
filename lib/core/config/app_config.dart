import 'package:latlong2/latlong.dart';

/// Configuration centrale de l'application.
///
/// Tout ce qui est susceptible d'évoluer (pays couverts, serveurs, rayons…)
/// est regroupé ici pour pouvoir être modifié sans toucher au reste du code.
abstract final class AppConfig {
  static const String appName = 'Bar App';

  /// Identifiant Android de l'application (doit correspondre à
  /// `applicationId` dans `android/app/build.gradle.kts`).
  static const String packageName = 'com.mathisfvr.bar_app';

  /// User-Agent envoyé aux services OpenStreetMap (exigé par leurs
  /// conditions d'utilisation).
  static const String userAgent =
      'BarApp/1.0 (+https://github.com/MathisFvr/Bar_App)';

  /// Pays couverts (codes ISO 3166-1 alpha-2). Ajouter un code ici suffit
  /// pour étendre l'application à un nouveau pays.
  static const List<String> supportedCountryCodes = ['FR', 'IE', 'CZ', 'LV'];

  /// Libellé lisible des pays couverts, affiché à l'utilisateur.
  static const String supportedCountriesLabel =
      'France, Irlande, République tchèque et Lettonie';

  /// Serveurs Overpass interrogés dans l'ordre (repli automatique si l'un
  /// d'eux est saturé ou indisponible).
  static const List<String> overpassEndpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
    'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
  ];

  /// Service de recherche rapide (utilisé en parallèle d'Overpass).
  static const String nominatimSearchUrl =
      'https://nominatim.openstreetmap.org/search';

  /// Fond de carte.
  static const String tileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Rayons de recherche proposés (en mètres).
  static const List<int> radiusOptionsMeters = [500, 1000, 2000, 5000, 10000];
  static const int defaultRadiusMeters = 1000;

  /// Rayons progressifs (en mètres) explorés automatiquement pour trouver le
  /// bar le plus proche lorsqu'aucun bar n'est présent dans la zone choisie.
  static const List<int> closestBarSearchRadiiMeters = [
    2000,
    10000,
    50000,
    250000,
    1000000,
  ];

  /// Rayon maximal utilisé en dernier recours via la source rapide si aucun
  /// bar n'a été trouvé dans les rayons progressifs (couvre toute la planète).
  static const int globalFallbackRadiusMeters = 20020000;

  /// Nombre maximum de bars affichés (les plus proches sont conservés).
  static const int maxDisplayedBars = 300;

  /// Position utilisée tant que la localisation n'est pas disponible.
  static const LatLng defaultCenter = LatLng(48.8566, 2.3522); // Paris

  /// Distance (en mètres) à partir de laquelle la boussole commence à s'agiter
  /// légèrement avant de monter en intensité par paliers jusqu'à l'arrivée.
  static const double compassAgitationStartMeters = 50.0;

  /// Pas de distance (en mètres) entre chaque palier d'agitation de la boussole
  /// (50 m → 40 m → 30 m → 20 m → < 10 m).
  static const double compassAgitationStepMeters = 10.0;

  /// Distance (en mètres) en dessous de laquelle la boussole s'affole
  /// complètement façon Sea of Thieves pour signaler que le bar est juste là.
  static const double compassArrivalRadiusMeters = 10.0;

  /// Durée de conservation du cache des bars (mémoire + stockage local).
  static const Duration searchCacheTtl = Duration(hours: 24);

  /// Durée de conservation en mémoire des prix partagés synchronisés par bar.
  static const Duration sharedPricesCacheTtl = Duration(minutes: 5);

  /// API publique des taux de change BCE (sans clé API, repli hors-ligne inclus).
  static const String exchangeRatesUrl =
      'https://api.frankfurter.dev/v1/latest?base=EUR';

  /// Durée de conservation locale des taux de change.
  static const Duration exchangeRatesCacheTtl = Duration(hours: 24);

  /// Nom par défaut de la base Cloud Firestore.
  static const String defaultFirebaseDatabaseId = '(default)';

  static const String _rawFirebaseProjectId =
      String.fromEnvironment('FIREBASE_PROJECT_ID');

  static const String _rawFirebaseApiKey =
      String.fromEnvironment('FIREBASE_API_KEY');

  static const String _rawFirebaseDatabaseId = String.fromEnvironment(
    'FIREBASE_DATABASE_ID',
    defaultValue: defaultFirebaseDatabaseId,
  );

  /// Identifiant du projet Firebase pour les prix partagés (passé à la
  /// compilation via `--dart-define=FIREBASE_PROJECT_ID=...`).
  /// Vide tant que Firebase n'est pas configuré : l'app reste alors en mode local.
  static String get firebaseProjectId => _rawFirebaseProjectId.trim();

  /// Clé API Web Firebase (passée via `--dart-define=FIREBASE_API_KEY=...`).
  static String get firebaseApiKey => _rawFirebaseApiKey.trim();

  /// Nom de la base Cloud Firestore (`(default)` par défaut).
  static String get firebaseDatabaseId {
    final trimmed = _rawFirebaseDatabaseId.trim();
    return trimmed.isEmpty ? defaultFirebaseDatabaseId : trimmed;
  }

  /// `true` si la synchronisation Firebase des prix partagés est configurée.
  static bool get isFirebaseConfigured =>
      firebaseProjectId.isNotEmpty && firebaseApiKey.isNotEmpty;
}
