import 'dart:async';

import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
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
  });

  final BarDataSource _primary;
  final BarDataSource? _quick;
  final Duration _cacheTtl;
  final DateTime Function() _clock;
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
      _store(key, primary.bars!);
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
        _store(key, primary.bars!);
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
      _store(key, merged);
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

  void _store(String key, List<Bar> bars) {
    _cache.removeWhere(
      (_, entry) => _clock().difference(entry.storedAt) >= _cacheTtl,
    );
    _cache[key] = _CacheEntry(bars, _clock());
  }

  /// Clé de cache : position arrondie à ~50 m.
  static String _cacheKey(LatLng center, int radiusMeters) {
    String round(double value) => (value * 2000).round().toString();
    return '${round(center.latitude)}:${round(center.longitude)}:$radiusMeters';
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

class _CacheEntry {
  const _CacheEntry(this.bars, this.storedAt);

  final List<Bar> bars;
  final DateTime storedAt;
}
