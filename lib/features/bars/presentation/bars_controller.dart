import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/geo.dart';
import '../../location/location_service.dart';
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
  }) {
    _priceStore.addListener(_onPricesChanged);
  }

  final BarRepository _repository;
  final LocationService _locationService;
  final UserPriceStore _priceStore;

  LatLng? _userPosition;
  LatLng _searchCenter = AppConfig.defaultCenter;
  int _radiusMeters = AppConfig.defaultRadiusMeters;
  SortMode _sortMode = SortMode.distance;
  SearchStatus _status = SearchStatus.idle;
  bool _isLocating = false;
  bool _isRefining = false;
  bool _isDegraded = false;
  LocationIssue? _locationIssue;
  String? _errorMessage;
  List<Bar> _results = const [];
  List<NearbyBar>? _sortedCache;
  int _generation = 0;
  bool _disposed = false;

  LatLng? get userPosition => _userPosition;
  LatLng get searchCenter => _searchCenter;
  int get radiusMeters => _radiusMeters;
  SortMode get sortMode => _sortMode;
  SearchStatus get status => _status;
  bool get isLocating => _isLocating;

  /// Des résultats provisoires sont affichés, d'autres peuvent arriver.
  bool get isRefining => _isRefining;

  /// Seule la source de secours a répondu : liste possiblement incomplète.
  bool get isDegraded => _isDegraded;
  LocationIssue? get locationIssue => _locationIssue;
  String? get errorMessage => _errorMessage;
  bool get isBusy => _isLocating || _status == SearchStatus.loading || _isRefining;

  /// Nombre total de bars trouvés (avant limitation de l'affichage).
  int get totalFound => _results.length;

  /// `true` si la recherche est centrée sur la position de l'utilisateur.
  bool get isSearchAroundUser {
    final user = _userPosition;
    return user != null && distanceInMeters(user, _searchCenter) < 50;
  }

  /// Bars triés selon [sortMode], limités aux [AppConfig.maxDisplayedBars]
  /// plus proches.
  List<NearbyBar> get bars => _sortedCache ??= _computeSorted();

  /// Point d'entrée au démarrage de l'application.
  Future<void> start() => locateAndSearch();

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
        _notify();
        await search(position);
      case LocationFailed(:final issue):
        _locationIssue = issue;
        _notify();
    }
  }

  /// Cherche les bars autour de [center].
  Future<void> search(LatLng center) async {
    final generation = ++_generation;
    _searchCenter = center;
    _status = SearchStatus.loading;
    _errorMessage = null;
    _isRefining = false;
    _isDegraded = false;
    _setResults(const []);
    _notify();

    try {
      await for (final update in _repository.search(center, _radiusMeters)) {
        if (_disposed || generation != _generation) return;
        _setResults(update.bars);
        _status = SearchStatus.loaded;
        _isRefining = !update.isComplete;
        _isDegraded = update.isDegraded;
        _notify();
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
    }
  }

  /// Relance la recherche courante en ignorant le cache.
  Future<void> refresh() {
    _repository.clearCache();
    return search(_searchCenter);
  }

  void setRadius(int meters) {
    if (meters == _radiusMeters) return;
    _radiusMeters = meters;
    unawaited(search(_searchCenter));
  }

  void setSortMode(SortMode mode) {
    if (mode == _sortMode) return;
    _sortMode = mode;
    _sortedCache = null;
    _notify();
  }

  void _setResults(List<Bar> bars) {
    _results = bars;
    _sortedCache = null;
  }

  void _onPricesChanged() {
    _sortedCache = null;
    _notify();
  }

  List<NearbyBar> _computeSorted() {
    final center = _searchCenter;
    final nearby = [
      for (final bar in _results)
        NearbyBar(
          bar: bar,
          distanceMeters: distanceInMeters(center, bar.position),
          price: highlightPrice(bar, _priceStore.pricesFor(bar.id)),
        ),
    ]..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));

    final limited = nearby.length > AppConfig.maxDisplayedBars
        ? nearby.sublist(0, AppConfig.maxDisplayedBars)
        : nearby;

    if (_sortMode == SortMode.price) {
      // Tri stable : à prix égal (ou sans prix), l'ordre de distance est
      // conservé. Les bars sans prix connu sont placés à la fin.
      final indexed = limited.asMap().entries.toList()
        ..sort((a, b) {
          final pa = a.value.price?.amount;
          final pb = b.value.price?.amount;
          if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
          if (pa != null && pb == null) return -1;
          if (pa == null && pb != null) return 1;
          return a.key.compareTo(b.key);
        });
      return List.unmodifiable(indexed.map((entry) => entry.value));
    }
    return List.unmodifiable(limited);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _priceStore.removeListener(_onPricesChanged);
    super.dispose();
  }
}
