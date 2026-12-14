import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/geo.dart';
import '../../../../core/utils/launcher.dart';
import '../../domain/bar.dart';
import '../bars_controller.dart';

/// Vue carte interactive des bars à proximité (fond OpenStreetMap).
class BarMapView extends StatefulWidget {
  const BarMapView({
    super.key,
    required this.controller,
    required this.onBarTap,
    this.tileProvider,
  });

  final BarsController controller;
  final ValueChanged<NearbyBar> onBarTap;

  /// Optionnel : permet d'injecter un fournisseur de tuiles dans les tests.
  final TileProvider? tileProvider;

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
    return 12.2;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = widget.controller;
    final searchCenter = controller.searchCenter;
    final userPosition = controller.userPosition;

    // On place les bars avec prix en dernier afin qu'ils s'affichent au-dessus.
    final orderedBars = [...controller.bars]..sort((a, b) {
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
            minZoom: 5,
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
            MarkerLayer(
              markers: [
                if (userPosition != null)
                  Marker(
                    point: userPosition,
                    width: 24,
                    height: 24,
                    child: _UserPositionDot(color: theme.colorScheme.primary),
                  ),
                for (final nearby in orderedBars) _barMarker(theme, nearby),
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
                label: const Text('Chercher dans cette zone'),
              ),
            ),
          ),
      ],
    );
  }

  Marker _barMarker(ThemeData theme, NearbyBar nearby) {
    final price = nearby.price;
    if (price != null) {
      final bg = price.isUserPrice
          ? theme.colorScheme.secondary
          : theme.colorScheme.tertiary;
      final fg = price.isUserPrice
          ? theme.colorScheme.onSecondary
          : theme.colorScheme.onTertiary;
      return Marker(
        point: nearby.bar.position,
        width: 84,
        height: 36,
        child: GestureDetector(
          onTap: () => widget.onBarTap(nearby),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40000000),
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                formatEuro(price.amount),
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  color: fg,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Marker(
      point: nearby.bar.position,
      width: 36,
      height: 36,
      child: GestureDetector(
        onTap: () => widget.onBarTap(nearby),
        child: Center(
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x40000000),
                  blurRadius: 4,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              _iconFor(nearby.bar.category),
              size: 16,
              color: theme.colorScheme.onPrimary,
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
