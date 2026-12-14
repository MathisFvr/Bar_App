import 'package:bar_app/features/bars/data/bar_data_source.dart';
import 'package:bar_app/features/bars/data/bar_repository.dart';
import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/bars/presentation/bars_controller.dart';
import 'package:bar_app/features/location/location_service.dart';
import 'package:bar_app/features/prices/data/user_price_store.dart';
import 'package:bar_app/features/prices/domain/user_price.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _StubLocationService implements LocationService {
  _StubLocationService(this.result);

  LocationResult result;

  @override
  Future<LocationResult> currentPosition() async => result;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;
}

class _StubBarSource implements BarDataSource {
  _StubBarSource(this.bars);

  List<Bar> bars;

  @override
  String get name => 'Stub';

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) async => bars;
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

    controller.setSortMode(SortMode.price);
    expect(
      controller.bars.map((b) => b.bar.id),
      ['node/far', 'node/mid', 'node/close'],
    );

    // Adding a user price updates sorting immediately.
    await priceStore.add(
      barId: 'node/close',
      drink: DrinkType.pint,
      amount: 4.9,
    );
    expect(
      controller.bars.map((b) => b.bar.id),
      ['node/close', 'node/far', 'node/mid'],
    );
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
}
