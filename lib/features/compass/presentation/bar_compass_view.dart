import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/utils/geo.dart';
import '../../../core/utils/launcher.dart';
import '../../bars/domain/bar.dart';
import '../../bars/presentation/bars_controller.dart';
import '../../location/location_service.dart';
import '../../prices/data/exchange_rate_service.dart';
import '../../prices/domain/currency.dart';
import '../compass_math.dart';
import '../compass_service.dart';
import 'compass_dial_painter.dart';

/// Vue boussole pointant vers le bar le plus proche.
///
/// À partir de 50 m ([AppConfig.compassAgitationStartMeters]), l'aiguille
/// commence à s'agiter légèrement puis monte en intensité tous les 10 m
/// ([AppConfig.compassAgitationStepMeters]), jusqu'à s'affoler complètement
/// façon Sea of Thieves à moins de 10 m ([AppConfig.compassArrivalRadiusMeters]).
class BarCompassView extends StatefulWidget {
  const BarCompassView({
    super.key,
    required this.controller,
    required this.locationService,
    required this.compassService,
    required this.onBarTap,
    required this.onPickOnMap,
    required this.isActive,
    this.preferredCurrency,
    this.exchangeRates,
  });

  static const Key dialPaintKey = Key('bar_compass_dial_paint');

  final BarsController controller;
  final LocationService locationService;
  final CompassService compassService;
  final ValueChanged<NearbyBar> onBarTap;
  final VoidCallback onPickOnMap;

  /// `true` uniquement lorsque l'onglet Boussole est affiché (évite d'activer
  /// les capteurs et les animations en arrière-plan).
  final bool isActive;
  final AppCurrency? preferredCurrency;
  final ExchangeRateStore? exchangeRates;

  @override
  State<BarCompassView> createState() => _BarCompassViewState();
}

class _BarCompassViewState extends State<BarCompassView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _smoothController;
  late final AnimationController _agitationController;

  StreamSubscription<double?>? _headingSub;
  StreamSubscription<LatLng>? _positionSub;

  double? _deviceHeadingDegrees;
  bool _sensorUnavailable = false;
  int _lastAgitationStage = -1;

  double _needleFromDegrees = 0;
  double _needleToDegrees = 0;
  double _roseFromDegrees = 0;
  double _roseToDegrees = 0;
  bool _anglesInitialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _smoothController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _agitationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    widget.controller.addListener(_onControllerChanged);
    if (widget.isActive) {
      _startSensors();
    }
    _syncTargetAngles(animate: false);
  }

  @override
  void didUpdateWidget(covariant BarCompassView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        _startSensors();
        _syncTargetAngles(animate: false);
      } else {
        _stopSensors();
        _agitationController.stop();
        _smoothController.stop();
        _lastAgitationStage = -1;
      }
    } else if (oldWidget.compassService != widget.compassService ||
        oldWidget.locationService != widget.locationService) {
      if (widget.isActive) {
        _stopSensors();
        _startSensors();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.isActive) return;
    if (state == AppLifecycleState.resumed) {
      _startSensors();
      _syncTargetAngles(animate: false);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _stopSensors();
      _agitationController.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopSensors();
    widget.controller.removeListener(_onControllerChanged);
    _smoothController.dispose();
    _agitationController.dispose();
    super.dispose();
  }

  void _startSensors() {
    _headingSub ??= widget.compassService.headingStream().listen(
      (heading) {
        if (!mounted) return;
        final unavailable = heading == null;
        if (unavailable == _sensorUnavailable &&
            heading == _deviceHeadingDegrees) {
          return;
        }
        setState(() {
          _sensorUnavailable = unavailable;
          _deviceHeadingDegrees = heading;
        });
        _syncTargetAngles(animate: true);
      },
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _sensorUnavailable = true;
          _deviceHeadingDegrees = null;
        });
      },
    );

    _positionSub ??= widget.locationService.positionStream().listen(
      (position) {
        if (!mounted) return;
        widget.controller.updateUserPosition(position);
      },
      onError: (_) {},
    );
  }

  void _stopSensors() {
    unawaited(_headingSub?.cancel());
    _headingSub = null;
    unawaited(_positionSub?.cancel());
    _positionSub = null;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {
      _syncTargetAngles(animate: widget.isActive);
    });
  }

  double _currentNeedleDegrees() {
    final t = Curves.easeOutCubic.transform(_smoothController.value);
    return _needleFromDegrees + (_needleToDegrees - _needleFromDegrees) * t;
  }

  double _currentRoseDegrees() {
    final t = Curves.easeOutCubic.transform(_smoothController.value);
    return _roseFromDegrees + (_roseToDegrees - _roseFromDegrees) * t;
  }

  void _syncTargetAngles({required bool animate}) {
    final target = widget.controller.compassTarget;
    if (target == null) {
      _agitationController.stop();
      _lastAgitationStage = -1;
      return;
    }

    final agitationStage = compassAgitationStage(target.distanceMeters);
    final isArrived = isWithinCompassArrival(target.distanceMeters);
    if (widget.isActive && agitationStage > 0) {
      if (!_agitationController.isAnimating) {
        _agitationController.repeat();
      }
      if (isArrived && _lastAgitationStage < compassMaxAgitationStage) {
        unawaited(HapticFeedback.mediumImpact());
      } else if (_lastAgitationStage >= 0 &&
          agitationStage > _lastAgitationStage) {
        unawaited(HapticFeedback.selectionClick());
      }
      _lastAgitationStage = agitationStage;
    } else {
      if (_agitationController.isAnimating) {
        _agitationController.stop();
      }
      _lastAgitationStage = widget.isActive ? 0 : -1;
    }

    final origin = widget.controller.compassOrigin;
    final bearing = bearingDegrees(origin, target.bar.position);
    final heading = _deviceHeadingDegrees ?? 0;
    final targetNeedle = relativeBearingDegrees(
      targetBearingDegrees: bearing,
      deviceHeadingDegrees: heading,
    );
    final targetRose = normalizeDegrees(-heading);

    if (!_anglesInitialized || !animate) {
      _needleFromDegrees = targetNeedle;
      _needleToDegrees = targetNeedle;
      _roseFromDegrees = targetRose;
      _roseToDegrees = targetRose;
      _anglesInitialized = true;
      _smoothController.value = 1;
      return;
    }

    final currentNeedle = _currentNeedleDegrees();
    final currentRose = _currentRoseDegrees();
    final needleDelta = shortestAngleDeltaDegrees(currentNeedle, targetNeedle);
    final roseDelta = shortestAngleDeltaDegrees(currentRose, targetRose);

    if (needleDelta.abs() < 0.25 && roseDelta.abs() < 0.25) {
      return;
    }

    _needleFromDegrees = currentNeedle;
    _needleToDegrees = currentNeedle + needleDelta;
    _roseFromDegrees = currentRose;
    _roseToDegrees = currentRose + roseDelta;
    _smoothController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final target = controller.compassTarget;

    if (target == null) {
      return _buildEmptyState(context);
    }

    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final origin = controller.compassOrigin;
    final bearing = bearingDegrees(origin, target.bar.position);
    final distanceMeters = target.distanceMeters;
    final agitationStage = compassAgitationStage(distanceMeters);
    final agitationIntensity = compassAgitationIntensity(distanceMeters);
    final isArrived = isWithinCompassArrival(distanceMeters);
    final hasHeading = _deviceHeadingDegrees != null;
    final relativeAngle = relativeBearingDegrees(
      targetBearingDegrees: bearing,
      deviceHeadingDegrees: _deviceHeadingDegrees ?? 0,
    );
    final isAligned = hasHeading &&
        !isArrived &&
        shortestAngleDeltaDegrees(0, relativeAngle).abs() <= 15;

    return LayoutBuilder(
      builder: (context, constraints) {
        final dialSize = math.min(
          math.max(180.0, constraints.maxWidth - 48),
          270.0,
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, constraints.maxHeight - 32),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  children: [
                    _DirectionStatusPill(
                      isArrived: isArrived,
                      isAligned: isAligned,
                      hasHeading: hasHeading,
                      sensorUnavailable: _sensorUnavailable,
                      bearingDegrees: bearing,
                      relativeDegrees: relativeAngle,
                    ),
                    const SizedBox(height: 16),
                    AnimatedBuilder(
                      animation: Listenable.merge([
                        _smoothController,
                        _agitationController,
                      ]),
                      builder: (context, _) {
                        final cycle = _agitationController.value;
                        final roseRad = degreesToRadians(_currentRoseDegrees());
                        final baseNeedleRad =
                            degreesToRadians(_currentNeedleDegrees());
                        final needleRad = compassNeedleAngleRadians(
                          baseAngleRadians: baseNeedleRad,
                          cycleProgress: cycle,
                          distanceMeters: distanceMeters,
                        );
                        final jitter =
                            compassJitterOffset(cycle, agitationIntensity);
                        final pulse =
                            compassAgitationPulse(cycle, agitationStage);

                        return Transform.translate(
                          offset: jitter,
                          child: RepaintBoundary(
                            child: SizedBox(
                              width: dialSize,
                              height: dialSize,
                              child: CustomPaint(
                                key: BarCompassView.dialPaintKey,
                                painter: CompassDialPainter(
                                  roseAngleRadians: roseRad,
                                  needleAngleRadians: needleRad,
                                  agitationIntensity: agitationIntensity,
                                  isAligned: isAligned,
                                  agitationPulse: pulse,
                                  colorScheme: theme.colorScheme,
                                  brightness: theme.brightness,
                                  cardinalLabels: l10n.compassRoseLabels,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.formatCompassDistance(distanceMeters),
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: Color.lerp(
                          theme.colorScheme.primary,
                          const Color(0xFFD98200),
                          agitationIntensity,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isArrived
                          ? l10n.compassArrivedSubtitle
                          : '${l10n.cardinalDirectionLabel(bearing)} · ${bearing.round()}°',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: isArrived
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight:
                            isArrived ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                    if (!controller.isCompassUsingLiveLocation) ...[
                      const SizedBox(height: 8),
                      ActionChip(
                        avatar: const Icon(Icons.my_location, size: 16),
                        label: Text(l10n.compassBearingFromAreaChip),
                        onPressed: controller.isLocating
                            ? null
                            : () => unawaited(controller.locateAndSearch()),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                _CompassTargetCard(
                  nearby: target,
                  isArrived: isArrived,
                  isOutsideZone: controller.isClosestOutsideZone,
                  radiusMeters: controller.radiusMeters,
                  preferredCurrency: widget.preferredCurrency,
                  exchangeRates: widget.exchangeRates,
                  onTap: () => widget.onBarTap(target),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    if (controller.status == SearchStatus.loading ||
        controller.isLocating ||
        controller.isSearchingClosest) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                controller.isSearchingClosest
                    ? l10n.searchingClosestShort
                    : l10n.locatingAndSearching,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (controller.status == SearchStatus.error) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.wifi_off_rounded,
                size: 48,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.barsFetchError,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => unawaited(controller.refresh()),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.explore_outlined,
              size: 52,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              l10n.noCompassTargetTitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              l10n.noCompassTargetSubtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => unawaited(controller.locateAndSearch()),
                  icon: const Icon(Icons.my_location),
                  label: Text(l10n.locateMeAction),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onPickOnMap,
                  icon: const Icon(Icons.map_outlined),
                  label: Text(l10n.mapAction),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DirectionStatusPill extends StatelessWidget {
  const _DirectionStatusPill({
    required this.isArrived,
    required this.isAligned,
    required this.hasHeading,
    required this.sensorUnavailable,
    required this.bearingDegrees,
    required this.relativeDegrees,
  });

  final bool isArrived;
  final bool isAligned;
  final bool hasHeading;
  final bool sensorUnavailable;
  final double bearingDegrees;
  final double relativeDegrees;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    if (isArrived) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFFFC107).withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFFFB300), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.explore, size: 18, color: Color(0xFFD98200)),
            const SizedBox(width: 8),
            Text(
              l10n.compassArrivedTitle(
                AppConfig.compassArrivalRadiusMeters.round(),
              ),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.brightness == Brightness.dark
                    ? const Color(0xFFFFE082)
                    : const Color(0xFF7A4B00),
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    if (hasHeading) {
      final hint = l10n.relativeDirectionHint(relativeDegrees);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isAligned
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isAligned ? Icons.navigation : Icons.explore_outlined,
              size: 18,
              color: isAligned
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Text(
              hint,
              style: theme.textTheme.labelLarge?.copyWith(
                color: isAligned
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.north,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              sensorUnavailable
                  ? l10n.compassSensorUnavailableNorthUp
                  : l10n.compassHeadingNorthUp(bearingDegrees),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompassTargetCard extends StatelessWidget {
  const _CompassTargetCard({
    required this.nearby,
    required this.isArrived,
    required this.isOutsideZone,
    required this.radiusMeters,
    required this.onTap,
    this.preferredCurrency,
    this.exchangeRates,
  });

  final NearbyBar nearby;
  final bool isArrived;
  final bool isOutsideZone;
  final int radiusMeters;
  final VoidCallback onTap;
  final AppCurrency? preferredCurrency;
  final ExchangeRateStore? exchangeRates;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final bar = nearby.bar;
    final price = nearby.price;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: isArrived
          ? const Color(0xFFFFC107).withValues(alpha: 0.14)
          : theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isArrived
              ? const Color(0xFFFFB300).withValues(alpha: 0.7)
              : theme.colorScheme.primary.withValues(alpha: 0.3),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: isArrived
                        ? const Color(0xFFFFB300)
                        : theme.colorScheme.primary,
                    foregroundColor: isArrived
                        ? const Color(0xFF2B1A00)
                        : theme.colorScheme.onPrimary,
                    child: Icon(_iconFor(bar.category), size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.barDisplayName(bar),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          bar.address ?? l10n.categoryLabel(bar.category),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (price != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: price.isUserPrice
                            ? theme.colorScheme.secondaryContainer
                            : theme.colorScheme.tertiaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        l10n.formatPriceHighlight(
                          price,
                          preferredCurrency: preferredCurrency,
                          exchangeRates: exchangeRates,
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: price.isUserPrice
                              ? theme.colorScheme.onSecondaryContainer
                              : theme.colorScheme.onTertiaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isOutsideZone
                          ? l10n.closestBarOutsideZoneCompass(radiusMeters)
                          : l10n.closestBarLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () async {
                      final ok = await openDirections(
                        bar.position,
                        l10n.barDisplayName(bar),
                      );
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l10n.cannotOpenDirections),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.directions, size: 16),
                    label: Text(l10n.directionsAction),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _iconFor(BarCategory category) => switch (category) {
        BarCategory.bar => Icons.local_bar,
        BarCategory.pub => Icons.sports_bar,
        BarCategory.biergarten => Icons.deck,
      };
}
