import 'package:bar_app/app.dart';
import 'package:bar_app/app_dependencies.dart';
import 'package:bar_app/features/bars/data/bar_data_source.dart';
import 'package:bar_app/features/bars/data/bar_repository.dart';
import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/location/location_service.dart';
import 'package:bar_app/features/prices/data/user_price_store.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class _TestTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeLocationService implements LocationService {
  _FakeLocationService(this.result);

  final LocationResult result;

  @override
  Future<LocationResult> currentPosition() async => result;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;
}

class _FakeBarSource implements BarDataSource {
  _FakeBarSource(this.bars);

  final List<Bar> bars;

  @override
  String get name => 'Fake';

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) async => bars;
}

class _RadiusFakeBarSource implements BarDataSource {
  _RadiusFakeBarSource(this._handler);

  final Future<List<Bar>> Function(LatLng center, int radiusMeters) _handler;

  @override
  String get name => 'RadiusFake';

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) =>
      _handler(center, radiusMeters);
}

void main() {
  const paris = LatLng(48.8566, 2.3522);

  testWidgets('displays nearby bars, opens details, and saves a user price', (
    tester,
  ) async {
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    final dependencies = AppDependencies(
      barRepository: BarRepository(
        primary: _FakeBarSource(const [
          Bar(
            id: 'node/1',
            name: 'Le Comptoir Parisien',
            category: BarCategory.bar,
            position: LatLng(48.8568, 2.3524),
            address: '10 Rue de Rivoli, 75004 Paris',
            happyHours: '17:00-20:00',
          ),
          Bar(
            id: 'node/2',
            name: 'The Irish Rover',
            category: BarCategory.pub,
            position: LatLng(48.8590, 2.3522),
            osmPrices: [OsmPrice(label: 'Pinte', value: '6.50 EUR')],
          ),
        ]),
      ),
      locationService: _FakeLocationService(const LocationFound(paris)),
      priceStore: priceStore,
      tileProvider: _TestTileProvider(),
    );

    await tester.pumpWidget(BarApp(dependencies: dependencies));
    await tester.pumpAndSettle();

    expect(find.text('Le bar le plus proche'), findsOneWidget);
    expect(find.text('Autres bars autour de vous'), findsOneWidget);
    expect(find.text('10 km'), findsOneWidget);
    expect(find.text('Le Comptoir Parisien'), findsOneWidget);
    expect(find.text('The Irish Rover'), findsOneWidget);
    expect(find.text('Pinte 6,50 €'), findsOneWidget);

    // Open details for the first bar and record a user price.
    await tester.tap(find.text('Le Comptoir Parisien'));
    await tester.pumpAndSettle();
    expect(find.text('10 Rue de Rivoli, 75004 Paris'), findsOneWidget);

    await tester.tap(find.text('Noter un prix'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '5,50');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(find.text('5,50 €'), findsOneWidget);

    // Dismiss sheet and verify the list now displays the recorded price.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Pinte 5,50 €'), findsOneWidget);

    // Switch to the Map tab cleanly without error.
    await tester.tap(find.text('Carte'));
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  testWidgets('shows helpful fallback when location is denied', (tester) async {
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    final dependencies = AppDependencies(
      barRepository: BarRepository(primary: _FakeBarSource(const [])),
      locationService: _FakeLocationService(
        const LocationFailed(LocationIssue.permissionDenied),
      ),
      priceStore: priceStore,
      tileProvider: _TestTileProvider(),
    );

    await tester.pumpWidget(BarApp(dependencies: dependencies));
    await tester.pumpAndSettle();

    expect(find.textContaining('refusé'), findsOneWidget);
    expect(find.text('Paris'), findsOneWidget);
    expect(find.text('Dublin'), findsOneWidget);
  });

  testWidgets('shows closest bar outside zone and supports 10 km search', (
    tester,
  ) async {
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    const remoteBar = Bar(
      id: 'node/far',
      name: 'Le Refuge des Montagnes',
      category: BarCategory.bar,
      position: LatLng(48.9950, 2.3522), // ~15 km north of Paris
    );

    final dependencies = AppDependencies(
      barRepository: BarRepository(
        primary: _RadiusFakeBarSource((_, radius) async {
          if (radius >= 50000) return const [remoteBar];
          return const [];
        }),
        closestSearchRadiiMeters: const [2000, 10000, 50000],
      ),
      locationService: _FakeLocationService(const LocationFound(paris)),
      priceStore: priceStore,
      tileProvider: _TestTileProvider(),
    );

    await tester.pumpWidget(BarApp(dependencies: dependencies));
    await tester.pumpAndSettle();

    // Closest bar space shows the remote bar even though zone is empty.
    expect(find.text('Le bar le plus proche'), findsOneWidget);
    expect(find.text('Le Refuge des Montagnes'), findsOneWidget);
    expect(find.text('Hors zone (1 km)'), findsOneWidget);
    expect(find.text('Aucun bar dans un rayon de 1 km.'), findsOneWidget);

    // Selecting 10 km updates the zone radius and still displays the closest bar.
    await tester.tap(find.text('10 km'));
    await tester.pumpAndSettle();
    expect(find.text('Hors zone (10 km)'), findsOneWidget);
    expect(find.text('Aucun bar dans un rayon de 10 km.'), findsOneWidget);

    // Map tab shows the floating closest-bar banner cleanly.
    await tester.tap(find.text('Carte'));
    await tester.pumpAndSettle();
    expect(find.text('Bar le plus proche (hors zone)'), findsOneWidget);
    expect(find.textContaining('Le Refuge des Montagnes'), findsOneWidget);
  });

  testWidgets('renders cleanly with 5 radius options on narrow mobile width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    final dependencies = AppDependencies(
      barRepository: BarRepository(
        primary: _FakeBarSource(const [
          Bar(
            id: 'node/1',
            name: 'Le Comptoir',
            category: BarCategory.bar,
            position: LatLng(48.8568, 2.3524),
          ),
        ]),
      ),
      locationService: _FakeLocationService(const LocationFound(paris)),
      priceStore: priceStore,
      tileProvider: _TestTileProvider(),
    );

    await tester.pumpWidget(BarApp(dependencies: dependencies));
    await tester.pumpAndSettle();

    expect(find.text('500 m'), findsOneWidget);
    expect(find.text('10 km'), findsOneWidget);
    expect(find.text('Le bar le plus proche'), findsOneWidget);
    expect(find.text('Le Comptoir'), findsOneWidget);
    expect(find.text('Aucun autre bar dans un rayon de 1 km.'), findsOneWidget);
  });
}
