import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

const double _earthRadiusMeters = 6371000;

/// Distance en mètres entre deux points (formule de haversine).
double distanceInMeters(LatLng a, LatLng b) {
  final dLat = _toRadians(b.latitude - a.latitude);
  final dLon = _toRadians(b.longitude - a.longitude);
  final lat1 = _toRadians(a.latitude);
  final lat2 = _toRadians(b.latitude);

  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
  return 2 * _earthRadiusMeters * math.asin(math.min(1, math.sqrt(h)));
}

/// Normalise un angle en degrés dans l'intervalle `[0, 360[`.
double normalizeDegrees(double degrees) {
  final result = degrees % 360;
  if (result == 0) return 0;
  return result < 0 ? result + 360 : result;
}

/// Écart angulaire signé le plus court (en degrés, dans `]-180, 180]`) pour
/// aller de [fromDegrees] vers [toDegrees].
double shortestAngleDeltaDegrees(double fromDegrees, double toDegrees) {
  final delta = ((toDegrees - fromDegrees + 540) % 360) - 180;
  return delta == -180 ? 180 : delta;
}

/// Azimut initial (en degrés `[0, 360[`, 0° = Nord, 90° = Est) de [from] vers
/// [to].
double bearingDegrees(LatLng from, LatLng to) {
  if (from == to) return 0;
  final lat1 = _toRadians(from.latitude);
  final lat2 = _toRadians(to.latitude);
  final dLon = _toRadians(to.longitude - from.longitude);

  final y = math.sin(dLon) * math.cos(lat2);
  final x = math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  return normalizeDegrees(math.atan2(y, x) * 180 / math.pi);
}

/// Rectangle englobant un cercle de [radiusMeters] autour de [center].
GeoBounds boundsAround(LatLng center, int radiusMeters) {
  final dLat = radiusMeters / 111320.0;
  final cosLat = math.cos(_toRadians(center.latitude)).abs();
  final dLon = radiusMeters / (111320.0 * math.max(cosLat, 0.01));
  return GeoBounds(
    south: math.max(-90, center.latitude - dLat),
    north: math.min(90, center.latitude + dLat),
    west: math.max(-180, center.longitude - dLon),
    east: math.min(180, center.longitude + dLon),
  );
}

double _toRadians(double degrees) => degrees * math.pi / 180;

class GeoBounds {
  const GeoBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  final double south;
  final double west;
  final double north;
  final double east;
}
