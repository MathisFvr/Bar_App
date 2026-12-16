import 'dart:convert';

import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/prices/data/remote_price_repository.dart';
import 'package:bar_app/features/prices/data/user_price_store.dart';
import 'package:bar_app/features/prices/domain/currency.dart';
import 'package:bar_app/features/prices/domain/price_highlight.dart';
import 'package:bar_app/features/prices/domain/user_price.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _FakeRemotePriceRepository implements RemotePriceRepository {
  _FakeRemotePriceRepository({this.userId = 'uid-me'});

  String? userId;
  bool shouldFail = false;
  int fetchCalls = 0;
  int nextDocId = 1;
  final Map<String, List<UserPrice>> remoteByBar = {};
  final List<String> deletedIds = [];

  @override
  String? get currentUserId => userId;

  @override
  Future<void> init() async {}

  @override
  Future<Map<String, List<UserPrice>>> fetchForBars(
    Iterable<String> barIds,
  ) async {
    fetchCalls++;
    if (shouldFail) throw const RemotePriceException('offline');
    return {
      for (final id in barIds)
        id: List<UserPrice>.from(remoteByBar[id] ?? const <UserPrice>[]),
    };
  }

  @override
  Future<UserPrice> addPrice({
    required String barId,
    required DrinkType drink,
    required double amount,
    String currencyCode = AppCurrency.defaultCode,
    required bool isHappyHour,
    required DateTime recordedAt,
  }) async {
    if (shouldFail) throw const RemotePriceException('offline');
    final created = UserPrice(
      id: 'remote-${nextDocId++}',
      barId: barId,
      drink: drink,
      amount: amount,
      currencyCode: currencyCode,
      recordedAt: recordedAt,
      isHappyHour: isHappyHour,
      authorId: userId,
      isShared: true,
    );
    remoteByBar.putIfAbsent(barId, () => []).insert(0, created);
    return created;
  }

  @override
  Future<void> deletePrice(String priceId) async {
    if (shouldFail) throw const RemotePriceException('offline');
    deletedIds.add(priceId);
    for (final list in remoteByBar.values) {
      list.removeWhere((p) => p.id == priceId);
    }
  }
}

void main() {
  group('UserPriceStore (local mode)', () {
    test('persists, reloads, orders newest first, and deletes prices', () async {
      final storage = InMemoryStorage();
      var now = DateTime(2026, 12, 14, 18, 0);
      final store = UserPriceStore(storage, clock: () => now);
      await store.load();

      expect(store.isRemoteEnabled, isFalse);

      final first = await store.add(
        barId: 'node/1',
        drink: DrinkType.pint,
        amount: 6.5,
      );
      now = now.add(const Duration(hours: 1));
      final second = await store.add(
        barId: 'node/1',
        drink: DrinkType.halfPint,
        amount: 3.5,
      );

      expect(store.pricesFor('node/1').map((p) => p.id), [second.id, first.id]);

      final reloaded = UserPriceStore(storage);
      await reloaded.load();
      expect(reloaded.pricesFor('node/1'), hasLength(2));
      expect(reloaded.pricesFor('node/1').first.amount, 3.5);

      await reloaded.remove(second);
      expect(reloaded.pricesFor('node/1'), hasLength(1));
      expect(reloaded.pricesFor('node/1').single.amount, 6.5);
    });

    test('loads legacy JSON entries without shared/happy-hour fields', () async {
      final storage = InMemoryStorage()
        ..values[UserPriceStore.storageKey] = jsonEncode([
          {
            'id': 'legacy-1',
            'barId': 'node/1',
            'drink': 'pint',
            'amount': 5.8,
            'recordedAt': '2026-12-10T18:00:00.000',
          },
        ]);
      final store = UserPriceStore(storage);
      await store.load();
      final loaded = store.pricesFor('node/1').single;
      expect(loaded.amount, 5.8);
      expect(loaded.currencyCode, 'EUR');
      expect(loaded.isHappyHour, isFalse);
      expect(loaded.isShared, isFalse);
      expect(loaded.pendingSync, isFalse);
      expect(store.canDelete(loaded), isTrue);
    });

    test('persists and reloads foreign currency prices (CZK)', () async {
      final storage = InMemoryStorage();
      final store = UserPriceStore(storage);
      await store.load();

      final saved = await store.add(
        barId: 'node/cz1',
        drink: DrinkType.pint,
        amount: 65,
        currencyCode: 'CZK',
      );
      expect(saved.currencyCode, 'CZK');

      final reloaded = UserPriceStore(storage);
      await reloaded.load();
      final loaded = reloaded.pricesFor('node/cz1').single;
      expect(loaded.amount, 65.0);
      expect(loaded.currencyCode, 'CZK');
      expect(loaded.currency, AppCurrency.czk);
    });

    test('ignores corrupted JSON gracefully', () async {
      final storage = InMemoryStorage()
        ..values[UserPriceStore.storageKey] = '{not-valid-json';
      final store = UserPriceStore(storage);
      await store.load();
      expect(store.pricesFor('node/1'), isEmpty);
    });
  });

  group('UserPriceStore (shared Firebase sync)', () {
    test('syncs community prices, enforces ownership on delete, and caches by TTL', () async {
      final storage = InMemoryStorage();
      var now = DateTime(2026, 12, 15, 18, 0);
      final remote = _FakeRemotePriceRepository(userId: 'uid-me')
        ..remoteByBar['node/1'] = [
          UserPrice(
            id: 'community-1',
            barId: 'node/1',
            drink: DrinkType.pint,
            amount: 5.0,
            recordedAt: DateTime(2026, 12, 15, 17, 0),
            isHappyHour: true,
            authorId: 'uid-other',
            isShared: true,
          ),
        ];

      final store = UserPriceStore(
        storage,
        remote: remote,
        clock: () => now,
        syncCacheTtl: const Duration(minutes: 5),
      );
      await store.load();
      expect(store.isRemoteEnabled, isTrue);

      await store.syncBars(const ['node/1']);
      expect(remote.fetchCalls, 1);
      final community = store.pricesFor('node/1').single;
      expect(community.id, 'community-1');
      expect(store.isMine(community), isFalse);
      expect(store.canDelete(community), isFalse);

      // Attempting to delete another user's price is ignored.
      await store.remove(community);
      expect(store.pricesFor('node/1'), hasLength(1));
      expect(remote.deletedIds, isEmpty);

      // Repeated sync within TTL uses cache (0 extra remote reads).
      await store.syncBars(const ['node/1']);
      expect(remote.fetchCalls, 1);

      // Clearing cache forces a fresh remote fetch.
      store.clearSyncCache();
      await store.syncBars(const ['node/1']);
      expect(remote.fetchCalls, 2);

      // Adding a price publishes it remotely and allows the author to delete it.
      final mine = await store.add(
        barId: 'node/1',
        drink: DrinkType.pint,
        amount: 6.2,
      );
      expect(mine.isShared, isTrue);
      expect(mine.pendingSync, isFalse);
      expect(store.canDelete(mine), isTrue);
      expect(store.pricesFor('node/1').map((p) => p.id), [mine.id, 'community-1']);

      await store.remove(mine);
      expect(remote.deletedIds, [mine.id]);
      expect(store.pricesFor('node/1').map((p) => p.id), ['community-1']);
    });

    test('queues offline adds and deletes and syncs once back online', () async {
      final storage = InMemoryStorage();
      final now = DateTime(2026, 12, 15, 19, 0);
      final remote = _FakeRemotePriceRepository(userId: 'uid-me');

      final store = UserPriceStore(storage, remote: remote, clock: () => now);
      await store.load();

      // Publish one price while online, then go offline.
      final published = await store.add(
        barId: 'node/1',
        drink: DrinkType.coffee,
        amount: 2.5,
      );
      remote.shouldFail = true;

      // Delete published price offline + add a new price offline.
      await store.remove(published);
      final offlinePrice = await store.add(
        barId: 'node/1',
        drink: DrinkType.pint,
        amount: 4.8,
        isHappyHour: true,
      );
      expect(offlinePrice.pendingSync, isTrue);
      expect(offlinePrice.isShared, isFalse);
      expect(store.pendingSyncCount, 1);
      expect(store.pricesFor('node/1').map((p) => p.id), [offlinePrice.id]);

      // Reload from disk while still offline: pending state is preserved.
      final reloaded = UserPriceStore(storage, remote: remote, clock: () => now);
      await reloaded.load();
      expect(reloaded.pendingSyncCount, 1);
      expect(reloaded.pricesFor('node/1').single.amount, 4.8);

      // Back online: syncBars uploads pending add and replays pending delete.
      remote.shouldFail = false;
      await reloaded.syncBars(const ['node/1']);

      expect(remote.deletedIds, [published.id]);
      expect(reloaded.pendingSyncCount, 0);
      final synced = reloaded.pricesFor('node/1').single;
      expect(synced.isShared, isTrue);
      expect(synced.pendingSync, isFalse);
      expect(synced.isHappyHour, isTrue);
      expect(synced.amount, 4.8);
    });
  });

  group('highlightPrice', () {
    const barWithOsm = Bar(
      id: 'node/1',
      name: 'Pub',
      category: BarCategory.pub,
      position: LatLng(53.3498, -6.2603),
      osmPrices: [
        OsmPrice(label: 'Cocktail', value: '12 EUR'),
        OsmPrice(label: 'Pinte', value: '6.20 EUR'),
      ],
    );

    test('uses lowest OSM price when no user prices exist', () {
      final highlight = highlightPrice(barWithOsm, const []);
      expect(highlight, isNotNull);
      expect(highlight!.amount, 6.2);
      expect(highlight.isUserPrice, isFalse);
      expect(highlight.display, 'Pinte 6,20 €');
    });

    test('prioritizes most recent user pint over cheaper user drink', () {
      final highlight = highlightPrice(barWithOsm, [
        UserPrice(
          id: '1',
          barId: 'node/1',
          drink: DrinkType.coffee,
          amount: 2.5,
          recordedAt: DateTime(2026, 12, 14, 19),
        ),
        UserPrice(
          id: '2',
          barId: 'node/1',
          drink: DrinkType.pint,
          amount: 7.0,
          recordedAt: DateTime(2026, 12, 14, 18),
        ),
        UserPrice(
          id: '3',
          barId: 'node/1',
          drink: DrinkType.pint,
          amount: 6.5,
          recordedAt: DateTime(2026, 12, 14, 20),
        ),
      ]);
      expect(highlight, isNotNull);
      expect(highlight!.amount, 6.5);
      expect(highlight.label, 'Pinte');
      expect(highlight.isUserPrice, isTrue);
    });

    test('formats happy hour badge in highlight label', () {
      final highlight = highlightPrice(barWithOsm, [
        UserPrice(
          id: 'hh-1',
          barId: 'node/1',
          drink: DrinkType.pint,
          amount: 4.5,
          recordedAt: DateTime(2026, 12, 15, 18),
          isHappyHour: true,
          isShared: true,
        ),
      ]);
      expect(highlight, isNotNull);
      expect(highlight!.display, 'Pinte (HH) 4,50 €');
      expect(highlight.isShared, isTrue);
      expect(highlight.isHappyHour, isTrue);
    });

    test('parses CZK OSM prices and compares cross-currency prices accurately', () {
      const pragueBar = Bar(
        id: 'node/cz',
        name: 'U Zlatého Tygra',
        category: BarCategory.pub,
        position: LatLng(50.0865, 14.4178),
        osmPrices: [
          OsmPrice(label: 'Cocktail', value: '5.00 EUR'), // ~125 CZK
          OsmPrice(label: 'Pinte', value: '65 Kč'), // ~2.60 EUR
        ],
      );
      final highlight = highlightPrice(pragueBar, const []);
      expect(highlight, isNotNull);
      expect(highlight!.amount, 65.0);
      expect(highlight.currencyCode, 'CZK');
      expect(highlight.display, 'Pinte 65 Kč');

      // Unitless OSM tag in Czech Republic falls back to CZK.
      const unitlessPragueBar = Bar(
        id: 'node/cz2',
        name: 'Lokál',
        category: BarCategory.pub,
        position: LatLng(50.0882, 14.4250),
        osmPrices: [OsmPrice(label: 'Pinte', value: '69')],
      );
      final unitlessHighlight = highlightPrice(unitlessPragueBar, const []);
      expect(unitlessHighlight?.currencyCode, 'CZK');
      expect(unitlessHighlight?.display, 'Pinte 69 Kč');
    });

    test('returns null when neither user nor OSM prices exist', () {
      const emptyBar = Bar(
        id: 'node/2',
        name: 'No Price',
        category: BarCategory.bar,
        position: LatLng(48.8566, 2.3522),
      );
      expect(highlightPrice(emptyBar, const []), isNull);
    });
  });
}
