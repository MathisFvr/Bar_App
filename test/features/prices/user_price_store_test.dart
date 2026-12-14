import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/prices/data/user_price_store.dart';
import 'package:bar_app/features/prices/domain/price_highlight.dart';
import 'package:bar_app/features/prices/domain/user_price.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('UserPriceStore', () {
    test('persists, reloads, orders newest first, and deletes prices', () async {
      final storage = InMemoryStorage();
      var now = DateTime(2026, 12, 14, 18, 0);
      final store = UserPriceStore(storage, clock: () => now);
      await store.load();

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

    test('ignores corrupted JSON gracefully', () async {
      final storage = InMemoryStorage()
        ..values[UserPriceStore.storageKey] = '{not-valid-json';
      final store = UserPriceStore(storage);
      await store.load();
      expect(store.pricesFor('node/1'), isEmpty);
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
