import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/geo.dart';
import '../../prices/data/key_value_storage.dart';
import '../domain/bar.dart';
import 'bar_data_source.dart';

/// Résultat (éventuellement provisoire) d'une recherche de bars.
class BarSearchUpdate {
  const BarSearchUpdate({
    required this.bars,
    required this.isComplete,
    this.isDegraded = false,
  });

  final List<Bar> bars;

  /// `false` tant que la source principale n'a pas répondu : d'autres bars
  /// peuvent encore arriver.
  final bool isComplete;

  /// `true` si seule la source rapide ou le cache partiel a répondu (liste
  /// possiblement incomplète).
  final bool isDegraded;
}

/// Progression d'une recherche élargie du bar le plus proche (au-delà du rayon
/// sélectionné).
class ClosestBarUpdate {
  const ClosestBarUpdate({
    required this.searchedRadiusMeters,
    this.bar,
    this.isComplete = false,
    this.isDegraded = false,
  });

  /// Rayon actuellement exploré (ou rayon dans lequel le bar a été trouvé).
  final int searchedRadiusMeters;

  /// Bar le plus proche trouvé, ou `null` tant qu'aucun n'est disponible.
  final Bar? bar;

  /// `true` lorsque la recherche du bar le plus proche est terminée.
  final bool isComplete;

  /// `true` si seule la source rapide a répondu (un bar plus proche pourrait
  /// exister).
  final bool isDegraded;
}

class BarSearchException implements Exception {
  const BarSearchException(this.details);

  final List<String> details;

  @override
  String toString() => 'BarSearchException: ${details.join(' | ')}';
}

/// Point d'entrée unique pour obtenir des bars.
///
/// Maintient un cache spatial (et optionnellement persistant sur l'appareil)
/// des zones déjà explorées afin d'éviter de relancer une recherche réseau sur
/// les bars déjà trouvés (actualisation, réduction de rayon, léger déplacement
/// ou redémarrage de l'application).
class BarRepository {
  BarRepository({
    required this._primary,
    this._quick,
    this._storage,
    this._cacheTtl = AppConfig.searchCacheTtl,
    this._clock = DateTime.now,
    this._maxCachedAreas = 20,
    List<int> closestSearchRadiiMeters = AppConfig.closestBarSearchRadiiMeters,
  }) : _closestSearchRadiiMeters = List.unmodifiable(closestSearchRadiiMeters);

  static const String cacheStorageKey = 'cached_bars_v1';

  final BarDataSource _primary;
  final BarDataSource? _quick;
  final KeyValueStorage? _storage;
  final Duration _cacheTtl;
  final DateTime Function() _clock;
  final int _maxCachedAreas;
  final List<int> _closestSearchRadiiMeters;
  final List<_CachedArea> _areas = [];

  /// Charge les zones et bars précédemment enregistrés depuis le stockage
  /// local (ignore les zones expirées ou les données corrompues).
  Future<void> loadCache() async {
    final storage = _storage;
    if (storage == null) return;
    String? raw;
    try {
      raw = await storage.read(cacheStorageKey);
    } catch (error) {
      debugPrint('Lecture du cache des bars impossible : $error');
      return;
    }
    if (raw == null || raw.isEmpty) return;

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (error) {
      debugPrint('Cache des bars illisible, ignoré : $error');
      return;
    }
    if (decoded is! Map) return;

    final rawBars = decoded['bars'];
    final barsById = <String, Bar>{};
    if (rawBars is Map) {
      rawBars.forEach((_, value) {
        final bar = Bar.fromJson(value);
        if (bar != null) barsById[bar.id] = bar;
      });
    }

    final rawAreas = decoded['areas'];
    if (rawAreas is! List) return;

    final now = _clock();
    _areas.clear();
    for (final item in rawAreas) {
      if (item is! Map) continue;
      final lat = item['lat'];
      final lon = item['lon'];
      final radius = item['radiusMeters'];
      final storedAtRaw = item['storedAt'];
      final barIds = item['barIds'];
      if (lat is! num ||
          lon is! num ||
          radius is! int ||
          radius <= 0 ||
          storedAtRaw is! String ||
          barIds is! List) {
        continue;
      }
      final storedAt = DateTime.tryParse(storedAtRaw)?.toLocal();
      if (storedAt == null || now.difference(storedAt) >= _cacheTtl) continue;

      final latitude = lat.toDouble();
      final longitude = lon.toDouble();
      if (latitude < -90 ||
          latitude > 90 ||
          longitude < -180 ||
          longitude > 180) {
        continue;
      }

      final resolvedBars = <Bar>[];
      final seen = <String>{};
      for (final rawId in barIds) {
        if (rawId is String && seen.add(rawId)) {
          final bar = barsById[rawId];
          if (bar != null) resolvedBars.add(bar);
        }
      }
      _areas.add(
        _CachedArea(
          center: LatLng(latitude, longitude),
          radiusMeters: radius,
          bars: List.unmodifiable(resolvedBars),
          storedAt: storedAt,
        ),
      );
    }

    _areas.sort((a, b) => a.storedAt.compareTo(b.storedAt));
    if (_areas.length > _maxCachedAreas) {
      _areas.removeRange(0, _areas.length - _maxCachedAreas);
    }
  }

  /// Indique si le cercle `(center, radiusMeters)` est déjà entièrement couvert
  /// par une recherche valide en cache.
  bool hasCachedCoverage(LatLng center, int radiusMeters) {
    _pruneExpired();
    return _findCoveringArea(center, radiusMeters) != null;
  }

  /// Renvoie les bars déjà connus en cache situés dans `(center, radiusMeters)`.
  List<Bar> cachedBarsWithin(LatLng center, int radiusMeters) {
    _pruneExpired();
    final covering = _findCoveringArea(center, radiusMeters);
    if (covering != null) {
      return _barsForArea(covering, center, radiusMeters);
    }

    final byId = <String, Bar>{};
    for (final area in _areas.reversed) {
      for (final bar in area.bars) {
        if (distanceInMeters(center, bar.position) <= radiusMeters) {
          byId.putIfAbsent(bar.id, () => bar);
        }
      }
    }
    return byId.values.toList();
  }

  Stream<BarSearchUpdate> search(LatLng center, int radiusMeters) async* {
    _pruneExpired();
    final covering = _findCoveringArea(center, radiusMeters);
    if (covering != null) {
      yield BarSearchUpdate(
        bars: _barsForArea(covering, center, radiusMeters),
        isComplete: true,
      );
      return;
    }

    final cachedPartial = cachedBarsWithin(center, radiusMeters);
    if (cachedPartial.isNotEmpty) {
      yield BarSearchUpdate(bars: cachedPartial, isComplete: false);
    }

    final primaryFuture = _guard(_primary, center, radiusMeters);
    final quick = _quick;

    if (quick == null) {
      final primary = await primaryFuture;
      if (primary.isSuccess) {
        await _store(center, radiusMeters, primary.bars!);
        yield BarSearchUpdate(bars: primary.bars!, isComplete: true);
        return;
      }
      if (cachedPartial.isNotEmpty) {
        yield BarSearchUpdate(
          bars: cachedPartial,
          isComplete: true,
          isDegraded: true,
        );
        return;
      }
      throw BarSearchException([primary.error!]);
    }

    final quickFuture = _guard(quick, center, radiusMeters);
    final primaryFirst = await Future.any([
      primaryFuture.then((_) => true),
      quickFuture.then((_) => false),
    ]);

    if (primaryFirst) {
      final primary = await primaryFuture;
      if (primary.isSuccess) {
        await _store(center, radiusMeters, primary.bars!);
        yield BarSearchUpdate(bars: primary.bars!, isComplete: true);
        return;
      }
      final fallback = await quickFuture;
      if (fallback.isSuccess) {
        yield BarSearchUpdate(
          bars: mergeBars(fallback.bars!, cachedPartial),
          isComplete: true,
          isDegraded: true,
        );
        return;
      }
      if (cachedPartial.isNotEmpty) {
        yield BarSearchUpdate(
          bars: cachedPartial,
          isComplete: true,
          isDegraded: true,
        );
        return;
      }
      throw BarSearchException([primary.error!, fallback.error!]);
    }

    final early = await quickFuture;
    if (early.isSuccess) {
      yield BarSearchUpdate(
        bars: mergeBars(early.bars!, cachedPartial),
        isComplete: false,
      );
    }
    final primary = await primaryFuture;
    if (primary.isSuccess) {
      final merged = mergeBars(primary.bars!, early.bars ?? const []);
      await _store(center, radiusMeters, merged);
      yield BarSearchUpdate(bars: merged, isComplete: true);
      return;
    }
    if (early.isSuccess) {
      yield BarSearchUpdate(
        bars: mergeBars(early.bars!, cachedPartial),
        isComplete: true,
        isDegraded: true,
      );
      return;
    }
    if (cachedPartial.isNotEmpty) {
      yield BarSearchUpdate(
        bars: cachedPartial,
        isComplete: true,
        isDegraded: true,
      );
      return;
    }
    throw BarSearchException([primary.error!, early.error!]);
  }

  /// Cherche le bar le plus proche de [center] quelle que soit sa distance,
  /// en élargissant progressivement le rayon au-delà de
  /// [startAfterRadiusMeters].
  ///
  /// Réutilise immédiatement le cache si une zone plus large couvrant ce point
  /// a déjà été explorée récemment.
  Stream<ClosestBarUpdate> findClosest(
    LatLng center, {
    int startAfterRadiusMeters = 0,
  }) async* {
    _pruneExpired();
    final widerCached = <({double effectiveRadius, _CachedArea area})>[];
    for (final area in _areas) {
      final effectiveRadius =
          area.radiusMeters - distanceInMeters(area.center, center);
      if (effectiveRadius > startAfterRadiusMeters) {
        widerCached.add((effectiveRadius: effectiveRadius, area: area));
      }
    }
    widerCached.sort((a, b) => a.effectiveRadius.compareTo(b.effectiveRadius));

    for (final entry in widerCached) {
      final best = closestBar(center, entry.area.bars);
      if (best != null &&
          distanceInMeters(center, best.position) <= entry.effectiveRadius) {
        yield ClosestBarUpdate(
          searchedRadiusMeters: entry.area.radiusMeters,
          bar: best,
          isComplete: true,
        );
        return;
      }
    }

    final effectiveStart = widerCached.isEmpty
        ? startAfterRadiusMeters
        : widerCached.last.effectiveRadius.floor();
    final candidateRadii = [
      for (final radius in _closestSearchRadiiMeters)
        if (radius > effectiveStart) radius,
    ];

    var lastRadius = effectiveStart;
    for (final radius in candidateRadii) {
      lastRadius = radius;
      yield ClosestBarUpdate(
        searchedRadiusMeters: radius,
        isComplete: false,
      );

      BarSearchUpdate? finalUpdate;
      await for (final update in search(center, radius)) {
        if (!update.isComplete) {
          if (update.bars.isNotEmpty) {
            yield ClosestBarUpdate(
              searchedRadiusMeters: radius,
              bar: closestBar(center, update.bars),
              isComplete: false,
            );
          }
        } else {
          finalUpdate = update;
        }
      }

      if (finalUpdate != null && finalUpdate.bars.isNotEmpty) {
        yield ClosestBarUpdate(
          searchedRadiusMeters: radius,
          bar: closestBar(center, finalUpdate.bars),
          isComplete: true,
          isDegraded: finalUpdate.isDegraded,
        );
        return;
      }
    }

    // Dernier recours au-delà du plus grand rayon Overpass : recherche globale
    // via la source rapide (limitée côté serveur, donc légère même sur une
    // zone très large).
    final quick = _quick;
    if (quick != null && lastRadius < AppConfig.globalFallbackRadiusMeters) {
      lastRadius = AppConfig.globalFallbackRadiusMeters;
      yield ClosestBarUpdate(
        searchedRadiusMeters: lastRadius,
        isComplete: false,
      );
      final fallback = await _guard(quick, center, lastRadius);
      if (fallback.isSuccess && fallback.bars!.isNotEmpty) {
        yield ClosestBarUpdate(
          searchedRadiusMeters: lastRadius,
          bar: closestBar(center, fallback.bars!),
          isComplete: true,
          isDegraded: true,
        );
        return;
      }
    }

    yield ClosestBarUpdate(
      searchedRadiusMeters: lastRadius,
      bar: null,
      isComplete: true,
    );
  }

  /// Invalide uniquement les zones en cache qui couvrent `(center, radiusMeters)`
  /// sans effacer les bars déjà mis en cache dans d'autres zones.
  void invalidateCoverage(LatLng center, int radiusMeters) {
    final before = _areas.length;
    _areas.removeWhere(
      (area) =>
          distanceInMeters(area.center, center) + radiusMeters <=
          area.radiusMeters + 1e-6,
    );
    if (_areas.length != before) {
      unawaited(_persistCache());
    }
  }

  void clearCache() {
    _areas.clear();
    unawaited(_persistCache());
  }

  /// Union de deux listes (même identifiant OSM = même bar), les données de
  /// [preferred] étant prioritaires.
  static List<Bar> mergeBars(List<Bar> preferred, List<Bar> others) {
    final byId = <String, Bar>{for (final bar in preferred) bar.id: bar};
    for (final bar in others) {
      final existing = byId[bar.id];
      byId[bar.id] = existing == null ? bar : existing.mergeWith(bar);
    }
    return byId.values.toList();
  }

  /// Renvoie le bar de [bars] le plus proche de [center], ou `null` si vide.
  static Bar? closestBar(LatLng center, List<Bar> bars) {
    if (bars.isEmpty) return null;
    var best = bars.first;
    var bestDistance = distanceInMeters(center, best.position);
    for (var i = 1; i < bars.length; i++) {
      final candidate = bars[i];
      final distance = distanceInMeters(center, candidate.position);
      if (distance < bestDistance) {
        best = candidate;
        bestDistance = distance;
      }
    }
    return best;
  }

  void _pruneExpired() {
    final now = _clock();
    _areas.removeWhere((area) => now.difference(area.storedAt) >= _cacheTtl);
  }

  _CachedArea? _findCoveringArea(LatLng center, int radiusMeters) {
    for (final area in _areas.reversed) {
      if (distanceInMeters(area.center, center) + radiusMeters <=
          area.radiusMeters + 1e-6) {
        return area;
      }
    }
    return null;
  }

  static List<Bar> _barsForArea(
    _CachedArea area,
    LatLng center,
    int radiusMeters,
  ) {
    if (area.center == center && area.radiusMeters == radiusMeters) {
      return area.bars;
    }
    return [
      for (final bar in area.bars)
        if (distanceInMeters(center, bar.position) <= radiusMeters) bar,
    ];
  }

  Future<void> _store(LatLng center, int radiusMeters, List<Bar> bars) async {
    _pruneExpired();
    // Supprime les anciennes zones entièrement englobées par cette nouvelle
    // recherche afin d'éviter la redondance dans le cache.
    _areas.removeWhere(
      (existing) =>
          distanceInMeters(existing.center, center) + existing.radiusMeters <=
          radiusMeters + 1e-6,
    );
    _areas.add(
      _CachedArea(
        center: center,
        radiusMeters: radiusMeters,
        bars: List.unmodifiable(bars),
        storedAt: _clock(),
      ),
    );
    if (_areas.length > _maxCachedAreas) {
      _areas.removeRange(0, _areas.length - _maxCachedAreas);
    }
    await _persistCache();
  }

  Future<void> _persistCache() async {
    final storage = _storage;
    if (storage == null) return;
    final barsJson = <String, Object?>{};
    final areasJson = <Map<String, Object?>>[];
    for (final area in _areas) {
      final barIds = <String>[];
      for (final bar in area.bars) {
        barsJson[bar.id] = bar.toJson();
        barIds.add(bar.id);
      }
      areasJson.add({
        'lat': area.center.latitude,
        'lon': area.center.longitude,
        'radiusMeters': area.radiusMeters,
        'storedAt': area.storedAt.toUtc().toIso8601String(),
        'barIds': barIds,
      });
    }
    try {
      await storage.write(
        cacheStorageKey,
        jsonEncode({'bars': barsJson, 'areas': areasJson}),
      );
    } catch (error) {
      debugPrint('Enregistrement du cache des bars impossible : $error');
    }
  }

  static Future<_SourceResult> _guard(
    BarDataSource source,
    LatLng center,
    int radiusMeters,
  ) async {
    try {
      return _SourceResult.success(
        await source.fetchNearby(center, radiusMeters),
      );
    } catch (error) {
      return _SourceResult.failure('${source.name}: $error');
    }
  }
}

class _SourceResult {
  const _SourceResult.success(List<Bar> this.bars) : error = null;
  const _SourceResult.failure(String this.error) : bars = null;

  final List<Bar>? bars;
  final String? error;

  bool get isSuccess => bars != null;
}

class _CachedArea {
  const _CachedArea({
    required this.center,
    required this.radiusMeters,
    required this.bars,
    required this.storedAt,
  });

  final LatLng center;
  final int radiusMeters;
  final List<Bar> bars;
  final DateTime storedAt;
}
