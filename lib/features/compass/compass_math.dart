import 'dart:math' as math;
import 'dart:ui';

import '../../core/config/app_config.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/geo.dart';

/// Indique si la distance au bar déclenche l'affolement complet de la boussole
/// (à moins de 10 m, façon Sea of Thieves).
bool isWithinCompassArrival(double distanceMeters) =>
    distanceMeters < AppConfig.compassArrivalRadiusMeters;

/// Nombre total de paliers d'agitation au-delà du mode calme (`0` = calme,
/// `5` = affolement complet à moins de 10 m).
///
/// Avec la configuration par défaut (50 m → 10 m par pas de 10 m) :
/// - `0` : > 50 m (calme)
/// - `1` : ]40 m, 50 m] (légère agitation)
/// - `2` : ]30 m, 40 m] (agitation modérée)
/// - `3` : ]20 m, 30 m] (agitation marquée)
/// - `4` : [10 m, 20 m] (forte agitation)
/// - `5` : < 10 m (affolement complet façon Sea of Thieves)
int get compassMaxAgitationStage {
  final span = AppConfig.compassAgitationStartMeters -
      AppConfig.compassArrivalRadiusMeters;
  final approachSteps = span <= 0
      ? 0
      : (span / AppConfig.compassAgitationStepMeters).ceil();
  return approachSteps + 1;
}

/// Palier d'agitation discret de la boussole selon la distance au bar :
/// `0` au-delà de 50 m, puis un palier supplémentaire tous les 10 m
/// (50 m, 40 m, 30 m, 20 m) jusqu'au palier maximal (`5`) sous les 10 m.
int compassAgitationStage(double distanceMeters) {
  if (!distanceMeters.isFinite ||
      distanceMeters > AppConfig.compassAgitationStartMeters) {
    return 0;
  }
  final maxStage = compassMaxAgitationStage;
  if (isWithinCompassArrival(distanceMeters)) {
    return maxStage;
  }
  final elapsed = AppConfig.compassAgitationStartMeters - distanceMeters;
  final step = (elapsed / AppConfig.compassAgitationStepMeters).floor() + 1;
  return step.clamp(1, maxStage - 1);
}

/// Intensité normalisée d'agitation dans `[0.0, 1.0]` par paliers de 10 m
/// à partir de 50 m (`0.0`, `0.2`, `0.4`, `0.6`, `0.8`, `1.0`).
double compassAgitationIntensity(double distanceMeters) =>
    compassAgitationStage(distanceMeters) / compassMaxAgitationStage;

/// Angle relatif (en degrés `[0, 360[`) que l'aiguille doit pointer par
/// rapport au haut de l'écran, compte tenu du cap de l'appareil.
double relativeBearingDegrees({
  required double targetBearingDegrees,
  required double deviceHeadingDegrees,
}) =>
    normalizeDegrees(targetBearingDegrees - deviceHeadingDegrees);

/// Convertit des degrés en radians.
double degreesToRadians(double degrees) => degrees * math.pi / 180;

/// Calcule l'angle (en radians) de l'aiguille complètement affolée façon
/// Sea of Thieves sur un cycle périodique [cycleProgress] ∈ `[0, 1[`.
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

/// Déviation angulaire (en radians) autour du cap réel pendant les paliers
/// d'approche (`0 < agitationIntensity < 1`, soit de 50 m à 10 m).
///
/// L'aiguille continue d'indiquer la direction générale du bar tout en
/// s'agitant de plus en plus fort et nerveusement à chaque palier de 10 m,
/// avec un bouclage périodique sans discontinuité sur [cycleProgress] ∈ `[0, 1[`.
double approachNeedleWobbleRadians(
  double cycleProgress,
  double agitationIntensity,
) {
  final t = agitationIntensity.clamp(0.0, 1.0);
  if (t <= 0) return 0;
  final phase = cycleProgress * 2 * math.pi;
  final t2 = t * t;
  final t3 = t2 * t;
  final sway = 0.42 * t * math.sin(5 * phase);
  final swing = 0.48 * t2 * math.sin(11 * phase + 0.7);
  final dart = 0.44 * t3 * math.sin(19 * phase + 1.9);
  final tremor = 0.26 * t3 * math.cos(31 * phase + 0.4);
  return sway + swing + dart + tremor;
}

/// Angle final (en radians) de l'aiguille combinant la direction cible
/// [baseAngleRadians] et l'agitation progressive liée à [distanceMeters] :
/// - `> 50 m` : parfaitement stable sur [baseAngleRadians] ;
/// - `50 m → 10 m` : oscillations autour de [baseAngleRadians] d'amplitude
///   croissante tous les 10 m ;
/// - `< 10 m` : affolement complet façon Sea of Thieves.
double compassNeedleAngleRadians({
  required double baseAngleRadians,
  required double cycleProgress,
  required double distanceMeters,
}) {
  if (isWithinCompassArrival(distanceMeters)) {
    return agitatedNeedleAngleRadians(cycleProgress);
  }
  final intensity = compassAgitationIntensity(distanceMeters);
  if (intensity <= 0) return baseAngleRadians;
  return baseAngleRadians +
      approachNeedleWobbleRadians(cycleProgress, intensity);
}

/// Micro-secousse visuelle maximale du cadran en mode affolé (< 10 m),
/// bouclant sans discontinuité sur [cycleProgress] ∈ `[0, 1[`.
Offset agitatedJitterOffset(double cycleProgress) {
  final phase = cycleProgress * 2 * math.pi;
  final dx = 2.4 * math.sin(29 * phase) + 1.1 * math.cos(43 * phase);
  final dy = 2.4 * math.cos(31 * phase) + 1.1 * math.sin(41 * phase);
  return Offset(dx, dy);
}

/// Micro-secousse visuelle du cadran modulée par [agitationIntensity] ∈ `[0, 1]`.
///
/// Nulle au-delà de 50 m, progressive (courbe quadratique) de 50 m à 10 m, et
/// identique à [agitatedJitterOffset] à intensité maximale (< 10 m).
Offset compassJitterOffset(
  double cycleProgress,
  double agitationIntensity,
) {
  final t = agitationIntensity.clamp(0.0, 1.0);
  if (t <= 0) return Offset.zero;
  return agitatedJitterOffset(cycleProgress) * (t * t);
}

/// Intensité de pulsation dorée (`[0, 1]`) en mode affolé (< 10 m).
double agitatedPulse(double cycleProgress) {
  final phase = cycleProgress * 2 * math.pi;
  return 0.5 + 0.5 * math.sin(12 * phase);
}

/// Intensité de pulsation dorée (`[0, 1]`) selon le palier d'agitation.
///
/// La fréquence de pulsation s'accélère à chaque palier de 10 m (harmoniques
/// entières garantissant un bouclage fluide sur `[0, 1[`) jusqu'à [agitatedPulse]
/// au palier maximal (< 10 m).
double compassAgitationPulse(double cycleProgress, int agitationStage) {
  if (agitationStage <= 0) return 0;
  if (agitationStage >= compassMaxAgitationStage) {
    return agitatedPulse(cycleProgress);
  }
  final harmonic = math.min(11, 3 + 2 * (agitationStage - 1));
  final phase = cycleProgress * 2 * math.pi;
  return 0.5 + 0.5 * math.sin(harmonic * phase);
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
