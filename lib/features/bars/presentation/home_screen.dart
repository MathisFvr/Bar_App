import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app_dependencies.dart';
import '../../../core/config/app_config.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/utils/launcher.dart';
import '../../compass/presentation/bar_compass_view.dart';
import '../../location/location_service.dart';
import '../../settings/presentation/settings_view.dart';
import 'bar_details_sheet.dart';
import 'bars_controller.dart';
import 'widgets/bar_list_view.dart';
import 'widgets/bar_map_view.dart';

/// Écran principal : liste et carte des bars à proximité.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.dependencies});

  static const Key searchFieldKey = Key('bar_search_field');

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
      exchangeRates: widget.dependencies.exchangeRates,
    );
    unawaited(_controller.start());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _openDetails(NearbyBar nearby) {
    FocusManager.instance.primaryFocus?.unfocus();
    showBarDetails(
      context,
      nearby: nearby,
      priceStore: widget.dependencies.priceStore,
      preferredCurrency: widget.dependencies.settingsStore.preferredCurrency,
      exchangeRates: widget.dependencies.exchangeRates,
    );
  }

  void _selectTab(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tabIndex = index);
  }

  void _showMap() => _selectTab(1);

  void _showCompass() => _selectTab(2);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isSettingsTab = _tabIndex == 3;

    return ListenableBuilder(
      listenable: Listenable.merge([
        _controller,
        widget.dependencies.settingsStore,
        widget.dependencies.exchangeRates,
      ]),
      builder: (context, _) {
        final preferredCurrency =
            widget.dependencies.settingsStore.preferredCurrency;
        final exchangeRates = widget.dependencies.exchangeRates;
        return Scaffold(
          appBar: AppBar(
            title: Text(isSettingsTab ? l10n.settingsTitle : l10n.homeTitle),
            actions: isSettingsTab
                ? null
                : [
                    IconButton(
                      tooltip: l10n.locateMeTooltip,
                      icon: const Icon(Icons.my_location),
                      onPressed: _controller.isLocating
                          ? null
                          : () => unawaited(_controller.locateAndSearch()),
                    ),
                    IconButton(
                      tooltip: l10n.refreshTooltip,
                      icon: const Icon(Icons.refresh),
                      onPressed: _controller.isBusy
                          ? null
                          : () => unawaited(_controller.refresh()),
                    ),
                    IconButton(
                      tooltip: l10n.aboutTooltip,
                      icon: const Icon(Icons.info_outline),
                      onPressed: () => _showAbout(context),
                    ),
                  ],
          ),
          body: Column(
            children: [
              if (_tabIndex < 2) _RadiusSelector(controller: _controller),
              if (_tabIndex < 2 &&
                  (_controller.totalFound > 0 || _controller.hasSearchQuery))
                _BarSearchField(controller: _controller),
              if (!isSettingsTab)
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
                      preferredCurrency: preferredCurrency,
                      exchangeRates: exchangeRates,
                    ),
                    BarMapView(
                      controller: _controller,
                      onBarTap: _openDetails,
                      tileProvider: widget.dependencies.tileProvider,
                      preferredCurrency: preferredCurrency,
                      exchangeRates: exchangeRates,
                    ),
                    BarCompassView(
                      controller: _controller,
                      locationService: widget.dependencies.locationService,
                      compassService: widget.dependencies.compassService,
                      onBarTap: _openDetails,
                      onPickOnMap: _showMap,
                      isActive: _tabIndex == 2,
                      preferredCurrency: preferredCurrency,
                      exchangeRates: exchangeRates,
                    ),
                    SettingsView(
                      settingsStore: widget.dependencies.settingsStore,
                      onShowAbout: () => _showAbout(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: _selectTab,
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.list_alt_outlined),
                selectedIcon: const Icon(Icons.list_alt),
                label: l10n.tabList,
              ),
              NavigationDestination(
                icon: const Icon(Icons.map_outlined),
                selectedIcon: const Icon(Icons.map),
                label: l10n.tabMap,
              ),
              NavigationDestination(
                icon: const Icon(Icons.explore_outlined),
                selectedIcon: const Icon(Icons.explore),
                label: l10n.tabCompass,
              ),
              NavigationDestination(
                icon: const Icon(Icons.settings_outlined),
                selectedIcon: const Icon(Icons.settings),
                label: l10n.tabSettings,
              ),
            ],
          ),
        );
      },
    );
  }

  void _showAbout(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final priceStore = widget.dependencies.priceStore;
    final isSharedEnabled = priceStore.isRemoteEnabled;
    final projectLabel = AppConfig.firebaseProjectId.isEmpty
        ? l10n.customFirebaseProject
        : AppConfig.firebaseProjectId;
    final statusLines = <String>[
      if (isSharedEnabled) l10n.aboutFirebaseActive(projectLabel),
      if (priceStore.pendingSyncCount > 0)
        l10n.aboutPendingSync(priceStore.pendingSyncCount),
      if (priceStore.lastSyncError != null)
        l10n.aboutLastSyncError(priceStore.lastSyncError!),
    ];
    final statusBlock =
        statusLines.isEmpty ? '' : '\n\n${statusLines.join('\n')}';

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppConfig.appName),
        content: SingleChildScrollView(
          child: Text(
            l10n.aboutBody(
              isSharedEnabled: isSharedEnabled,
              statusBlock: statusBlock,
            ),
          ),
        ),
        actions: [
          if (isSharedEnabled && priceStore.pendingSyncCount > 0)
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                unawaited(priceStore.syncPending());
              },
              child: Text(l10n.syncAction),
            ),
          TextButton(
            onPressed: () => openExternal(
              Uri.parse('https://www.openstreetmap.org/copyright'),
            ),
            child: Text(l10n.osmLicense),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.close),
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
    final l10n = AppLocalizations.of(context);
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
                      child: Text(l10n.formatRadius(radius), maxLines: 1),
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

class _BarSearchField extends StatefulWidget {
  const _BarSearchField({required this.controller});

  final BarsController controller;

  @override
  State<_BarSearchField> createState() => _BarSearchFieldState();
}

class _BarSearchFieldState extends State<_BarSearchField> {
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _textController =
        TextEditingController(text: widget.controller.searchQuery);
    widget.controller.addListener(_syncFromController);
  }

  @override
  void didUpdateWidget(covariant _BarSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncFromController);
      widget.controller.addListener(_syncFromController);
      _syncFromController();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFromController);
    _textController.dispose();
    super.dispose();
  }

  void _syncFromController() {
    final query = widget.controller.searchQuery;
    if (_textController.text != query) {
      _textController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final hasText = widget.controller.searchQuery.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: TextField(
        key: HomeScreen.searchFieldKey,
        controller: _textController,
        textInputAction: TextInputAction.search,
        onChanged: widget.controller.setSearchQuery,
        onSubmitted: (_) => FocusScope.of(context).unfocus(),
        decoration: InputDecoration(
          hintText: l10n.searchHint,
          isDense: true,
          filled: true,
          fillColor: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.55,
          ),
          prefixIcon: const Icon(Icons.search, size: 20),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 40,
          ),
          suffixIcon: hasText
              ? IconButton(
                  tooltip: l10n.clearSearch,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    widget.controller.clearSearchQuery();
                    FocusScope.of(context).unfocus();
                  },
                )
              : null,
          suffixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 40,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide.none,
          ),
        ),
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
    final l10n = AppLocalizations.of(context);

    if (controller.isLocating) {
      return _InfoLine(
        icon: Icons.gps_fixed,
        text: l10n.locatingInProgress,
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
                l10n.locationIssueMessage(issue),
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: onPickOnMap,
                    child: Text(l10n.pickOnMap),
                  ),
                  if (issue == LocationIssue.serviceDisabled)
                    TextButton(
                      onPressed: locationService.openLocationSettings,
                      child: Text(l10n.enable),
                    ),
                  if (issue == LocationIssue.permissionDeniedForever)
                    TextButton(
                      onPressed: locationService.openAppSettings,
                      child: Text(l10n.deviceSettings),
                    ),
                  TextButton(
                    onPressed: () => unawaited(controller.locateAndSearch()),
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (controller.isRefining) {
      return _InfoLine(
        icon: Icons.travel_explore,
        text: l10n.refiningResults,
        showProgress: true,
      );
    }

    if (controller.isDegraded) {
      return _InfoLine(
        icon: Icons.warning_amber_rounded,
        text: l10n.degradedListWarning,
        action: TextButton(
          onPressed: () => unawaited(controller.refresh()),
          child: Text(l10n.retry),
        ),
      );
    }

    if (controller.isClosestDegraded) {
      return _InfoLine(
        icon: Icons.warning_amber_rounded,
        text: l10n.degradedClosestWarning,
        action: TextButton(
          onPressed: () => unawaited(controller.refresh()),
          child: Text(l10n.retry),
        ),
      );
    }

    return const SizedBox.shrink();
  }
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
