import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Résultat d'une demande de position.
sealed class LocationResult {
  const LocationResult();
}

class LocationFound extends LocationResult {
  const LocationFound(this.position);

  final LatLng position;
}

enum LocationIssue {
  /// La localisation du téléphone est désactivée.
  serviceDisabled,

  /// L'utilisateur a refusé l'autorisation (peut être redemandée).
  permissionDenied,

  /// L'utilisateur a refusé définitivement : il faut passer par les
  /// réglages du téléphone.
  permissionDeniedForever,

  /// Position impossible à obtenir (pas de signal, délai dépassé…).
  unavailable,
}

class LocationFailed extends LocationResult {
  const LocationFailed(this.issue);

  final LocationIssue issue;
}

/// Accès à la position de l'appareil. Interface abstraite pour pouvoir
/// être remplacée dans les tests.
abstract interface class LocationService {
  Future<LocationResult> currentPosition();

  /// Flux continu de la position GPS (utilisé par la boussole). Renvoie un
  /// flux vide si la localisation n'est pas disponible ou autorisée.
  Stream<LatLng> positionStream();

  Future<bool> openAppSettings();

  Future<bool> openLocationSettings();
}

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  @override
  Future<LocationResult> currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationFailed(LocationIssue.serviceDisabled);
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      switch (permission) {
        case LocationPermission.denied:
        case LocationPermission.unableToDetermine:
          return const LocationFailed(LocationIssue.permissionDenied);
        case LocationPermission.deniedForever:
          return const LocationFailed(LocationIssue.permissionDeniedForever);
        case LocationPermission.whileInUse:
        case LocationPermission.always:
          break;
      }

      try {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 20),
          ),
        );
        return LocationFound(LatLng(position.latitude, position.longitude));
      } on TimeoutException {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          return LocationFound(LatLng(last.latitude, last.longitude));
        }
        return const LocationFailed(LocationIssue.unavailable);
      }
    } on LocationServiceDisabledException {
      return const LocationFailed(LocationIssue.serviceDisabled);
    } on PermissionDeniedException {
      return const LocationFailed(LocationIssue.permissionDenied);
    } catch (_) {
      return const LocationFailed(LocationIssue.unavailable);
    }
  }

  @override
  Stream<LatLng> positionStream() async* {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return;
      }
      final stream = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 1,
        ),
      );
      await for (final position in stream) {
        yield LatLng(position.latitude, position.longitude);
      }
    } catch (_) {
      // Flux interrompu ou indisponible (GPS désactivé, permission révoquée…).
    }
  }

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}
