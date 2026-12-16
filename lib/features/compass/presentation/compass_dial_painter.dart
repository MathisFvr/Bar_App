import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

/// Dessine le cadran de boussole d'inspiration nautique / Sea of Thieves :
/// couronne en laiton, rose des vents orientée sur le Nord réel, aiguille
/// facettée pointant vers le bar le plus proche et halo doré progressif à
/// l'approche (50 m → 10 m) jusqu'à l'affolement complet (< 10 m).
class CompassDialPainter extends CustomPainter {
  const CompassDialPainter({
    required this.roseAngleRadians,
    required this.needleAngleRadians,
    required this.agitationIntensity,
    required this.isAligned,
    required this.agitationPulse,
    required this.colorScheme,
    required this.brightness,
    this.cardinalLabels = defaultCardinalLabels,
  });

  static const List<String> defaultCardinalLabels = [
    'N',
    'NE',
    'E',
    'SE',
    'S',
    'SO',
    'O',
    'NO',
  ];

  /// Rotation de la rose des vents (en radians, `-heading` pour que `N` pointe
  /// vers le Nord réel).
  final double roseAngleRadians;

  /// Rotation de l'aiguille cible (en radians, `0` = tout droit vers le haut).
  final double needleAngleRadians;

  /// Intensité d'agitation normalisée dans `[0.0, 1.0]` :
  /// `0.0` au-delà de 50 m, paliers progressifs tous les 10 m (`0.2` → `0.8`),
  /// puis `1.0` en mode affolement complet (< 10 m).
  final double agitationIntensity;

  /// `true` dès que la boussole commence à s'agiter (≤ 50 m).
  bool get isAgitated => agitationIntensity > 0;

  /// `true` lorsque la boussole s'affole complètement (< 10 m).
  bool get isFullyAgitated => agitationIntensity >= 1.0;

  /// `true` lorsque l'utilisateur fait face au bar (avant l'arrivée).
  final bool isAligned;

  /// Pulsation `[0, 1]` pour le halo doré en mode agité.
  final double agitationPulse;

  final ColorScheme colorScheme;
  final Brightness brightness;

  /// Libellés des 8 points cardinaux/intercardinaux dans le sens horaire
  /// en partant du Nord.
  final List<String> cardinalLabels;

  static const Color _brassLight = Color(0xFFE7C266);
  static const Color _brassMid = Color(0xFFB58938);
  static const Color _brassDark = Color(0xFF6F4F1D);
  static const Color _goldGlow = Color(0xFFFFC107);
  static const Color _goldBright = Color(0xFFFFE082);
  static const Color _northRed = Color(0xFFD32F2F);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = math.min(size.width, size.height) / 2 - 14;
    if (outerRadius <= 0) return;

    final agitation = agitationIntensity.clamp(0.0, 1.0);

    // 1. Halo doré pulsant, montant progressivement en puissance de 50 m à < 10 m.
    if (agitation > 0) {
      final glowRadius =
          outerRadius + (4 + 6 * agitation) + (8 * agitation) * agitationPulse;
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            _goldGlow.withValues(
              alpha: (0.34 + 0.16 * agitationPulse) * agitation,
            ),
            _goldGlow.withValues(alpha: 0.12 * agitation),
            _goldGlow.withValues(alpha: 0.0),
          ],
          stops: const [0.55, 0.82, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
      canvas.drawCircle(center, glowRadius, glowPaint);

      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0 + 1.2 * agitation
        ..color = _goldGlow.withValues(
          alpha: (0.25 + 0.45 * (1 - agitationPulse)) * agitation,
        );
      canvas.drawCircle(
        center,
        outerRadius + (2 + 3 * agitation) + (9 * agitation) * agitationPulse,
        ringPaint,
      );
    }

    // 2. Couronne extérieure en laiton s'illuminant vers l'or à l'approche.
    final bezelRect = Rect.fromCircle(center: center, radius: outerRadius);
    final bezelHighlight = Color.lerp(_brassLight, _goldBright, agitation)!;
    final bezelMid = Color.lerp(_brassMid, _goldGlow, agitation)!;
    final bezelShadow = Color.lerp(_brassDark, _brassMid, agitation)!;
    final bezelPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [bezelHighlight, bezelMid, bezelShadow, bezelHighlight],
      ).createShader(bezelRect);
    canvas.drawCircle(center, outerRadius, bezelPaint);

    // 3. Fond du cadran.
    final dialRadius = outerRadius - 9;
    final isDark = brightness == Brightness.dark;
    final dialInner = isDark
        ? Color.lerp(colorScheme.surfaceContainerHigh, const Color(0xFF141B24), 0.55)!
        : Color.lerp(colorScheme.surface, const Color(0xFFFBF6EA), 0.7)!;
    final dialEdge = isDark
        ? const Color(0xFF0C1219)
        : Color.lerp(colorScheme.surfaceContainerHighest, const Color(0xFFEDE2C8), 0.55)!;

    final dialPaint = Paint()
      ..shader = RadialGradient(
        colors: [dialInner, dialEdge],
      ).createShader(Rect.fromCircle(center: center, radius: dialRadius));
    canvas.drawCircle(center, dialRadius, dialPaint);

    // Filets décoratifs intérieurs.
    final subtleStroke = (isDark ? Colors.white : _brassDark).withValues(alpha: 0.16);
    canvas.drawCircle(
      center,
      dialRadius - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = subtleStroke,
    );
    canvas.drawCircle(
      center,
      dialRadius * 0.62,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = subtleStroke,
    );

    // 4. Rose des vents rotative (graduations, étoile et points cardinaux).
    _drawRotatingRose(canvas, center, dialRadius, isDark);

    // 5. Repère fixe en haut du cadran (ligne de foi).
    _drawLubberMarker(canvas, center, outerRadius, agitation);

    // 6. Aiguille pointant vers le bar le plus proche.
    _drawTargetNeedle(canvas, center, dialRadius, isDark, agitation);
  }

  void _drawRotatingRose(
    Canvas canvas,
    Offset center,
    double dialRadius,
    bool isDark,
  ) {
    final tickColor = isDark
        ? Colors.white.withValues(alpha: 0.55)
        : const Color(0xFF4A3B23).withValues(alpha: 0.65);

    // Graduations tous les 5° (majeures tous les 30°, cardinales tous les 90°).
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(roseAngleRadians);

    // Étoile nautique discrète au centre.
    _drawCompassStar(canvas, dialRadius * 0.44, isDark);

    for (var deg = 0; deg < 360; deg += 5) {
      final rad = deg * math.pi / 180;
      final isCardinal = deg % 90 == 0;
      final isMajor = deg % 30 == 0;
      final isMedium = deg % 15 == 0;
      final tickLen = isCardinal
          ? 12.0
          : isMajor
              ? 9.0
              : isMedium
                  ? 6.5
                  : 4.0;
      final paint = Paint()
        ..strokeWidth = isCardinal
            ? 2.2
            : isMajor
                ? 1.5
                : 0.9
        ..strokeCap = StrokeCap.round
        ..color = deg == 0
            ? _northRed
            : tickColor.withValues(alpha: isMajor ? 0.85 : 0.45);

      final sinA = math.sin(rad);
      final cosA = math.cos(rad);
      final rOuter = dialRadius - 3;
      final rInner = rOuter - tickLen;
      canvas.drawLine(
        Offset(sinA * rInner, -cosA * rInner),
        Offset(sinA * rOuter, -cosA * rOuter),
        paint,
      );
    }

    canvas.restore();

    // Points cardinaux et intercardinaux maintenus droits pour rester lisibles.
    final labels =
        cardinalLabels.length == 8 ? cardinalLabels : defaultCardinalLabels;
    final cardinals = [
      (label: labels[0], deg: 0.0, primary: true, isNorth: true),
      (label: labels[1], deg: 45.0, primary: false, isNorth: false),
      (label: labels[2], deg: 90.0, primary: true, isNorth: false),
      (label: labels[3], deg: 135.0, primary: false, isNorth: false),
      (label: labels[4], deg: 180.0, primary: true, isNorth: false),
      (label: labels[5], deg: 225.0, primary: false, isNorth: false),
      (label: labels[6], deg: 270.0, primary: true, isNorth: false),
      (label: labels[7], deg: 315.0, primary: false, isNorth: false),
    ];

    final labelRadius = dialRadius - 26;
    final defaultColor = isDark
        ? Colors.white.withValues(alpha: 0.88)
        : const Color(0xFF2D2212);
    final minorColor = isDark
        ? Colors.white.withValues(alpha: 0.48)
        : const Color(0xFF5D4B30).withValues(alpha: 0.72);

    for (final item in cardinals) {
      final angle = item.deg * math.pi / 180 + roseAngleRadians;
      final pos = Offset(
        center.dx + math.sin(angle) * labelRadius,
        center.dy - math.cos(angle) * labelRadius,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: item.label,
          style: TextStyle(
            fontSize: item.primary ? 15 : 10,
            fontWeight: item.primary ? FontWeight.w800 : FontWeight.w600,
            letterSpacing: item.primary ? 0.4 : 0.2,
            color: item.isNorth
                ? _northRed
                : item.primary
                    ? defaultColor
                    : minorColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
  }

  void _drawCompassStar(Canvas canvas, double radius, bool isDark) {
    final fillA = (isDark ? _brassLight : _brassDark).withValues(alpha: 0.14);
    final fillB = (isDark ? Colors.white : _brassMid).withValues(alpha: 0.08);
    final inner = radius * 0.24;

    for (var i = 0; i < 4; i++) {
      final angle = i * math.pi / 2;
      canvas.save();
      canvas.rotate(angle);

      final leftWing = Path()
        ..moveTo(0, -radius)
        ..lineTo(-inner, -inner)
        ..lineTo(0, 0)
        ..close();
      final rightWing = Path()
        ..moveTo(0, -radius)
        ..lineTo(inner, -inner)
        ..lineTo(0, 0)
        ..close();

      canvas.drawPath(leftWing, Paint()..color = fillA);
      canvas.drawPath(rightWing, Paint()..color = fillB);
      canvas.restore();
    }
  }

  void _drawLubberMarker(
    Canvas canvas,
    Offset center,
    double outerRadius,
    double agitation,
  ) {
    final tipY = center.dy - outerRadius + 10;
    final baseY = center.dy - outerRadius - 3;
    final marker = Path()
      ..moveTo(center.dx, tipY)
      ..lineTo(center.dx - 7, baseY)
      ..lineTo(center.dx + 7, baseY)
      ..close();

    final baseColor = isAligned ? colorScheme.primary : _brassLight;
    final color = Color.lerp(baseColor, _goldGlow, agitation)!;

    canvas.drawPath(marker, Paint()..color = color);
    canvas.drawPath(
      marker,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = _brassDark.withValues(alpha: 0.7),
    );
  }

  void _drawTargetNeedle(
    Canvas canvas,
    Offset center,
    double dialRadius,
    bool isDark,
    double agitation,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(needleAngleRadians);

    final tipLength = dialRadius * 0.78;
    final tailLength = dialRadius * 0.42;
    final halfWidth = dialRadius * 0.115;

    // Ombre portée légère pour donner du relief.
    final fullNeedle = Path()
      ..moveTo(0, -tipLength)
      ..lineTo(halfWidth, 0)
      ..lineTo(0, tailLength)
      ..lineTo(-halfWidth, 0)
      ..close();
    canvas.drawShadow(fullNeedle, Colors.black.withValues(alpha: 0.45), 4, false);

    // Pointe avant facettée (pointe vers le bar).
    final baseHeadBright =
        isAligned ? _goldLightFor(colorScheme) : colorScheme.primary;
    final baseHeadDeep = Color.lerp(baseHeadBright, Colors.black, 0.25)!;
    final headBright = Color.lerp(baseHeadBright, _goldBright, agitation)!;
    final headDeep =
        Color.lerp(baseHeadDeep, const Color(0xFFFF8F00), agitation)!;

    final leftHead = Path()
      ..moveTo(0, -tipLength)
      ..lineTo(-halfWidth, 0)
      ..lineTo(0, 0)
      ..close();
    final rightHead = Path()
      ..moveTo(0, -tipLength)
      ..lineTo(halfWidth, 0)
      ..lineTo(0, 0)
      ..close();

    canvas.drawPath(leftHead, Paint()..color = headBright);
    canvas.drawPath(rightHead, Paint()..color = headDeep);

    // Contrepoids arrière.
    final tailLight = isDark ? const Color(0xFF607080) : const Color(0xFF7B6B53);
    final tailDark = isDark ? const Color(0xFF394450) : const Color(0xFF4D402D);

    final leftTail = Path()
      ..moveTo(0, tailLength)
      ..lineTo(-halfWidth * 0.75, 0)
      ..lineTo(0, 0)
      ..close();
    final rightTail = Path()
      ..moveTo(0, tailLength)
      ..lineTo(halfWidth * 0.75, 0)
      ..lineTo(0, 0)
      ..close();

    canvas.drawPath(leftTail, Paint()..color = tailLight);
    canvas.drawPath(rightTail, Paint()..color = tailDark);

    // Contour fin doré autour de l'aiguille à mesure qu'elle s'agite.
    if (agitation > 0) {
      canvas.drawPath(
        fullNeedle,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8 + 0.6 * agitation
          ..color = _goldBright.withValues(alpha: 0.85 * agitation),
      );
    }

    // Pivot central en laiton.
    canvas.drawCircle(
      Offset.zero,
      10,
      Paint()..color = Color.lerp(_brassLight, _goldGlow, agitation)!,
    );
    canvas.drawCircle(
      Offset.zero,
      6.5,
      Paint()..color = _brassDark,
    );
    canvas.drawCircle(
      Offset.zero,
      3.2,
      Paint()..color = Color.lerp(colorScheme.surface, _goldBright, agitation)!,
    );

    canvas.restore();
  }

  static Color _goldLightFor(ColorScheme scheme) =>
      Color.lerp(scheme.primary, _goldGlow, 0.35)!;

  @override
  bool shouldRepaint(covariant CompassDialPainter oldDelegate) =>
      oldDelegate.roseAngleRadians != roseAngleRadians ||
      oldDelegate.needleAngleRadians != needleAngleRadians ||
      oldDelegate.agitationIntensity != agitationIntensity ||
      oldDelegate.isAligned != isAligned ||
      oldDelegate.agitationPulse != agitationPulse ||
      oldDelegate.colorScheme != colorScheme ||
      oldDelegate.brightness != brightness ||
      !listEquals(oldDelegate.cardinalLabels, cardinalLabels);
}
