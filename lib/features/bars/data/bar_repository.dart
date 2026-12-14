import 'dart:async';

import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/geo.dart';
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

  /// `true` si seule la source rapide a répondu (liste possiblement
  /// incomplète).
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
/// Interroge en parallèle la source principale (complète mais parfois lente)
/// et une source rapide (partielle). Les premiers résultats disponibles sont
/// émis immédiatement, puis complétés.
class BarRepository {
  BarRepository({
    required this._primary,
    this._quick,
    this._cacheTtl = AppConfig.searchCacheTtl,
    this._clock = DateTime.now,
    List<int> closestSearchRadiiMeters = AppConfig.closestBarSearchRadiiMeters,
  }) : _closestSearchRadiiMeters = List.unmodifiable(closestSearchRadiiMeters);

  final BarDataSource _primary;
  final BarDataSource? _quick;
  final Duration _cacheTtl;
  final DateTime Function() _clock;
  final List<int> _closestSearchRadiiMeters;
  final Map<String, _CacheEntry> _cache = {};

  Stream<BarSearchUpdate> search(LatLng center, int radiusMeters) async* {
    final key = _cacheKey(center, radiusMeters);
    final cached = _cache[key];
    if (cached != null && _clock().difference(cached.storedAt) < _cacheTtl) {
      yield BarSearchUpdate(bars: cached.bars, isComplete: true);
      return;
    }

    final primaryFuture = _guard(_primary, center, radiusMeters);
    final quick = _quick;

    if (quick == null) {
      final primary = await primaryFuture;
      if (!primary.isSuccess) throw BarSearchException([primary.error!]);
      _store(center, radiusMeters, primary.bars!);
      yield BarSearchUpdate(bars: primary.bars!, isComplete: true);
      return;
    }

    final quickFuture = _guard(quick, center, radiusMeters);
    final primaryFirst = await Future.any([
      primaryFuture.then((_) => true),
      quickFuture.then((_) => false),
    ]);

    if (primaryFirst) {
      final primary = await primaryFuture;
      if (primary.isSuccess) {
        _store(center, radiusMeters, primary.bars!);
        yield BarSearchUpdate(bars: primary.bars!, isComplete: true);
        return;
      }
      final fallback = await quickFuture;
      if (fallback.isSuccess) {
        yield BarSearchUpdate(
          bars: fallback.bars!,
          isComplete: true,
          isDegraded: true,
        );
        return;
      }
      throw BarSearchException([primary.error!, fallback.error!]);
    }

    final early = await quickFuture;
    if (early.isSuccess) {
      yield BarSearchUpdate(bars: early.bars!, isComplete: false);
    }
    final primary = await primaryFuture;
    if (primary.isSuccess) {
      final merged = mergeBars(primary.bars!, early.bars ?? const []);
      _store(center, radiusMeters, merged);
      yield BarSearchUpdate(bars: merged, isComplete: true);
      return;
    }
    if (early.isSuccess) {
      yield BarSearchUpdate(
        bars: early.bars!,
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
  /// Réutilise immédiatement le cache si un rayon plus large pour ce point a
  /// déjà été exploré récemment.
  Stream<ClosestBarUpdate> findClosest(
    LatLng center, {
    int startAfterRadiusMeters = 0,
  }) async* {
    final centerKey = _centerKey(center);
    final now = _clock();
    final validCached = _cache.values
        .where(
          (entry) =>
              entry.centerKey == centerKey &&
              entry.radiusMeters > startAfterRadiusMeters &&
              now.difference(entry.storedAt) < _cacheTtl,
        )
        .toList()
      ..sort((a, b) => a.radiusMeters.compareTo(b.radiusMeters));

    for (final entry in validCached) {
      if (entry.bars.isNotEmpty) {
        yield ClosestBarUpdate(
          searchedRadiusMeters: entry.radiusMeters,
          bar: closestBar(center, entry.bars),
          isComplete: true,
        );
        return;
      }
    }

    final effectiveStart = validCached.isEmpty
        ? startAfterRadiusMeters
        : validCached.last.radiusMeters;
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

  void clearCache() => _cache.clear();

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

  void _store(LatLng center, int radiusMeters, List<Bar> bars) {
    _cache.removeWhere(
      (_, entry) => _clock().difference(entry.storedAt) >= _cacheTtl,
    );
    final centerKey = _centerKey(center);
    _cache['$centerKey:$radiusMeters'] = _CacheEntry(
      centerKey: centerKey,
      radiusMeters: radiusMeters,
      bars: bars,
      storedAt: _clock(),
    );
  }

  /// Clé de position arrondie à ~50 m.
  static String _centerKey(LatLng center) {
    String round(double value) => (value * 2000).round().toString();
    return '${round(center.latitude)}:${round(center.longitude)}';
  }

  /// Clé de cache : position arrondie à ~50 m + rayon.
  static String _cacheKey(LatLng center, int radiusMeters) =>
      '${_centerKey(center)}:$radiusMeters';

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

class _CacheEntry {
  const _CacheEntry({
    required this.centerKey,
    required this.radiusMeters,
    required this.bars,
    required this.storedAt,
  });

  final String centerKey;
  final int radiusMeters;
  final List<Bar> bars;
  final DateTime storedAt;
}
