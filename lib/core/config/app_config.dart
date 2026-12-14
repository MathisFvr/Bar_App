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
  static const List<String> supportedCountryCodes = ['FR', 'IE'];

  /// Libellé lisible des pays couverts, affiché à l'utilisateur.
  static const String supportedCountriesLabel = 'France et Irlande';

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
  static const List<int> radiusOptionsMeters = [500, 1000, 2000, 5000];
  static const int defaultRadiusMeters = 1000;

  /// Nombre maximum de bars affichés (les plus proches sont conservés).
  static const int maxDisplayedBars = 300;

  /// Position utilisée tant que la localisation n'est pas disponible.
  static const LatLng defaultCenter = LatLng(48.8566, 2.3522); // Paris

  /// Durée de conservation en mémoire des résultats d'une recherche.
  static const Duration searchCacheTtl = Duration(minutes: 10);
}
