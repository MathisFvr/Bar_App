import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app_dependencies.dart';
import '../../../core/config/app_config.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/launcher.dart';
import '../../compass/presentation/bar_compass_view.dart';
import '../../location/location_service.dart';
import 'bar_details_sheet.dart';
import 'bars_controller.dart';
import 'widgets/bar_list_view.dart';
import 'widgets/bar_map_view.dart';

/// Écran principal : liste et carte des bars à proximité.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.dependencies});

  final AppDependencies dependencies;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final BarsController _controller;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _controller = BarsController(
      repository: widget.dependencies.barRepository,
      locationService: widget.dependencies.locationService,
      priceStore: widget.dependencies.priceStore,
    );
    unawaited(_controller.start());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _openDetails(NearbyBar nearby) {
    showBarDetails(
      context,
      nearby: nearby,
      priceStore: widget.dependencies.priceStore,
    );
  }

  void _showMap() => setState(() => _tabIndex = 1);

  void _showCompass() => setState(() => _tabIndex = 2);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Bars à proximité'),
            actions: [
              IconButton(
                tooltip: 'Me localiser',
                icon: const Icon(Icons.my_location),
                onPressed: _controller.isLocating
                    ? null
                    : () => unawaited(_controller.locateAndSearch()),
              ),
              IconButton(
                tooltip: 'Actualiser',
                icon: const Icon(Icons.refresh),
                onPressed: _controller.isBusy
                    ? null
                    : () => unawaited(_controller.refresh()),
              ),
              IconButton(
                tooltip: 'À propos',
                icon: const Icon(Icons.info_outline),
                onPressed: () => _showAbout(context),
              ),
            ],
          ),
          body: Column(
            children: [
              if (_tabIndex != 2) _RadiusSelector(controller: _controller),
              _StatusBanner(
                controller: _controller,
                locationService: widget.dependencies.locationService,
                onPickOnMap: _showMap,
              ),
              Expanded(
                child: IndexedStack(
                  index: _tabIndex,
                  children: [
                    BarListView(
                      controller: _controller,
                      onBarTap: _openDetails,
                      onPickOnMap: _showMap,
                      onOpenCompass: _showCompass,
                    ),
                    BarMapView(
                      controller: _controller,
                      onBarTap: _openDetails,
                      tileProvider: widget.dependencies.tileProvider,
                    ),
                    BarCompassView(
                      controller: _controller,
                      locationService: widget.dependencies.locationService,
                      compassService: widget.dependencies.compassService,
                      onBarTap: _openDetails,
                      onPickOnMap: _showMap,
                      isActive: _tabIndex == 2,
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: (index) => setState(() => _tabIndex = index),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.list_alt_outlined),
                selectedIcon: Icon(Icons.list_alt),
                label: 'Liste',
              ),
              NavigationDestination(
                icon: Icon(Icons.map_outlined),
                selectedIcon: Icon(Icons.map),
                label: 'Carte',
              ),
              NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore),
                label: 'Boussole',
              ),
            ],
          ),
        );
      },
    );
  }

  void _showAbout(BuildContext context) {
    final priceStore = widget.dependencies.priceStore;
    final isSharedEnabled = priceStore.isRemoteEnabled;
    final pricesDescription = isSharedEnabled
        ? 'Prix : partagés par la communauté (Firebase) et complétés par '
            'OpenStreetMap lorsqu\'ils sont renseignés.'
        : 'Prix : affichés lorsqu\'ils sont renseignés dans OpenStreetMap, '
            'ou lorsque vous les avez notés vous-même (enregistrés uniquement '
            'sur votre téléphone).';
    final statusLines = <String>[
      if (isSharedEnabled)
        'Synchronisation Firebase : active (${AppConfig.firebaseProjectId.isEmpty ? 'personnalisée' : AppConfig.firebaseProjectId})',
      if (priceStore.pendingSyncCount > 0)
        'En attente de partage : ${priceStore.pendingSyncCount}',
      if (priceStore.lastSyncError != null)
        'Dernière erreur de synchro : ${priceStore.lastSyncError}',
    ];
    final statusBlock =
        statusLines.isEmpty ? '' : '\n\n${statusLines.join('\n')}';

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppConfig.appName),
        content: SingleChildScrollView(
          child: Text(
            'Trouve les bars, pubs et biergartens les plus proches '
            '(${AppConfig.supportedCountriesLabel}).\n\n'
            'Données : © contributeurs OpenStreetMap (licence ODbL).\n\n'
            '$pricesDescription$statusBlock',
          ),
        ),
        actions: [
          if (isSharedEnabled && priceStore.pendingSyncCount > 0)
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                unawaited(priceStore.syncPending());
              },
              child: const Text('Synchroniser'),
            ),
          TextButton(
            onPressed: () => openExternal(
              Uri.parse('https://www.openstreetmap.org/copyright'),
            ),
            child: const Text('Licence OSM'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }
}

class _RadiusSelector extends StatelessWidget {
  const _RadiusSelector({required this.controller});

  final BarsController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          const Icon(Icons.radar, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 6),
                ),
              ),
              segments: [
                for (final radius in AppConfig.radiusOptionsMeters)
                  ButtonSegment<int>(
                    value: radius,
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(formatRadius(radius), maxLines: 1),
                    ),
                  ),
              ],
              selected: {controller.radiusMeters},
              onSelectionChanged: (selection) =>
                  controller.setRadius(selection.first),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.controller,
    required this.locationService,
    required this.onPickOnMap,
  });

  final BarsController controller;
  final LocationService locationService;
  final VoidCallback onPickOnMap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (controller.isLocating) {
      return const _InfoLine(
        icon: Icons.gps_fixed,
        text: 'Localisation en cours…',
        showProgress: true,
      );
    }

    final issue = controller.locationIssue;
    if (issue != null) {
      return Card(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        color: theme.colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _locationMessage(issue),
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: onPickOnMap,
                    child: const Text('Choisir sur la carte'),
                  ),
                  if (issue == LocationIssue.serviceDisabled)
                    TextButton(
                      onPressed: locationService.openLocationSettings,
                      child: const Text('Activer'),
                    ),
                  if (issue == LocationIssue.permissionDeniedForever)
                    TextButton(
                      onPressed: locationService.openAppSettings,
                      child: const Text('Réglages'),
                    ),
                  TextButton(
                    onPressed: () => unawaited(controller.locateAndSearch()),
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (controller.isRefining) {
      return const _InfoLine(
        icon: Icons.travel_explore,
        text: 'Premiers résultats affichés, recherche complète en cours…',
        showProgress: true,
      );
    }

    if (controller.isDegraded) {
      return _InfoLine(
        icon: Icons.warning_amber_rounded,
        text: 'Serveur principal saturé : liste peut-être incomplète.',
        action: TextButton(
          onPressed: () => unawaited(controller.refresh()),
          child: const Text('Réessayer'),
        ),
      );
    }

    if (controller.isClosestDegraded) {
      return _InfoLine(
        icon: Icons.warning_amber_rounded,
        text: 'Serveur principal saturé : un bar plus proche pourrait exister.',
        action: TextButton(
          onPressed: () => unawaited(controller.refresh()),
          child: const Text('Réessayer'),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  static String _locationMessage(LocationIssue issue) => switch (issue) {
        LocationIssue.serviceDisabled =>
          'La localisation du téléphone est désactivée.',
        LocationIssue.permissionDenied =>
          'L\'accès à la position a été refusé. Il est nécessaire pour '
              'trouver les bars autour de vous.',
        LocationIssue.permissionDeniedForever =>
          'L\'accès à la position est bloqué. Autorisez-le dans les réglages '
              'de l\'application.',
        LocationIssue.unavailable =>
          'Position introuvable pour le moment (signal GPS faible ?).',
      };
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.icon,
    required this.text,
    this.showProgress = false,
    this.action,
  });

  final IconData icon;
  final String text;
  final bool showProgress;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
              ?action,
            ],
          ),
        ),
        if (showProgress) const LinearProgressIndicator(minHeight: 2),
      ],
    );
  }
}
