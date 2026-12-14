import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/bar.dart';
import '../bars_controller.dart';

/// Liste des bars à proximité, triables par distance ou par prix.
class BarListView extends StatelessWidget {
  const BarListView({
    super.key,
    required this.controller,
    required this.onBarTap,
    required this.onPickOnMap,
  });

  final BarsController controller;
  final ValueChanged<NearbyBar> onBarTap;
  final VoidCallback onPickOnMap;

  static const LatLng _parisCenter = LatLng(48.8566, 2.3522);
  static const LatLng _dublinCenter = LatLng(53.3498, -6.2603);

  @override
  Widget build(BuildContext context) {
    final bars = controller.bars;

    if (controller.status == SearchStatus.loading ||
        (bars.isEmpty && (controller.isLocating || controller.isRefining))) {
      return const _CenteredMessage(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Recherche des bars à proximité…'),
          ],
        ),
      );
    }

    if (controller.status == SearchStatus.error) {
      return _CenteredMessage(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              controller.errorMessage ??
                  'Impossible de récupérer les bars pour le moment.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => unawaited(controller.refresh()),
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      );
    }

    if (controller.status == SearchStatus.idle) {
      return _IdleFallback(
        controller: controller,
        onPickOnMap: onPickOnMap,
        onQuickCity: (center) => unawaited(controller.search(center)),
      );
    }

    if (bars.isEmpty) {
      final maxRadius = AppConfig.radiusOptionsMeters.last;
      final nextRadius = AppConfig.radiusOptionsMeters.firstWhere(
        (r) => r > controller.radiusMeters,
        orElse: () => maxRadius,
      );
      return _CenteredMessage(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.local_bar_outlined,
              size: 48,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              'Aucun bar trouvé dans un rayon de '
              '${formatRadius(controller.radiusMeters)}.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Couverture : ${AppConfig.supportedCountriesLabel}.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (controller.radiusMeters < maxRadius)
                  FilledButton.icon(
                    onPressed: () => controller.setRadius(nextRadius),
                    icon: const Icon(Icons.radar),
                    label: Text('Élargir à ${formatRadius(nextRadius)}'),
                  ),
                OutlinedButton.icon(
                  onPressed: onPickOnMap,
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Choisir sur la carte'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        _ListHeader(controller: controller),
        Expanded(
          child: RefreshIndicator(
            onRefresh: controller.refresh,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
              itemCount: bars.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) => _BarTile(
                nearby: bars[index],
                onTap: () => onBarTap(bars[index]),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _IdleFallback extends StatelessWidget {
  const _IdleFallback({
    required this.controller,
    required this.onPickOnMap,
    required this.onQuickCity,
  });

  final BarsController controller;
  final VoidCallback onPickOnMap;
  final ValueChanged<LatLng> onQuickCity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _CenteredMessage(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.location_searching,
            size: 48,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            'Où souhaitez-vous chercher ?',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Activez la localisation ou sélectionnez un lieu en '
            '${AppConfig.supportedCountriesLabel}.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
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
                label: const Text('Me localiser'),
              ),
              OutlinedButton.icon(
                onPressed: onPickOnMap,
                icon: const Icon(Icons.map_outlined),
                label: const Text('Carte'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              ActionChip(
                avatar: const Icon(Icons.place_outlined, size: 16),
                label: const Text('Paris'),
                onPressed: () => onQuickCity(BarListView._parisCenter),
              ),
              ActionChip(
                avatar: const Icon(Icons.place_outlined, size: 16),
                label: const Text('Dublin'),
                onPressed: () => onQuickCity(BarListView._dublinCenter),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ListHeader extends StatelessWidget {
  const _ListHeader({required this.controller});

  final BarsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final displayed = controller.bars.length;
    final total = controller.totalFound;
    final countLabel = total > displayed
        ? '$displayed bars affichés sur $total'
        : displayed == 1
            ? '1 bar'
            : '$displayed bars';
    final areaLabel =
        controller.isSearchAroundUser ? 'autour de vous' : 'dans cette zone';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$countLabel $areaLabel',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SegmentedButton<SortMode>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: const [
              ButtonSegment<SortMode>(
                value: SortMode.distance,
                label: Text('Distance'),
              ),
              ButtonSegment<SortMode>(
                value: SortMode.price,
                label: Text('Prix'),
              ),
            ],
            selected: {controller.sortMode},
            onSelectionChanged: (selection) =>
                controller.setSortMode(selection.first),
          ),
        ],
      ),
    );
  }
}

class _BarTile extends StatelessWidget {
  const _BarTile({required this.nearby, required this.onTap});

  final NearbyBar nearby;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bar = nearby.bar;
    final price = nearby.price;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
                child: Icon(_categoryIcon(bar.category), size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bar.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _subtitle(bar),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (bar.happyHours != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.celebration_outlined,
                            size: 14,
                            color: theme.colorScheme.tertiary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Happy hour : ${bar.happyHours}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.tertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatDistance(nearby.distanceMeters),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  if (price != null) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: price.isUserPrice
                            ? theme.colorScheme.secondaryContainer
                            : theme.colorScheme.tertiaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        price.display,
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
            ],
          ),
        ),
      ),
    );
  }

  static IconData _categoryIcon(BarCategory category) => switch (category) {
        BarCategory.bar => Icons.local_bar,
        BarCategory.pub => Icons.sports_bar,
        BarCategory.biergarten => Icons.deck,
      };

  static String _subtitle(Bar bar) {
    final address = bar.address;
    if (address == null || address.isEmpty) return bar.category.label;
    return '${bar.category.label} · $address';
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: child,
      ),
    );
  }
}
