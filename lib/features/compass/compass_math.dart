import 'dart:math' as math;
import 'dart:ui';

import '../../core/config/app_config.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/geo.dart';

/// Indique si la distance au bar déclenche le mode « agité » de la boussole
/// (à moins de 10 m, façon Sea of Thieves).
bool isWithinCompassArrival(double distanceMeters) =>
    distanceMeters < AppConfig.compassArrivalRadiusMeters;

/// Angle relatif (en degrés `[0, 360[`) que l'aiguille doit pointer par
/// rapport au haut de l'écran, compte tenu du cap de l'appareil.
double relativeBearingDegrees({
  required double targetBearingDegrees,
  required double deviceHeadingDegrees,
}) =>
    normalizeDegrees(targetBearingDegrees - deviceHeadingDegrees);

/// Convertit des degrés en radians.
double degreesToRadians(double degrees) => degrees * math.pi / 180;

/// Calcule l'angle (en radians) de l'aiguille agitée façon Sea of Thieves sur
/// un cycle périodique [cycleProgress] ∈ `[0, 1[`.
///
/// Toutes les harmoniques utilisent des multiples entiers de `2π` pour garantir
/// un bouclage fluide sans saut tout en produisant des tours rapides, des
/// inversions brusques et des tremblements irréguliers.
double agitatedNeedleAngleRadians(double cycleProgress) {
  final phase = cycleProgress * 2 * math.pi;
  final spin = 5 * phase;
  final swing = 2.3 * math.sin(7 * phase);
  final dart = 1.15 * math.sin(17 * phase + 0.9);
  final tremor = 0.42 * math.cos(37 * phase);
  return spin + swing + dart + tremor;
}

/// Micro-secousse visuelle du cadran en mode agité (< 10 m), bouclant sans
/// discontinuité sur [cycleProgress] ∈ `[0, 1[`.
Offset agitatedJitterOffset(double cycleProgress) {
  final phase = cycleProgress * 2 * math.pi;
  final dx = 2.4 * math.sin(29 * phase) + 1.1 * math.cos(43 * phase);
  final dy = 2.4 * math.cos(31 * phase) + 1.1 * math.sin(41 * phase);
  return Offset(dx, dy);
}

/// Intensité de pulsation dorée (`[0, 1]`) en mode agité (< 10 m).
double agitatedPulse(double cycleProgress) {
  final phase = cycleProgress * 2 * math.pi;
  return 0.5 + 0.5 * math.sin(12 * phase);
}

/// Formate la distance pour la boussole : précis au mètre sous 100 m pour
/// visualiser l'approche sous les 10 m.
String formatCompassDistance(double meters, {String decimalSeparator = ','}) {
  if (meters < 1) return '< 1 m';
  if (meters < 100) return '${meters.round()} m';
  return formatDistance(meters, decimalSeparator: decimalSeparator);
}

/// Indice `[0, 7]` de la direction cardinale (0 = Nord, 1 = Nord-Est, …, 7 = Nord-Ouest).
int cardinalDirectionIndex(double bearingDeg) =>
    ((normalizeDegrees(bearingDeg) + 22.5) ~/ 45) % 8;

/// Direction cardinale en français pour un azimut en degrés.
String cardinalDirectionLabel(double bearingDeg) {
  const labels = [
    'Nord',
    'Nord-Est',
    'Est',
    'Sud-Est',
    'Sud',
    'Sud-Ouest',
    'Ouest',
    'Nord-Ouest',
  ];
  return labels[cardinalDirectionIndex(bearingDeg)];
}

/// Direction relative simplifiée par rapport à l'orientation du téléphone.
enum RelativeDirection {
  straightAhead,
  slightlyRight,
  right,
  slightlyLeft,
  left,
  behind,
}

/// Calcule la direction relative simplifiée pour un angle relatif en degrés.
RelativeDirection relativeDirection(double relativeDegrees) {
  final signed = shortestAngleDeltaDegrees(0, relativeDegrees);
  final absAngle = signed.abs();
  if (absAngle <= 15) return RelativeDirection.straightAhead;
  if (absAngle >= 160) return RelativeDirection.behind;
  if (signed > 0) {
    return absAngle <= 55
        ? RelativeDirection.slightlyRight
        : RelativeDirection.right;
  }
  return absAngle <= 55
      ? RelativeDirection.slightlyLeft
      : RelativeDirection.left;
}

/// Indication directionnelle relative par rapport à l'orientation du téléphone.
String relativeDirectionHint(double relativeDegrees) =>
    switch (relativeDirection(relativeDegrees)) {
      RelativeDirection.straightAhead => 'Tout droit',
      RelativeDirection.slightlyRight => 'Légèrement à droite',
      RelativeDirection.right => 'À droite',
      RelativeDirection.slightlyLeft => 'Légèrement à gauche',
      RelativeDirection.left => 'À gauche',
      RelativeDirection.behind => 'Derrière vous',
    };
