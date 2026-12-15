import 'package:flutter/services.dart';

import '../../core/utils/geo.dart';

/// Fournit le cap magnétique de l'appareil en degrés `[0, 360[` (0° = Nord,
/// 90° = Est, 180° = Sud, 270° = Ouest), ou `null` lorsque l'appareil ne
/// dispose pas de capteur boussole.
abstract interface class CompassService {
  Stream<double?> headingStream();
}

/// Implémentation reliée au capteur boussole natif Android (`SensorManager`)
/// via un `EventChannel`, sans dépendance tierce.
class PlatformCompassService implements CompassService {
  const PlatformCompassService({
    EventChannel? channel,
  }) : _channel = channel ?? const EventChannel(channelName);

  static const String channelName = 'com.mathisfvr.bar_app/compass';

  final EventChannel _channel;

  @override
  Stream<double?> headingStream() async* {
    try {
      await for (final event in _channel.receiveBroadcastStream()) {
        if (event == null) {
          yield null;
        } else if (event is num) {
          final value = event.toDouble();
          if (value.isFinite) {
            yield normalizeDegrees(value);
          }
        }
      }
    } on MissingPluginException {
      yield null;
    } on PlatformException {
      yield null;
    }
  }
}
