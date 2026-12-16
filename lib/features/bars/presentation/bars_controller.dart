import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/geo.dart';
import '../../location/location_service.dart';
import '../../prices/data/exchange_rate_service.dart';
import '../../prices/data/user_price_store.dart';
import '../../prices/domain/price_highlight.dart';
import '../data/bar_repository.dart';
import '../domain/bar.dart';

enum SortMode { distance, price }

enum SearchStatus { idle, loading, loaded, error }

/// Un bar et sa distance au point de recherche.
class NearbyBar {
  const NearbyBar({
    required this.bar,
    required this.distanceMeters,
    this.price,
  });

  final Bar bar;
  final double distanceMeters;
  final PriceHighlight? price;
}

/// État de l'écran principal : position, recherche, tri.
class BarsController extends ChangeNotifier {
  BarsController({
    required this._repository,
    required this._locationService,
    required this._priceStore,
    this._exchangeRates,
  }) {
    _priceStore.addListener(_onPricesChanged);
    _exchangeRates?.addListener(_onPricesChanged);
  }

  final BarRepository _repository;
  final LocationService _locationService;
  final UserPriceStore _priceStore;
  final ExchangeRateStore? _exchangeRates;

  LatLng? _userPosition;
  LatLng _searchCenter = AppConfig.defaultCenter;
  bool _usingUserLocation = false;
  int _radiusMeters = AppConfig.defaultRadiusMeters;
  SortMode _sortMode = SortMode.distance;
  String _searchQuery = '';
  SearchStatus _status = SearchStatus.idle;
  bool _isLocating = false;
  bool _isRefining = false;
  bool _isRefreshingPrices = false;
  bool _isDegraded = false;
  bool _isSearchingClosest = false;
  bool _isClosestDegraded = false;
  int? _closestSearchRadiusMeters;
  LocationIssue? _locationIssue;
  String? _errorMessage;
  String? _closestSearchError;
  List<Bar> _results = const [];
  Bar? _closestOutsideZone;
  _ComputedBars? _viewCache;
  int _generation = 0;
  bool _disposed = false;

  LatLng? get userPosition => _userPosition;
  LatLng get searchCenter => _searchCenter;
  int get radiusMeters => _radiusMeters;
  SortMode get sortMode => _sortMode;
  String get searchQuery => _searchQuery;
  bool get hasSearchQuery => _searchQuery.trim().isNotEmpty;
  SearchStatus get status => _status;
  bool get isLocating => _isLocating;

  /// Des résultats provisoires sont affichés, d'autres peuvent arriver.
  bool get isRefining => _isRefining;

  /// Seule la source de secours a répondu : liste possiblement incomplète.
  bool get isDegraded => _isDegraded;

  /// `true` pendant la recherche élargie du bar le plus proche (quand aucun
  /// bar n'a été trouvé dans le rayon sélectionné).
  bool get isSearchingClosest => _isSearchingClosest;

  /// Rayon actuellement sondé par la recherche élargie du bar le plus proche.
  int? get closestSearchRadiusMeters => _closestSearchRadiusMeters;

  /// `true` si le bar le plus proche hors zone provient uniquement de la
  /// source rapide.
  bool get isClosestDegraded => _isClosestDegraded;

  LocationIssue? get locationIssue => _locationIssue;
  String? get errorMessage => _errorMessage;
  String? get closestSearchError => _closestSearchError;
  bool get isBusy =>
      _isLocating ||
      _status == SearchStatus.loading ||
      _isRefining ||
      _isRefreshingPrices;

  /// Nombre total de bars trouvés dans la zone (avant limitation de
  /// l'affichage).
  int get totalFound => _results.length;

  /// Nombre total d'autres bars dans la zone (en dehors du bar le plus proche).
  int get totalOtherFound => _results.isEmpty ? 0 : _results.length - 1;

  /// `true` si la recherche est centrée sur la position de l'utilisateur.
  bool get isSearchAroundUser {
    final user = _userPosition;
    return user != null && distanceInMeters(user, _searchCenter) < 50;
  }

  /// Bars de la zone triés selon [sortMode], limités aux
  /// [AppConfig.maxDisplayedBars] plus proches.
  List<NearbyBar> get bars => _view.bars;

  /// Le bar le plus proche du point de recherche, quelle que soit la distance
  /// (dans la zone ou trouvé au-delà si la zone est vide).
  NearbyBar? get closestBar => _view.closestBar;

  /// Les autres bars dans la zone (hors [closestBar]), triés selon [sortMode].
  List<NearbyBar> get otherBars => _view.otherBars;

  /// Bars correspondant à [searchQuery] (ou [bars] si aucun filtre n'est actif),
  /// triés selon [sortMode] et limités à [AppConfig.maxDisplayedBars].
  List<NearbyBar> get filteredBars => _view.filteredBars;

  /// Nombre total de bars du secteur correspondant à [searchQuery] avant
  /// limitation de l'affichage.
  int get filteredTotalCount => _view.filteredTotalCount;

  /// `true` si [closestBar] a été trouvé en dehors du rayon sélectionné.
  bool get isClosestOutsideZone =>
      _results.isEmpty && _closestOutsideZone != null;

  /// `true` si la boussole utilise la position GPS en direct de l'utilisateur
  /// (plutôt qu'un point choisi manuellement sur la carte).
  bool get isCompassUsingLiveLocation =>
      _usingUserLocation && _userPosition != null;

  /// Position de référence utilisée par la boussole.
  LatLng get compassOrigin =>
      isCompassUsingLiveLocation ? _userPosition! : _searchCenter;

  /// Bar le plus proche par rapport à [compassOrigin] (actualisé en direct
  /// lorsque la position GPS évolue).
  NearbyBar? get compassTarget {
    final origin = compassOrigin;
    if (origin == _searchCenter) return closestBar;
    if (_results.isEmpty) {
      final remote = _closestOutsideZone;
      if (remote == null) return null;
      return NearbyBar(
        bar: remote,
        distanceMeters: distanceInMeters(origin, remote.position),
        price: highlightPrice(
          remote,
          _priceStore.pricesFor(remote.id),
          exchangeRates: _exchangeRates,
        ),
      );
    }
    var best = _results.first;
    var bestDistance = distanceInMeters(origin, best.position);
    for (var i = 1; i < _results.length; i++) {
      final candidate = _results[i];
      final distance = distanceInMeters(origin, candidate.position);
      if (distance < bestDistance) {
        best = candidate;
        bestDistance = distance;
      }
    }
    return NearbyBar(
      bar: best,
      distanceMeters: bestDistance,
      price: highlightPrice(
        best,
        _priceStore.pricesFor(best.id),
        exchangeRates: _exchangeRates,
      ),
    );
  }

  _ComputedBars get _view => _viewCache ??= _computeView();

  /// Point d'entrée au démarrage de l'application.
  Future<void> start() => locateAndSearch();

  /// Met à jour la position GPS en direct (sans relancer de recherche réseau)
  /// pour actualiser en continu la distance et le cap de la boussole.
  void updateUserPosition(LatLng position) {
    if (_disposed || _userPosition == position) return;
    _userPosition = position;
    _notify();
  }

  /// Localise l'utilisateur puis cherche les bars autour de lui.
  Future<void> locateAndSearch() async {
    _isLocating = true;
    _locationIssue = null;
    _notify();

    final result = await _locationService.currentPosition();
    if (_disposed) return;
    _isLocating = false;

    switch (result) {
      case LocationFound(:final position):
        _userPosition = position;
        _usingUserLocation = true;
        _notify();
        await _searchAt(position, fromUserLocation: true);
      case LocationFailed(:final issue):
        _locationIssue = issue;
        _notify();
    }
  }

  /// Cherche les bars autour de [center]. Si aucun bar n'existe dans le rayon
  /// sélectionné, élargit automatiquement la recherche pour trouver le bar le
  /// plus proche quelle que soit sa distance.
  Future<void> search(LatLng center) =>
      _searchAt(center, fromUserLocation: false);

  Future<void> _searchAt(
    LatLng center, {
    required bool fromUserLocation,
  }) async {
    final generation = ++_generation;
    _usingUserLocation = fromUserLocation;
    final cachedNow = _repository.cachedBarsWithin(center, _radiusMeters);
    final hasCoverage = _repository.hasCachedCoverage(center, _radiusMeters);
    // Lors d'une nouvelle tentative sur la même zone après un résultat
    // dégradé, on conserve les bars déjà affichés pendant le rechargement.
    final preservedBars = cachedNow.isNotEmpty
        ? cachedNow
        : (_isDegraded &&
                _results.isNotEmpty &&
                distanceInMeters(_searchCenter, center) < 50
            ? _results
            : const <Bar>[]);

    _searchCenter = center;
    _errorMessage = null;
    _isRefreshingPrices = false;
    _isDegraded = false;
    _isSearchingClosest = false;
    _isClosestDegraded = false;
    _closestSearchRadiusMeters = null;
    _closestSearchError = null;
    _closestOutsideZone = null;

    if (preservedBars.isNotEmpty) {
      _setResults(preservedBars);
      _status = SearchStatus.loaded;
      _isRefining = !hasCoverage;
    } else {
      _status = SearchStatus.loading;
      _isRefining = false;
      _setResults(const []);
    }
    _notify();

    try {
      await for (final update in _repository.search(center, _radiusMeters)) {
        if (_disposed || generation != _generation) return;
        _setResults(update.bars);
        _status = SearchStatus.loaded;
        _isRefining = !update.isComplete;
        _isDegraded = update.isDegraded;
        _notify();
        if (bars.isNotEmpty) {
          unawaited(_priceStore.syncBars(bars.map((item) => item.bar.id)));
        }
      }
    } catch (error) {
      if (_disposed || generation != _generation) return;
      debugPrint('Recherche impossible : $error');
      _status = SearchStatus.error;
      _isRefining = false;
      _errorMessage =
          'Impossible de récupérer les bars pour le moment. Vérifiez votre '
          'connexion internet puis réessayez.';
      _notify();
      return;
    }

    if (_disposed || generation != _generation) return;
    if (_results.isEmpty) {
      await _searchClosestOutsideZone(center, generation);
    }
  }

  /// Relance la recherche élargie du bar le plus proche en cas d'échec.
  Future<void> retryClosestSearch() async {
    if (_status != SearchStatus.loaded ||
        _results.isNotEmpty ||
        _isSearchingClosest) {
      return;
    }
    await _searchClosestOutsideZone(_searchCenter, _generation);
  }

  /// Actualise l'affichage en réutilisant les bars déjà mis en cache afin de
  /// ne pas relancer la recherche réseau sur toute la zone.
  ///
  /// Relance la recherche de bars uniquement si l'état précédent était en
  /// erreur, dégradé, non couvert par le cache, ou si [forceReloadBars] vaut
  /// `true`. Dans tous les cas, actualise les prix partagés.
  Future<void> refresh({bool forceReloadBars = false}) async {
    _priceStore.clearSyncCache();

    final needsBarReload = forceReloadBars ||
        _status == SearchStatus.error ||
        _status == SearchStatus.idle ||
        _isDegraded ||
        _isClosestDegraded ||
        !_repository.hasCachedCoverage(_searchCenter, _radiusMeters);

    if (needsBarReload) {
      if (forceReloadBars) {
        _repository.invalidateCoverage(_searchCenter, _radiusMeters);
      }
      await _searchAt(_searchCenter, fromUserLocation: _usingUserLocation);
      return;
    }

    final generation = _generation;
    final idsToSync = <String>{
      for (final item in bars) item.bar.id,
      if (_closestOutsideZone != null) _closestOutsideZone!.id,
    };
    _isRefreshingPrices = true;
    _notify();
    try {
      if (idsToSync.isNotEmpty) {
        await _priceStore.syncBars(idsToSync, force: true);
      } else {
        await _priceStore.syncPending();
      }
    } finally {
      if (!_disposed && generation == _generation) {
        _isRefreshingPrices = false;
        _notify();
      }
    }
  }

  void setRadius(int meters) {
    if (meters == _radiusMeters) return;
    _radiusMeters = meters;
    unawaited(_searchAt(_searchCenter, fromUserLocation: _usingUserLocation));
  }

  void setSortMode(SortMode mode) {
    if (mode == _sortMode) return;
    _sortMode = mode;
    _viewCache = null;
    _notify();
  }

  /// Filtre localement les bars trouvés dans le secteur selon [query]
  /// (nom, adresse ou catégorie, sans requête réseau).
  void setSearchQuery(String query) {
    if (query == _searchQuery) return;
    _searchQuery = query;
    _viewCache = null;
    _notify();
    if (hasSearchQuery && filteredBars.isNotEmpty) {
      unawaited(_priceStore.syncBars(filteredBars.map((item) => item.bar.id)));
    }
  }

  void clearSearchQuery() => setSearchQuery('');

  Future<void> _searchClosestOutsideZone(LatLng center, int generation) async {
    _isSearchingClosest = true;
    _isClosestDegraded = false;
    _closestSearchRadiusMeters = null;
    _closestSearchError = null;
    _notify();

    try {
      await for (final update in _repository.findClosest(
        center,
        startAfterRadiusMeters: _radiusMeters,
      )) {
        if (_disposed || generation != _generation) return;
        _closestSearchRadiusMeters = update.searchedRadiusMeters;
        if (update.bar != null) {
          _closestOutsideZone = update.bar;
          _viewCache = null;
          unawaited(_priceStore.syncBars([update.bar!.id]));
        }
        _isClosestDegraded = update.isDegraded;
        _isSearchingClosest = !update.isComplete;
        _notify();
      }
      if (_disposed || generation != _generation) return;
      if (_isSearchingClosest) {
        _isSearchingClosest = false;
        _notify();
      }
    } catch (error) {
      if (_disposed || generation != _generation) return;
      debugPrint('Recherche du bar le plus proche impossible : $error');
      _isSearchingClosest = false;
      _closestSearchError =
          'Impossible de rechercher le bar le plus proche pour le moment.';
      _notify();
    }
  }

  void _setResults(List<Bar> bars) {
    _results = bars;
    _viewCache = null;
  }

  void _onPricesChanged() {
    _viewCache = null;
    _notify();
  }

  _ComputedBars _computeView() {
    final center = _searchCenter;
    if (_results.isEmpty) {
      final remote = _closestOutsideZone;
      final closest = remote == null
          ? null
          : NearbyBar(
              bar: remote,
              distanceMeters: distanceInMeters(center, remote.position),
              price: highlightPrice(
                remote,
                _priceStore.pricesFor(remote.id),
                exchangeRates: _exchangeRates,
              ),
            );
      return _ComputedBars(
        bars: const [],
        closestBar: closest,
        otherBars: const [],
        filteredBars: const [],
        filteredTotalCount: 0,
      );
    }

    final nearby = [
      for (final bar in _results)
        NearbyBar(
          bar: bar,
          distanceMeters: distanceInMeters(center, bar.position),
          price: highlightPrice(
            bar,
            _priceStore.pricesFor(bar.id),
            exchangeRates: _exchangeRates,
          ),
        ),
    ]..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));

    final closest = nearby.first;
    final sorted = _limitAndSort(nearby);
    final others = List<NearbyBar>.unmodifiable(
      sorted.where((item) => item.bar.id != closest.bar.id),
    );

    final tokens = _searchTokens(_searchQuery);
    final List<NearbyBar> filtered;
    final int filteredTotal;
    if (tokens.isEmpty) {
      filtered = sorted;
      filteredTotal = nearby.length;
    } else {
      final matching = [
        for (final item in nearby)
          if (_matchesTokens(item.bar, tokens)) item,
      ];
      filteredTotal = matching.length;
      filtered = _limitAndSort(matching);
    }

    return _ComputedBars(
      bars: sorted,
      closestBar: closest,
      otherBars: others,
      filteredBars: filtered,
      filteredTotalCount: filteredTotal,
    );
  }

  List<NearbyBar> _limitAndSort(List<NearbyBar> byDistance) {
    final limited = byDistance.length > AppConfig.maxDisplayedBars
        ? byDistance.sublist(0, AppConfig.maxDisplayedBars)
        : byDistance;

    if (_sortMode == SortMode.price) {
      // Tri stable : à prix égal (ou sans prix), l'ordre de distance est
      // conservé. Les prix de devises différentes sont comparés via leur
      // équivalent en euros. Les bars sans prix connu sont placés à la fin.
      final indexed = limited.asMap().entries.toList()
        ..sort((a, b) {
          final pa = a.value.price;
          final pb = b.value.price;
          if (pa != null && pb != null) {
            final cmp = pa.currencyCode == pb.currencyCode
                ? pa.amount.compareTo(pb.amount)
                : comparableAmountInEur(
                    pa.amount,
                    pa.currency,
                    exchangeRates: _exchangeRates,
                  ).compareTo(
                    comparableAmountInEur(
                      pb.amount,
                      pb.currency,
                      exchangeRates: _exchangeRates,
                    ),
                  );
            if (cmp != 0) return cmp;
          }
          if (pa != null && pb == null) return -1;
          if (pa == null && pb != null) return 1;
          return a.key.compareTo(b.key);
        });
      return List.unmodifiable(indexed.map((entry) => entry.value));
    }
    return List.unmodifiable(limited);
  }

  static List<String> _searchTokens(String query) {
    final normalized = normalizeSearchText(query);
    if (normalized.isEmpty) return const [];
    return normalized
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
  }

  static bool _matchesTokens(Bar bar, List<String> tokens) {
    final categoryKeywords = bar.category == BarCategory.biergarten
        ? '${bar.category.label} beer garden'
        : bar.category.label;
    final haystack = normalizeSearchText(
      '${bar.name} ${bar.address ?? ''} $categoryKeywords',
    );
    for (final token in tokens) {
      if (!haystack.contains(token)) return false;
    }
    return true;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _priceStore.removeListener(_onPricesChanged);
    _exchangeRates?.removeListener(_onPricesChanged);
    super.dispose();
  }
}

class _ComputedBars {
  const _ComputedBars({
    required this.bars,
    required this.closestBar,
    required this.otherBars,
    required this.filteredBars,
    required this.filteredTotalCount,
  });

  final List<NearbyBar> bars;
  final NearbyBar? closestBar;
  final List<NearbyBar> otherBars;
  final List<NearbyBar> filteredBars;
  final int filteredTotalCount;
}
