import 'package:latlong2/latlong.dart';

import '../domain/bar.dart';

/// Source de bars (Overpass, Nominatim, futur backend…).
///
/// Pour ajouter une nouvelle source de données, il suffit d'implémenter
/// cette interface et de la brancher dans `BarRepository`.
abstract interface class BarDataSource {
  /// Nom lisible de la source (pour les messages et le débogage).
  String get name;

  /// Bars situés à moins de [radiusMeters] de [center], dans les pays
  /// couverts par l'application. Lève une [BarSourceException] en cas
  /// d'échec.
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters);
}

class BarSourceException implements Exception {
  const BarSourceException(this.message);

  final String message;

  @override
  String toString() => 'BarSourceException: $message';
}
