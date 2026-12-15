import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/launcher.dart';
import '../../domain/bar.dart';
import '../bars_controller.dart';

/// Liste des bars : met d'abord en avant le bar le plus proche (quelle que
/// soit la distance), puis les autres bars présents dans la zone choisie.
class BarListView extends StatelessWidget {
  const BarListView({
    super.key,
    required this.controller,
    required this.onBarTap,
    required this.onPickOnMap,
    this.onOpenCompass,
  });

  final BarsController controller;
  final ValueChanged<NearbyBar> onBarTap;
  final VoidCallback onPickOnMap;
  final VoidCallback? onOpenCompass;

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

    if (controller.hasSearchQuery) {
      final filtered = controller.filteredBars;
      final itemCount = 1 + (filtered.isEmpty ? 1 : filtered.length);
      return RefreshIndicator(
        onRefresh: controller.refresh,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
          itemCount: itemCount,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchResultsHeader(controller: controller),
              );
            }
            if (filtered.isEmpty) {
              return _NoSearchResultsCard(controller: controller);
            }
            final nearby = filtered[index - 1];
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _BarTile(
                nearby: nearby,
                onTap: () => onBarTap(nearby),
              ),
            );
          },
        ),
      );
    }

    final otherBars = controller.otherBars;
    final hasOtherBars = otherBars.isNotEmpty;
    // 0: section "Le bar le plus proche"
    // 1: en-tête "Autres bars dans la zone"
    // 2+: les autres bars de la zone (ou carte vide de zone)
    final itemCount = 2 + (hasOtherBars ? otherBars.length : 1);

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
        itemCount: itemCount,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _ClosestBarSection(
              controller: controller,
              onBarTap: onBarTap,
              onOpenCompass: onOpenCompass,
            );
          }
          if (index == 1) {
            return Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 8),
              child: _ZoneBarsHeader(controller: controller),
            );
          }
          if (!hasOtherBars) {
            return _EmptyZoneCard(
              controller: controller,
              onPickOnMap: onPickOnMap,
            );
          }
          final nearby = otherBars[index - 2];
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _BarTile(
              nearby: nearby,
              onTap: () => onBarTap(nearby),
            ),
          );
        },
      ),
    );
  }
}

class _ClosestBarSection extends StatelessWidget {
  const _ClosestBarSection({
    required this.controller,
    required this.onBarTap,
    this.onOpenCompass,
  });

  final BarsController controller;
  final ValueChanged<NearbyBar> onBarTap;
  final VoidCallback? onOpenCompass;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final closest = controller.closestBar;
    final isOutsideZone = controller.isClosestOutsideZone;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Icon(
                Icons.near_me,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Le bar le plus proche',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isOutsideZone)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Hors zone (${formatRadius(controller.radiusMeters)})',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onTertiaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (closest != null)
          _ClosestBarCard(
            nearby: closest,
            isOutsideZone: isOutsideZone,
            radiusMeters: controller.radiusMeters,
            isRefining: controller.isSearchingClosest,
            onTap: () => onBarTap(closest),
            onOpenCompass: onOpenCompass,
          )
        else if (controller.isSearchingClosest)
          _ClosestSearchingCard(
            radiusMeters: controller.radiusMeters,
            probedRadiusMeters: controller.closestSearchRadiusMeters,
          )
        else if (controller.closestSearchError != null)
          Card(
            margin: EdgeInsets.zero,
            color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.wifi_off_rounded,
                    size: 20,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      controller.closestSearchError!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () => unawaited(controller.retryClosestSearch()),
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            ),
          )
        else
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.local_bar_outlined,
                    size: 20,
                    color: theme.colorScheme.outline,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Aucun bar trouvé en ${AppConfig.supportedCountriesLabel} '
                      'autour de ce point.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ClosestBarCard extends StatelessWidget {
  const _ClosestBarCard({
    required this.nearby,
    required this.isOutsideZone,
    required this.radiusMeters,
    required this.isRefining,
    required this.onTap,
    this.onOpenCompass,
  });

  final NearbyBar nearby;
  final bool isOutsideZone;
  final int radiusMeters;
  final bool isRefining;
  final VoidCallback onTap;
  final VoidCallback? onOpenCompass;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bar = nearby.bar;
    final price = nearby.price;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    child: Icon(_categoryIcon(bar.category), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bar.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _subtitle(bar),
                          maxLines: 2,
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
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          formatDistance(nearby.distanceMeters),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (price != null) ...[
                        const SizedBox(height: 6),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 8, 6),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  runSpacing: 2,
                  children: [
                    Text(
                      isOutsideZone
                          ? 'Au-delà du rayon de ${formatRadius(radiusMeters)}'
                          : 'Distance la plus courte',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onOpenCompass != null)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: onOpenCompass,
                            icon: const Icon(Icons.explore_outlined, size: 16),
                            label: const Text('Guider'),
                          ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () async {
                            final ok =
                                await openDirections(bar.position, bar.name);
                            if (!ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Impossible d\'ouvrir l\'itinéraire.',
                                  ),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.directions, size: 16),
                          label: const Text('Itinéraire'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (isRefining) const LinearProgressIndicator(minHeight: 2),
          ],
        ),
      ),
    );
  }
}

class _ClosestSearchingCard extends StatelessWidget {
  const _ClosestSearchingCard({
    required this.radiusMeters,
    required this.probedRadiusMeters,
  });

  final int radiusMeters;
  final int? probedRadiusMeters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = switch (probedRadiusMeters) {
      null => '',
      final r when r >= AppConfig.globalFallbackRadiusMeters =>
        ' en ${AppConfig.supportedCountriesLabel}',
      final r => ' (jusqu\'à ${formatRadius(r)})',
    };

    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Aucun bar dans ${formatRadius(radiusMeters)}. '
                'Recherche du bar le plus proche$scope…',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchResultsHeader extends StatelessWidget {
  const _SearchResultsHeader({required this.controller});

  final BarsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final displayed = controller.filteredBars.length;
    final total = controller.filteredTotalCount;
    final radiusLabel = formatRadius(controller.radiusMeters);

    final String subtitle;
    if (displayed == 0) {
      subtitle = 'Aucun résultat · $radiusLabel';
    } else if (total > displayed) {
      subtitle = '$displayed affichés sur $total résultats · $radiusLabel';
    } else {
      final count = displayed == 1 ? '1 résultat' : '$displayed résultats';
      subtitle = '$count · $radiusLabel';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Résultats dans le secteur',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (displayed > 1)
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

class _NoSearchResultsCard extends StatelessWidget {
  const _NoSearchResultsCard({required this.controller});

  final BarsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = controller.searchQuery.trim();
    final radiusLabel = formatRadius(controller.radiusMeters);
    int? nextRadius;
    for (final radius in AppConfig.radiusOptionsMeters) {
      if (radius > controller.radiusMeters) {
        nextRadius = radius;
        break;
      }
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 36,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 10),
            Text(
              'Aucun bar trouvé pour « $query » dans un rayon de $radiusLabel.',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: controller.clearSearchQuery,
                  icon: const Icon(Icons.close),
                  label: const Text('Effacer la recherche'),
                ),
                if (nextRadius != null)
                  OutlinedButton.icon(
                    onPressed: () => controller.setRadius(nextRadius!),
                    icon: const Icon(Icons.radar),
                    label: Text('Élargir à ${formatRadius(nextRadius)}'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoneBarsHeader extends StatelessWidget {
  const _ZoneBarsHeader({required this.controller});

  final BarsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final otherDisplayed = controller.otherBars.length;
    final totalOther = controller.totalOtherFound;
    final radiusLabel = formatRadius(controller.radiusMeters);

    final title = controller.isSearchAroundUser
        ? 'Autres bars autour de vous'
        : 'Autres bars dans la zone';

    final String subtitle;
    if (otherDisplayed == 0) {
      subtitle = 'Rayon de $radiusLabel';
    } else if (totalOther > otherDisplayed) {
      subtitle = '$otherDisplayed affichés sur $totalOther · $radiusLabel';
    } else {
      final count =
          otherDisplayed == 1 ? '1 autre bar' : '$otherDisplayed autres bars';
      subtitle = '$count · $radiusLabel';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (otherDisplayed > 0)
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

class _EmptyZoneCard extends StatelessWidget {
  const _EmptyZoneCard({
    required this.controller,
    required this.onPickOnMap,
  });

  final BarsController controller;
  final VoidCallback onPickOnMap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suggestedRadius = _suggestedNextRadius(controller);
    final hasClosestInZone = controller.bars.isNotEmpty;
    final radiusLabel = formatRadius(controller.radiusMeters);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.local_bar_outlined,
              size: 36,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 10),
            Text(
              hasClosestInZone
                  ? 'Aucun autre bar dans un rayon de $radiusLabel.'
                  : 'Aucun bar dans un rayon de $radiusLabel.',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Couverture : ${AppConfig.supportedCountriesLabel}.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (suggestedRadius != null)
                  FilledButton.tonalIcon(
                    onPressed: () => controller.setRadius(suggestedRadius),
                    icon: const Icon(Icons.radar),
                    label: Text('Élargir à ${formatRadius(suggestedRadius)}'),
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
      ),
    );
  }

  static int? _suggestedNextRadius(BarsController controller) {
    final maxRadius = AppConfig.radiusOptionsMeters.last;
    if (controller.radiusMeters >= maxRadius) return null;

    final closest = controller.closestBar;
    if (controller.isClosestOutsideZone && closest != null) {
      if (closest.distanceMeters > maxRadius) return null;
      for (final radius in AppConfig.radiusOptionsMeters) {
        if (radius > controller.radiusMeters &&
            radius >= closest.distanceMeters) {
          return radius;
        }
      }
      return maxRadius;
    }

    for (final radius in AppConfig.radiusOptionsMeters) {
      if (radius > controller.radiusMeters) return radius;
    }
    return null;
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
}

IconData _categoryIcon(BarCategory category) => switch (category) {
      BarCategory.bar => Icons.local_bar,
      BarCategory.pub => Icons.sports_bar,
      BarCategory.biergarten => Icons.deck,
    };

String _subtitle(Bar bar) {
  final address = bar.address;
  if (address == null || address.isEmpty) return bar.category.label;
  return '${bar.category.label} · $address';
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
