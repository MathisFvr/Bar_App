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
}
