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
