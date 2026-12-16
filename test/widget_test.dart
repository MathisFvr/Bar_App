import 'package:bar_app/app.dart';
import 'package:bar_app/app_dependencies.dart';
import 'package:bar_app/features/bars/data/bar_data_source.dart';
import 'package:bar_app/features/bars/data/bar_repository.dart';
import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/bars/presentation/home_screen.dart';
import 'package:bar_app/features/location/location_service.dart';
import 'package:bar_app/features/prices/data/remote_price_repository.dart';
import 'package:bar_app/features/prices/data/user_price_store.dart';
import 'package:bar_app/features/prices/domain/currency.dart';
import 'package:bar_app/features/prices/domain/user_price.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class _FakeRemotePrices implements RemotePriceRepository {
  _FakeRemotePrices(this.byBar);

  final Map<String, List<UserPrice>> byBar;
  int nextId = 1;

  @override
  String? get currentUserId => 'uid-me';

  @override
  Future<void> init() async {}

  @override
  Future<Map<String, List<UserPrice>>> fetchForBars(
    Iterable<String> barIds,
  ) async =>
      {for (final id in barIds) id: List<UserPrice>.from(byBar[id] ?? const [])};

  @override
  Future<UserPrice> addPrice({
    required String barId,
    required DrinkType drink,
    required double amount,
    String currencyCode = AppCurrency.defaultCode,
    required bool isHappyHour,
    required DateTime recordedAt,
  }) async {
    final created = UserPrice(
      id: 'shared-${nextId++}',
      barId: barId,
      drink: drink,
      amount: amount,
      currencyCode: currencyCode,
      recordedAt: recordedAt,
      isHappyHour: isHappyHour,
      authorId: currentUserId,
      isShared: true,
    );
    byBar.putIfAbsent(barId, () => []).insert(0, created);
    return created;
  }

  @override
  Future<void> deletePrice(String priceId) async {
    for (final list in byBar.values) {
      list.removeWhere((p) => p.id == priceId);
    }
  }
}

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
  Stream<LatLng> positionStream() => const Stream<LatLng>.empty();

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

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '5,50',
    );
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
    expect(find.text('Prague'), findsOneWidget);
    expect(find.text('Riga'), findsOneWidget);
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

  testWidgets(
    'displays community prices, hides delete on others, and shares happy hour price',
    (tester) async {
      final remote = _FakeRemotePrices({
        'node/1': [
          UserPrice(
            id: 'community-1',
            barId: 'node/1',
            drink: DrinkType.pint,
            amount: 6.0,
            recordedAt: DateTime(2026, 12, 15, 17, 0),
            authorId: 'uid-someone-else',
            isShared: true,
          ),
        ],
      });
      final priceStore = UserPriceStore(InMemoryStorage(), remote: remote);
      await priceStore.load();

      final dependencies = AppDependencies(
        barRepository: BarRepository(
          primary: _FakeBarSource(const [
            Bar(
              id: 'node/1',
              name: 'Le Zinc Partagé',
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

      // Community price is synced and shown on the card.
      expect(find.text('Pinte 6,00 €'), findsOneWidget);

      // Open bar details: community price has no delete icon.
      await tester.tap(find.text('Le Zinc Partagé'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Partagé par la communauté'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsNothing);

      // Record a new Happy hour price and share it.
      await tester.tap(find.text('Noter un prix'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tarif Happy hour'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '4,50',
      );
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();

      expect(find.text('Pinte · Happy hour'), findsOneWidget);
      expect(find.text('4,50 €'), findsOneWidget);
      expect(find.textContaining('Noté par vous'), findsOneWidget);
      // Only the user's own shared price has a delete button.
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    },
  );

  testWidgets('filters bars in the current area from the search bar', (
    tester,
  ) async {
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    final dependencies = AppDependencies(
      barRepository: BarRepository(
        primary: _FakeBarSource(const [
          Bar(
            id: 'node/1',
            name: 'Le Café de l’Étoile',
            category: BarCategory.bar,
            position: LatLng(48.8568, 2.3524),
            address: '10 Rue de Rivoli, Paris',
          ),
          Bar(
            id: 'node/2',
            name: 'The Irish Rover',
            category: BarCategory.pub,
            position: LatLng(48.8590, 2.3522),
          ),
        ]),
      ),
      locationService: _FakeLocationService(const LocationFound(paris)),
      priceStore: priceStore,
      tileProvider: _TestTileProvider(),
    );

    await tester.pumpWidget(BarApp(dependencies: dependencies));
    await tester.pumpAndSettle();

    final searchField = find.byKey(HomeScreen.searchFieldKey);
    expect(searchField, findsOneWidget);

    // Search with accent-insensitive query matching only the first bar.
    await tester.enterText(searchField, 'cafe');
    await tester.pumpAndSettle();

    expect(find.text('Résultats dans le secteur'), findsOneWidget);
    expect(find.text('1 résultat · 1 km'), findsOneWidget);
    expect(find.text('Le Café de l’Étoile'), findsOneWidget);
    expect(find.text('The Irish Rover'), findsNothing);

    // Search with no match shows empty card and allows clearing.
    await tester.enterText(searchField, 'introuvable');
    await tester.pumpAndSettle();

    expect(
      find.text('Aucun bar trouvé pour « introuvable » dans un rayon de 1 km.'),
      findsOneWidget,
    );

    // Map tab also reflects the empty search filter cleanly.
    await tester.tap(find.text('Carte'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun bar pour « introuvable »'), findsOneWidget);

    // Switch back to Liste and clear search via the button.
    await tester.tap(find.text('Liste'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Effacer la recherche'));
    await tester.pumpAndSettle();

    expect(find.text('Le bar le plus proche'), findsOneWidget);
    expect(find.text('Le Café de l’Étoile'), findsOneWidget);
    expect(find.text('The Irish Rover'), findsOneWidget);
  });

  testWidgets('defaults add-price dialog to CZK for Czech bars and allows recording Kč prices', (
    tester,
  ) async {
    const prague = LatLng(50.0755, 14.4378);
    final priceStore = UserPriceStore(InMemoryStorage());
    await priceStore.load();

    final dependencies = AppDependencies(
      barRepository: BarRepository(
        primary: _FakeBarSource(const [
          Bar(
            id: 'node/cz-pub',
            name: 'Lokál Dlouhááá',
            category: BarCategory.pub,
            position: prague,
            countryCode: 'CZ',
          ),
        ]),
      ),
      locationService: _FakeLocationService(const LocationFound(prague)),
      priceStore: priceStore,
      tileProvider: _TestTileProvider(),
    );

    await tester.pumpWidget(BarApp(dependencies: dependencies));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lokál Dlouhááá'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Noter un prix'));
    await tester.pumpAndSettle();

    // CZK is automatically pre-selected for a Czech bar.
    expect(find.text('Prix (CZK)'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '75',
    );
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(find.text('75 Kč'), findsOneWidget);
    expect(priceStore.pricesFor('node/cz-pub').single.currencyCode, 'CZK');

    // Dismiss sheet and verify the list shows the CZK highlight.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Pinte 75 Kč'), findsOneWidget);
  });
}
