import 'dart:async';

import 'package:bar_app/features/bars/data/bar_data_source.dart';
import 'package:bar_app/features/bars/data/bar_repository.dart';
import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/prices/data/key_value_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _FakeSource implements BarDataSource {
  _FakeSource(this.name, this._handler);

  @override
  final String name;
  final Future<List<Bar>> Function(LatLng center, int radiusMeters) _handler;
  int calls = 0;

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) {
    calls++;
    return _handler(center, radiusMeters);
  }
}

Bar _bar(
  String id,
  String name, {
  LatLng position = const LatLng(48.8566, 2.3522),
  String? address,
  String? hours,
}) =>
    Bar(
      id: id,
      name: name,
      category: BarCategory.bar,
      position: position,
      address: address,
      openingHours: hours,
    );

void main() {
  const center = LatLng(48.8566, 2.3522);

  test('emits quick results first, then merged primary results', () async {
    final primaryCompleter = Completer<List<Bar>>();
    final primary = _FakeSource('Overpass', (_, _) => primaryCompleter.future);
    final quick = _FakeSource(
      'Nominatim',
      (_, _) async => [
        _bar('node/1', 'Bar A', address: '1 Rue A'),
        _bar('node/2', 'Bar B'),
      ],
    );

    final repo = BarRepository(primary: primary, quick: quick);
    final updates = <BarSearchUpdate>[];
    final sub = repo.search(center, 1000).listen(updates.add);

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(updates, hasLength(1));
    expect(updates.first.isComplete, isFalse);
    expect(updates.first.bars.map((b) => b.id), containsAll(['node/1', 'node/2']));

    primaryCompleter.complete([
      _bar('node/1', 'Bar A', hours: '18:00-02:00'),
      _bar('node/3', 'Bar C'),
    ]);

    await sub.asFuture<void>();
    expect(updates, hasLength(2));
    expect(updates.last.isComplete, isTrue);
    expect(updates.last.isDegraded, isFalse);

    final byId = {for (final b in updates.last.bars) b.id: b};
    expect(byId.keys, containsAll(['node/1', 'node/2', 'node/3']));
    // Merged bar keeps primary hours AND quick address.
    expect(byId['node/1']!.openingHours, '18:00-02:00');
    expect(byId['node/1']!.address, '1 Rue A');
  });

  test('returns degraded result when primary fails and quick succeeds', () async {
    final primary = _FakeSource(
      'Overpass',
      (_, _) async => throw const BarSourceException('502'),
    );
    final quick = _FakeSource(
      'Nominatim',
      (_, _) async => [_bar('node/1', 'Bar Secours')],
    );

    final repo = BarRepository(primary: primary, quick: quick);
    final updates = await repo.search(center, 1000).toList();
    expect(updates.last.isComplete, isTrue);
    expect(updates.last.isDegraded, isTrue);
    expect(updates.last.bars.single.name, 'Bar Secours');
  });

  test('throws BarSearchException when all sources fail', () async {
    final primary = _FakeSource(
      'Overpass',
      (_, _) async => throw const BarSourceException('down'),
    );
    final quick = _FakeSource(
      'Nominatim',
      (_, _) async => throw const BarSourceException('down'),
    );

    final repo = BarRepository(primary: primary, quick: quick);
    expect(
      () => repo.search(center, 1000).toList(),
      throwsA(isA<BarSearchException>()),
    );
  });

  test('caches complete results until TTL expires', () async {
    var now = DateTime(2026, 12, 14, 14, 0);
    final primary = _FakeSource(
      'Overpass',
      (_, _) async => [_bar('node/1', 'Cached Bar')],
    );
    final repo = BarRepository(
      primary: primary,
      cacheTtl: const Duration(minutes: 5),
      clock: () => now,
    );

    await repo.search(center, 1000).toList();
    await repo.search(center, 1000).toList();
    expect(primary.calls, 1);

    now = now.add(const Duration(minutes: 6));
    await repo.search(center, 1000).toList();
    expect(primary.calls, 2);
  });

  test('findClosest expands radii progressively and returns the nearest bar', () async {
    final queriedRadii = <int>[];
    final primary = _FakeSource('Overpass', (_, radius) async {
      queriedRadii.add(radius);
      if (radius < 50000) return const [];
      return [
        _bar('node/far', 'Bar 30 km', position: const LatLng(49.1200, 2.3522)),
        _bar('node/near', 'Bar 15 km', position: const LatLng(48.9900, 2.3522)),
      ];
    });

    final repo = BarRepository(
      primary: primary,
      closestSearchRadiiMeters: const [2000, 10000, 50000, 250000],
    );

    final updates = await repo
        .findClosest(center, startAfterRadiusMeters: 5000)
        .toList();

    expect(queriedRadii, [10000, 50000]);
    expect(updates.last.isComplete, isTrue);
    expect(updates.last.searchedRadiusMeters, 50000);
    expect(updates.last.bar?.id, 'node/near');
  });

  test('findClosest reuses cached wider search without new network calls', () async {
    final primary = _FakeSource('Overpass', (_, radius) async {
      if (radius >= 10000) {
        return [
          _bar('node/1', 'Bar 4 km', position: const LatLng(48.8920, 2.3522)),
        ];
      }
      return const [];
    });

    final repo = BarRepository(
      primary: primary,
      closestSearchRadiiMeters: const [2000, 10000, 50000],
    );

    // Populate cache for 10 km first.
    await repo.search(center, 10000).toList();
    expect(primary.calls, 1);

    // Searching closest beyond 1 km hits cache directly.
    final updates = await repo
        .findClosest(center, startAfterRadiusMeters: 1000)
        .toList();
    expect(primary.calls, 1);
    expect(updates, hasLength(1));
    expect(updates.single.isComplete, isTrue);
    expect(updates.single.bar?.id, 'node/1');
  });

  test('findClosest falls back to global quick source when all primary radii are empty', () async {
    final primary = _FakeSource('Overpass', (_, _) async => const []);
    final quick = _FakeSource('Nominatim', (_, radius) async {
      if (radius >= 20000000) {
        return [
          _bar('node/global', 'Bar lointain', position: const LatLng(43.2965, 5.3698)),
        ];
      }
      return const [];
    });

    final repo = BarRepository(
      primary: primary,
      quick: quick,
      closestSearchRadiiMeters: const [2000, 10000],
    );

    final updates = await repo
        .findClosest(center, startAfterRadiusMeters: 1000)
        .toList();
    expect(updates.last.isComplete, isTrue);
    expect(updates.last.isDegraded, isTrue);
    expect(updates.last.bar?.id, 'node/global');
  });

  test('reuses wider cached area for smaller radius and shifted center without network', () async {
    final primary = _FakeSource('Overpass', (_, _) async => [
          _bar('node/center', 'Au Centre', position: center),
          _bar(
            'node/mid',
            'À 800 m',
            position: const LatLng(48.8638, 2.3522),
          ),
          _bar(
            'node/far',
            'À 3 km',
            position: const LatLng(48.8836, 2.3522),
          ),
        ]);
    final repo = BarRepository(primary: primary);

    // Search 5 km once.
    await repo.search(center, 5000).toList();
    expect(primary.calls, 1);

    // Shrinking to 1 km reuses cache and filters strictly to <= 1 km.
    final sub1km = await repo.search(center, 1000).toList();
    expect(primary.calls, 1);
    expect(sub1km.single.isComplete, isTrue);
    expect(
      sub1km.single.bars.map((b) => b.id),
      unorderedEquals(['node/center', 'node/mid']),
    );

    // Shifting ~800 m north with a 1 km radius is still inside the 5 km disk.
    const shifted = LatLng(48.8638, 2.3522);
    final shiftedResult = await repo.search(shifted, 1000).toList();
    expect(primary.calls, 1);
    expect(
      shiftedResult.single.bars.map((b) => b.id),
      unorderedEquals(['node/center', 'node/mid']),
    );
  });

  test('emits already-cached bars immediately when expanding radius and falls back offline', () async {
    var shouldFail = false;
    final completer = Completer<List<Bar>>();
    final primary = _FakeSource('Overpass', (_, radius) {
      if (shouldFail) {
        return Future.error(const BarSourceException('offline'));
      }
      if (radius == 1000) {
        return Future.value([_bar('node/1', 'Bar 1 km', position: center)]);
      }
      return completer.future;
    });

    final repo = BarRepository(primary: primary);
    await repo.search(center, 1000).toList();
    expect(primary.calls, 1);

    // Expanding to 2 km emits cached 1 km bar immediately before network finishes.
    final updates = <BarSearchUpdate>[];
    final sub = repo.search(center, 2000).listen(updates.add);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(updates, hasLength(1));
    expect(updates.first.isComplete, isFalse);
    expect(updates.first.bars.map((b) => b.id), ['node/1']);

    completer.complete([
      _bar('node/1', 'Bar 1 km', position: center),
      _bar('node/2', 'Bar 1.5 km', position: const LatLng(48.8700, 2.3522)),
    ]);
    await sub.asFuture<void>();
    expect(updates.last.isComplete, isTrue);
    expect(updates.last.bars.map((b) => b.id), unorderedEquals(['node/1', 'node/2']));

    // Expanding to 5 km while offline falls back gracefully to cached bars.
    shouldFail = true;
    final offlineUpdates = await repo.search(center, 5000).toList();
    expect(offlineUpdates.last.isComplete, isTrue);
    expect(offlineUpdates.last.isDegraded, isTrue);
    expect(
      offlineUpdates.last.bars.map((b) => b.id),
      unorderedEquals(['node/1', 'node/2']),
    );
  });

  test('persists cached bars across repository restarts and ignores corrupted storage', () async {
    final storage = InMemoryStorage();
    final now = DateTime(2026, 12, 15, 11, 0);
    final primary1 = _FakeSource('Overpass', (_, _) async => [
          const Bar(
            id: 'node/42',
            name: 'Le Persistant',
            category: BarCategory.pub,
            position: center,
            address: '1 Rue Test, Paris',
            happyHours: '17:00-20:00',
            osmPrices: [OsmPrice(label: 'Pinte', value: '5.50 EUR')],
          ),
        ]);

    final repo1 = BarRepository(
      primary: primary1,
      storage: storage,
      clock: () => now,
    );
    await repo1.loadCache();
    await repo1.search(center, 2000).toList();
    expect(primary1.calls, 1);

    // A fresh repository loading the same storage serves the zone with 0 calls.
    final primary2 = _FakeSource('Overpass', (_, _) async => const []);
    final repo2 = BarRepository(
      primary: primary2,
      storage: storage,
      clock: () => now.add(const Duration(hours: 2)),
    );
    await repo2.loadCache();
    expect(repo2.hasCachedCoverage(center, 1000), isTrue);

    final reloaded = await repo2.search(center, 1000).toList();
    expect(primary2.calls, 0);
    final bar = reloaded.single.bars.single;
    expect(bar.id, 'node/42');
    expect(bar.name, 'Le Persistant');
    expect(bar.happyHours, '17:00-20:00');
    expect(bar.osmPrices.single.value, '5.50 EUR');

    // Corrupted JSON is ignored safely.
    storage.values[BarRepository.cacheStorageKey] = '{corrupted';
    final repo3 = BarRepository(primary: primary2, storage: storage);
    await repo3.loadCache();
    expect(repo3.hasCachedCoverage(center, 1000), isFalse);
  });
}
