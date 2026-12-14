import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// Ouvre un lien dans l'application adaptée (navigateur, téléphone…).
/// Renvoie `false` si aucune application n'a pu l'ouvrir.
Future<bool> openExternal(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Ouvre l'itinéraire vers un lieu dans l'application de navigation du
/// téléphone (Google Maps, Waze, OsmAnd…), ou à défaut dans le navigateur.
Future<bool> openDirections(LatLng destination, String label) async {
  final lat = destination.latitude.toStringAsFixed(6);
  final lon = destination.longitude.toStringAsFixed(6);
  final geoUri = Uri.parse(
    'geo:$lat,$lon?q=$lat,$lon(${Uri.encodeComponent(label)})',
  );
  if (await openExternal(geoUri)) return true;
  return openExternal(Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': '$lat,$lon',
  }));
}

Future<bool> callPhone(String phone) {
  final cleaned = phone.replaceAll(RegExp(r'[^\d+]'), '');
  return openExternal(Uri(scheme: 'tel', path: cleaned));
}
