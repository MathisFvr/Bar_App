import 'package:bar_app/features/bars/data/bar_data_source.dart';
import 'package:bar_app/features/bars/data/bar_repository.dart';
import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/bars/presentation/bars_controller.dart';
import 'package:bar_app/features/location/location_service.dart';
import 'package:bar_app/features/prices/data/remote_price_repository.dart';
import 'package:bar_app/features/prices/data/user_price_store.dart';
import 'package:bar_app/features/prices/domain/currency.dart';
import 'package:bar_app/features/prices/domain/user_price.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _StubRemotePrices implements RemotePriceRepository {
  _StubRemotePrices(this.pricesByBar);

  final Map<String, List<UserPrice>> pricesByBar;
  int fetchCalls = 0;

  @override
  String? get currentUserId => 'uid-test';

  @override
  Future<void> init() async {}

  @override
  Future<Map<String, List<UserPrice>>> fetchForBars(
    Iterable<String> barIds,
  ) async {
    fetchCalls++;
    return {
      for (final id in barIds) id: pricesByBar[id] ?? const <UserPrice>[],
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
    return UserPrice(
      id: 'remote-1',
      barId: barId,
      drink: drink,
      amount: amount,
      currencyCode: currencyCode,
      recordedAt: recordedAt,
      isHappyHour: isHappyHour,
      authorId: currentUserId,
      isShared: true,
    );
  }

  @override
  Future<void> deletePrice(String priceId) async {}
}

class _StubLocationService implements LocationService {
  _StubLocationService(this.result);

  LocationResult result;

  @override
  Future<LocationResult> currentPosition() async => result;

  @override
  Stream<LatLng> positionStream() => const Stream<LatLng>.empty();

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;
}

class _StubBarSource implements BarDataSource {
  _StubBarSource(this.bars);

  List<Bar> bars;
  int calls = 0;

  @override
  String get name => 'Stub';

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) async {
    calls++;
    return bars;
  }
}

class _RadiusBarSource implements BarDataSource {
  _RadiusBarSource(this._handler);

  final Future<List<Bar>> Function(LatLng center, int radiusMeters) _handler;
  final List<int> queriedRadii = [];

  @override
  String get name => 'RadiusStub';

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) {
    queriedRadii.add(radiusMeters);
    return _handler(center, radiusMeters);
  }
}

void main() {
  const dublin = LatLng(53.3498, -6.2603);
  final sampleBars = [
    const Bar(
      id: 'node/far',
      name: 'Far Cheap Pub',
      category: BarCategory.pub,
      position: LatLng(53.3530, -6.2603),
      osmPrices: [OsmPrice(label: 'Pinte', value: '5.50 EUR')],
    ),
    const Bar(
      id: 'node/close',
      name: 'Closest Pub',
      category: BarCategory.pub,
      position: LatLng(53.3499, -6.2603),
    ),
    const Bar(
      id: 'node/mid',
      name: 'Mid Priced Pub',
      category: BarCategory.pub,
      position: LatLng(53.3510, -6.2603),
      osmPrices: [OsmPrice(label: 'Pinte', value: '7.00 EUR')],
    ),
  ];

  test('locates user, sorts by distance by default, then sorts by price', () async {
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();
    final controller = BarsController(
      repository: BarRepository(primary: _StubBarSource(sampleBars)),
      locationService: _StubLocationService(const LocationFound(dublin)),
      priceStore: priceStore,
    );
    addTearDown(controller.dispose);

    await controller.start();

    expect(controller.status, SearchStatus.loaded);
    expect(controller.isSearchAroundUser, isTrue);
    expect(
      controller.bars.map((b) => b.bar.id),
      ['node/close', 'node/mid', 'node/far'],
    );
    expect(controller.closestBar?.bar.id, 'node/close');
    expect(controller.isClosestOutsideZone, isFalse);
    expect(
      controller.otherBars.map((b) => b.bar.id),
      ['node/mid', 'node/far'],
    );

    controller.setSortMode(SortMode.price);
    expect(
      controller.bars.map((b) => b.bar.id),
      ['node/far', 'node/mid', 'node/close'],
    );
    // Closest bar stays the nearest regardless of price sort, and otherBars
    // lists the remaining zone bars sorted by price.
    expect(controller.closestBar?.bar.id, 'node/close');
    expect(
      controller.otherBars.map((b) => b.bar.id),
      ['node/far', 'node/mid'],
    );

    // Adding a user price updates sorting and closestBar price immediately.
    await priceStore.add(
      barId: 'node/close',
      drink: DrinkType.pint,
      amount: 4.9,
    );
    expect(
      controller.bars.map((b) => b.bar.id),
      ['node/close', 'node/far', 'node/mid'],
    );
    expect(controller.closestBar?.price?.amount, 4.9);
  });

  test('finds closest bar outside the selected zone when zone is empty', () async {
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    const remoteBar = Bar(
      id: 'node/remote',
      name: 'Le Bar du Village Voisin',
      category: BarCategory.pub,
      position: LatLng(53.4850, -6.2603), // ~15 km north of Dublin
    );

    final source = _RadiusBarSource((_, radius) async {
      if (radius >= 50000) return const [remoteBar];
      return const [];
    });

    final controller = BarsController(
      repository: BarRepository(
        primary: source,
        closestSearchRadiiMeters: const [2000, 10000, 50000],
      ),
      locationService: _StubLocationService(const LocationFound(dublin)),
      priceStore: priceStore,
    );
    addTearDown(controller.dispose);

    await controller.start();

    expect(controller.status, SearchStatus.loaded);
    expect(controller.bars, isEmpty);
    expect(controller.otherBars, isEmpty);
    expect(controller.isSearchingClosest, isFalse);
    expect(controller.isClosestOutsideZone, isTrue);
    expect(controller.closestBar?.bar.id, 'node/remote');
    expect(controller.closestBar!.distanceMeters, greaterThan(10000));
    expect(source.queriedRadii, [1000, 2000, 10000, 50000]);

    // Recording a user price updates the outside-zone closest bar as well.
    await priceStore.add(
      barId: 'node/remote',
      drink: DrinkType.pint,
      amount: 5.8,
    );
    expect(controller.closestBar?.price?.amount, 5.8);
  });

  test('supports 10 km radius and recovers after closest-bar search error', () async {
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    var shouldFailExpanded = true;
    const remoteBar = Bar(
      id: 'node/remote',
      name: 'Auberge Lointaine',
      category: BarCategory.bar,
      position: LatLng(53.5000, -6.2603),
    );

    final source = _RadiusBarSource((_, radius) async {
      if (radius <= 10000) return const [];
      if (shouldFailExpanded) {
        throw const BarSourceException('timeout');
      }
      return const [remoteBar];
    });

    final controller = BarsController(
      repository: BarRepository(
        primary: source,
        closestSearchRadiiMeters: const [2000, 10000, 50000],
      ),
      locationService: _StubLocationService(const LocationFound(dublin)),
      priceStore: priceStore,
    );
    addTearDown(controller.dispose);

    controller.setRadius(10000);
    await controller.search(dublin);

    expect(controller.radiusMeters, 10000);
    expect(controller.closestBar, isNull);
    expect(controller.closestSearchError, isNotNull);

    shouldFailExpanded = false;
    await controller.retryClosestSearch();
    expect(controller.closestSearchError, isNull);
    expect(controller.closestBar?.bar.id, 'node/remote');
    expect(controller.isClosestOutsideZone, isTrue);
  });

  test('syncs shared community prices automatically and refreshes prices without re-fetching cached bars', () async {
    final barSource = _StubBarSource(sampleBars);
    final remote = _StubRemotePrices({
      'node/close': [
        UserPrice(
          id: 'shared-1',
          barId: 'node/close',
          drink: DrinkType.pint,
          amount: 4.5,
          recordedAt: DateTime(2026, 12, 15, 18, 0),
          isHappyHour: true,
          authorId: 'uid-community',
          isShared: true,
        ),
      ],
    });
    final priceStore = UserPriceStore(InMemoryStorage(), remote: remote);
    await priceStore.load();

    final controller = BarsController(
      repository: BarRepository(primary: barSource),
      locationService: _StubLocationService(const LocationFound(dublin)),
      priceStore: priceStore,
    );
    addTearDown(controller.dispose);

    await controller.start();
    // Allow microtasks from unawaited syncBars to settle.
    await Future<void>.delayed(Duration.zero);

    expect(barSource.calls, 1);
    expect(remote.fetchCalls, 1);
    expect(controller.closestBar?.price?.amount, 4.5);
    expect(controller.closestBar?.price?.display, 'Pinte (HH) 4,50 €');

    controller.setSortMode(SortMode.price);
    expect(
      controller.bars.map((b) => b.bar.id),
      ['node/close', 'node/far', 'node/mid'],
    );

    // Refresh reuses cached bars (0 extra Overpass calls) and refreshes prices.
    await controller.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(barSource.calls, 1);
    expect(remote.fetchCalls, 2);
    expect(controller.bars, hasLength(3));
  });

  test('refresh retries bar search when previous result was degraded', () async {
    var failPrimary = true;
    final primary = _RadiusBarSource((_, _) async {
      if (failPrimary) throw const BarSourceException('502');
      return sampleBars;
    });
    final quick = _StubBarSource([sampleBars[1]]);
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    final controller = BarsController(
      repository: BarRepository(primary: primary, quick: quick),
      locationService: _StubLocationService(const LocationFound(dublin)),
      priceStore: priceStore,
    );
    addTearDown(controller.dispose);

    await controller.start();
    expect(controller.isDegraded, isTrue);
    expect(controller.bars, hasLength(1));

    // When primary recovers, refresh reloads full list.
    failPrimary = false;
    await controller.refresh();
    expect(controller.isDegraded, isFalse);
    expect(controller.bars, hasLength(3));
  });

  test('filters discovered bars locally by name, address and category with accent folding', () async {
    final barsWithDetails = [
      const Bar(
        id: 'node/cafe',
        name: 'Le Café de l’Étoile',
        category: BarCategory.bar,
        position: LatLng(53.3499, -6.2603),
        address: '12 Rue de Rivoli, Paris',
        osmPrices: [OsmPrice(label: 'Pinte', value: '6.50 EUR')],
      ),
      const Bar(
        id: 'node/pub',
        name: 'O’Sullivan Pub',
        category: BarCategory.pub,
        position: LatLng(53.3510, -6.2603),
        address: '45 Boulevard Haussmann',
        osmPrices: [OsmPrice(label: 'Pinte', value: '5.00 EUR')],
      ),
      const Bar(
        id: 'node/garden',
        name: 'Jardin des Bières',
        category: BarCategory.biergarten,
        position: LatLng(53.3530, -6.2603),
        address: '8 Rue de Rivoli',
      ),
    ];
    final source = _StubBarSource(barsWithDetails);
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    final controller = BarsController(
      repository: BarRepository(primary: source),
      locationService: _StubLocationService(const LocationFound(dublin)),
      priceStore: priceStore,
    );
    addTearDown(controller.dispose);

    await controller.start();
    expect(source.calls, 1);
    expect(controller.hasSearchQuery, isFalse);
    expect(controller.filteredBars, hasLength(3));

    // Accent-insensitive name search.
    controller.setSearchQuery('cafe etoile');
    expect(controller.hasSearchQuery, isTrue);
    expect(controller.filteredTotalCount, 1);
    expect(controller.filteredBars.map((b) => b.bar.id), ['node/cafe']);
    // Closest bar remains unchanged.
    expect(controller.closestBar?.bar.id, 'node/cafe');

    // Address search matches multiple bars and respects price sort.
    controller.setSearchQuery('rivoli');
    expect(controller.filteredBars.map((b) => b.bar.id), [
      'node/cafe',
      'node/garden',
    ]);

    // Category + name token search.
    controller.setSearchQuery('pub sullivan');
    expect(controller.filteredBars.map((b) => b.bar.id), ['node/pub']);
    expect(controller.closestBar?.bar.id, 'node/cafe');

    // Clearing restores full list with 0 extra network calls.
    controller.clearSearchQuery();
    expect(controller.hasSearchQuery, isFalse);
    expect(controller.filteredBars, hasLength(3));
    expect(source.calls, 1);
  });

  test('exposes location issue when GPS permission is denied', () async {
    final priceStore = UserPriceStore(InMemoryStorage());
    final controller = BarsController(
      repository: BarRepository(primary: _StubBarSource(sampleBars)),
      locationService: _StubLocationService(
        const LocationFailed(LocationIssue.permissionDenied),
      ),
      priceStore: priceStore,
    );
    addTearDown(controller.dispose);

    await controller.start();
    expect(controller.locationIssue, LocationIssue.permissionDenied);
    expect(controller.status, SearchStatus.idle);
    expect(controller.bars, isEmpty);
  });

  test('sorts bars across currencies by normalized EUR value', () async {
    const prague = LatLng(50.0755, 14.4378);
    final mixedBars = [
      const Bar(
        id: 'node/eur-expensive',
        name: 'Tourist Bar',
        category: BarCategory.bar,
        position: LatLng(50.0756, 14.4378),
        osmPrices: [OsmPrice(label: 'Pinte', value: '5.00 EUR')], // ~125 CZK
      ),
      const Bar(
        id: 'node/czk-cheap',
        name: 'Local Pivnice',
        category: BarCategory.pub,
        position: LatLng(50.0765, 14.4378),
        osmPrices: [OsmPrice(label: 'Pinte', value: '65 CZK')], // ~2.60 EUR
      ),
      const Bar(
        id: 'node/czk-mid',
        name: 'Craft Pub',
        category: BarCategory.pub,
        position: LatLng(50.0770, 14.4378),
        osmPrices: [OsmPrice(label: 'Pinte', value: '95 Kč')], // ~3.80 EUR
      ),
    ];

    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();
    final controller = BarsController(
      repository: BarRepository(primary: _StubBarSource(mixedBars)),
      locationService: _StubLocationService(const LocationFound(prague)),
      priceStore: priceStore,
    );
    addTearDown(controller.dispose);

    await controller.start();
    controller.setSortMode(SortMode.price);

    expect(
      controller.bars.map((b) => b.bar.id),
      ['node/czk-cheap', 'node/czk-mid', 'node/eur-expensive'],
    );
  });
}
