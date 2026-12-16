import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/utils/geo.dart';
import '../../../../core/utils/launcher.dart';
import '../../../prices/data/exchange_rate_service.dart';
import '../../../prices/domain/currency.dart';
import '../../domain/bar.dart';
import '../bars_controller.dart';

/// Vue carte interactive des bars à proximité (fond OpenStreetMap).
class BarMapView extends StatefulWidget {
  const BarMapView({
    super.key,
    required this.controller,
    required this.onBarTap,
    this.tileProvider,
    this.preferredCurrency,
    this.exchangeRates,
  });

  final BarsController controller;
  final ValueChanged<NearbyBar> onBarTap;

  /// Optionnel : permet d'injecter un fournisseur de tuiles dans les tests.
  final TileProvider? tileProvider;
  final AppCurrency? preferredCurrency;
  final ExchangeRateStore? exchangeRates;

  @override
  State<BarMapView> createState() => _BarMapViewState();
}

class _BarMapViewState extends State<BarMapView> {
  final MapController _mapController = MapController();
  bool _mapReady = false;
  bool _cameraMovedAway = false;
  LatLng? _lastSyncedCenter;
  int? _lastSyncedRadius;

  @override
  void initState() {
    super.initState();
    _lastSyncedCenter = widget.controller.searchCenter;
    _lastSyncedRadius = widget.controller.radiusMeters;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant BarMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _mapController.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final center = widget.controller.searchCenter;
    final radius = widget.controller.radiusMeters;
    if (center == _lastSyncedCenter && radius == _lastSyncedRadius) return;

    _lastSyncedCenter = center;
    _lastSyncedRadius = radius;
    if (_cameraMovedAway && mounted) {
      setState(() => _cameraMovedAway = false);
    }
    _moveCameraTo(center, _zoomForRadius(radius));
  }

  void _moveCameraTo(LatLng target, double zoom) {
    if (!_mapReady) return;
    _mapController.move(target, zoom);
  }

  void _onMapReady() {
    _mapReady = true;
    final center = widget.controller.searchCenter;
    final radius = widget.controller.radiusMeters;
    _lastSyncedCenter = center;
    _lastSyncedRadius = radius;
    _mapController.move(center, _zoomForRadius(radius));
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    if (!hasGesture) return;
    final moved =
        distanceInMeters(camera.center, widget.controller.searchCenter) > 150;
    if (moved != _cameraMovedAway && mounted) {
      setState(() => _cameraMovedAway = moved);
    }
  }

  void _searchCurrentArea() {
    if (!_mapReady) return;
    final target = _mapController.camera.center;
    _lastSyncedCenter = target;
    _lastSyncedRadius = widget.controller.radiusMeters;
    setState(() => _cameraMovedAway = false);
    unawaited(widget.controller.search(target));
  }

  static double _zoomForRadius(int radiusMeters) {
    if (radiusMeters <= 500) return 15.5;
    if (radiusMeters <= 1000) return 14.5;
    if (radiusMeters <= 2000) return 13.5;
    if (radiusMeters <= 5000) return 12.2;
    if (radiusMeters <= 10000) return 11.0;
    return 10.0;
  }

  void _focusOnClosest(NearbyBar closest) {
    if (!_mapReady) return;
    final center = widget.controller.searchCenter;
    if (closest.distanceMeters < 50) {
      _mapController.move(closest.bar.position, 16);
      return;
    }
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: [center, closest.bar.position],
        padding: const EdgeInsets.fromLTRB(48, 72, 48, 120),
        maxZoom: 16,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final controller = widget.controller;
    final searchCenter = controller.searchCenter;
    final userPosition = controller.userPosition;
    final hasSearchQuery = controller.hasSearchQuery;
    final closest = controller.closestBar;
    final isClosestOutsideZone =
        !hasSearchQuery && controller.isClosestOutsideZone;

    final NearbyBar? highlightedClosest;
    final List<NearbyBar> visibleOtherBars;
    if (hasSearchQuery) {
      final filtered = controller.filteredBars;
      final closestMatches = closest != null &&
          filtered.any((item) => item.bar.id == closest.bar.id);
      highlightedClosest = closestMatches ? closest : null;
      visibleOtherBars = closestMatches
          ? filtered.where((item) => item.bar.id != closest.bar.id).toList()
          : [...filtered];
    } else {
      highlightedClosest = closest;
      visibleOtherBars = [...controller.otherBars];
    }

    // On place les bars avec prix au-dessus des autres, et le bar le plus
    // proche tout en haut pour qu'il reste toujours visible.
    final orderedOtherBars = visibleOtherBars
      ..sort((a, b) {
        final hasA = a.price != null ? 1 : 0;
        final hasB = b.price != null ? 1 : 0;
        return hasA.compareTo(hasB);
      });

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: searchCenter,
            initialZoom: _zoomForRadius(controller.radiusMeters),
            minZoom: 4,
            maxZoom: 19,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: _onMapReady,
            onPositionChanged: _onPositionChanged,
          ),
          children: [
            TileLayer(
              urlTemplate: AppConfig.tileUrlTemplate,
              userAgentPackageName: AppConfig.packageName,
              tileProvider: widget.tileProvider,
            ),
            CircleLayer(
              circles: [
                CircleMarker(
                  point: searchCenter,
                  radius: controller.radiusMeters.toDouble(),
                  useRadiusInMeter: true,
                  color: theme.colorScheme.primary.withValues(alpha: 0.08),
                  borderColor: theme.colorScheme.primary.withValues(alpha: 0.45),
                  borderStrokeWidth: 1.5,
                ),
              ],
            ),
            if (isClosestOutsideZone && closest != null)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: [searchCenter, closest.bar.position],
                    color: theme.colorScheme.primary.withValues(alpha: 0.6),
                    strokeWidth: 2.5,
                    pattern: const StrokePattern.dotted(),
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (userPosition != null)
                  Marker(
                    point: userPosition,
                    width: 24,
                    height: 24,
                    child: _UserPositionDot(color: theme.colorScheme.primary),
                  ),
                for (final nearby in orderedOtherBars)
                  _barMarker(theme, l10n, nearby, isClosest: false),
                if (highlightedClosest != null)
                  _barMarker(theme, l10n, highlightedClosest, isClosest: true),
              ],
            ),
            SimpleAttributionLayer.singleLink(
              text: '© OpenStreetMap',
              onTap: () => openExternal(
                Uri.parse('https://www.openstreetmap.org/copyright'),
              ),
            ),
          ],
        ),
        if (_cameraMovedAway)
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton.icon(
                onPressed: controller.isBusy ? null : _searchCurrentArea,
                icon: const Icon(Icons.search, size: 18),
                label: Text(l10n.searchThisArea),
              ),
            ),
          )
        else if (hasSearchQuery && controller.filteredBars.isEmpty)
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.search_off_rounded, size: 18),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          l10n.noBarsForQuery(controller.searchQuery.trim()),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.clearSearch,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: controller.clearSearchQuery,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (isClosestOutsideZone && closest != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 30,
            child: _ClosestMapBanner(
              nearby: closest,
              onOpenDetails: () => widget.onBarTap(closest),
              onFocus: () => _focusOnClosest(closest),
            ),
          )
        else if (controller.isSearchingClosest)
          Positioned(
            left: 12,
            right: 12,
            bottom: 30,
            child: Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        l10n.searchingClosestShort,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Marker _barMarker(
    ThemeData theme,
    AppLocalizations l10n,
    NearbyBar nearby, {
    required bool isClosest,
  }) {
    final price = nearby.price;
    if (price != null) {
      final bg = isClosest
          ? theme.colorScheme.primary
          : price.isUserPrice
              ? theme.colorScheme.secondary
              : theme.colorScheme.tertiary;
      final fg = isClosest
          ? theme.colorScheme.onPrimary
          : price.isUserPrice
              ? theme.colorScheme.onSecondary
              : theme.colorScheme.onTertiary;
      return Marker(
        point: nearby.bar.position,
        width: isClosest ? 116 : 92,
        height: 36,
        child: GestureDetector(
          onTap: () => widget.onBarTap(nearby),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white,
                  width: isClosest ? 2 : 1.5,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40000000),
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isClosest) ...[
                      Icon(Icons.star_rounded, size: 13, color: fg),
                      const SizedBox(width: 2),
                    ],
                    Text(
                      l10n.formatDisplayPrice(
                        price.amount,
                        price.currency,
                        preferredCurrency: widget.preferredCurrency,
                        exchangeRates: widget.exchangeRates,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        color: fg,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final size = isClosest ? 38.0 : 30.0;
    return Marker(
      point: nearby.bar.position,
      width: size + 6,
      height: size + 6,
      child: GestureDetector(
        onTap: () => widget.onBarTap(nearby),
        child: Center(
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: isClosest
                  ? theme.colorScheme.tertiary
                  : theme.colorScheme.primary,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: isClosest ? 2.5 : 2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x40000000),
                  blurRadius: 4,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              isClosest ? Icons.star_rounded : _iconFor(nearby.bar.category),
              size: isClosest ? 20 : 16,
              color: isClosest
                  ? theme.colorScheme.onTertiary
                  : theme.colorScheme.onPrimary,
            ),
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

class _ClosestMapBanner extends StatelessWidget {
  const _ClosestMapBanner({
    required this.nearby,
    required this.onOpenDetails,
    required this.onFocus,
  });

  final NearbyBar nearby;
  final VoidCallback onOpenDetails;
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 3,
      child: InkWell(
        onTap: onOpenDetails,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: theme.colorScheme.tertiary,
                foregroundColor: theme.colorScheme.onTertiary,
                child: const Icon(Icons.star_rounded, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.closestBarOutsideZoneMap,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${l10n.barDisplayName(nearby.bar)} · ${l10n.formatDistance(nearby.distanceMeters)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.showOnMapTooltip,
                icon: const Icon(Icons.center_focus_strong),
                onPressed: onFocus,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserPositionDot extends StatelessWidget {
  const _UserPositionDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.25),
        shape: BoxShape.circle,
      ),
      padding: const EdgeInsets.all(4),
      child: Container(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
      ),
    );
  }
}
