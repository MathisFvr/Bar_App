import 'package:bar_app/app.dart';
import 'package:bar_app/app_dependencies.dart';
import 'package:bar_app/core/l10n/app_localizations.dart';
import 'package:bar_app/features/bars/data/bar_data_source.dart';
import 'package:bar_app/features/bars/data/bar_repository.dart';
import 'package:bar_app/features/bars/domain/bar.dart';
import 'package:bar_app/features/compass/compass_service.dart';
import 'package:bar_app/features/compass/presentation/bar_compass_view.dart';
import 'package:bar_app/features/compass/presentation/compass_dial_painter.dart';
import 'package:bar_app/features/location/location_service.dart';
import 'package:bar_app/features/prices/data/user_price_store.dart';
import 'package:bar_app/features/prices/domain/currency.dart';
import 'package:bar_app/features/prices/domain/price_highlight.dart';
import 'package:bar_app/features/prices/domain/user_price.dart';
import 'package:bar_app/features/settings/app_settings_store.dart';
import 'package:bar_app/features/settings/presentation/settings_view.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class _TestTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeBarSource implements BarDataSource {
  _FakeBarSource(this.bars);

  final List<Bar> bars;

  @override
  String get name => 'Fake';

  @override
  Future<List<Bar>> fetchNearby(LatLng center, int radiusMeters) async => bars;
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

class _SilentCompassService implements CompassService {
  const _SilentCompassService();

  @override
  Stream<double?> headingStream() => const Stream<double?>.empty();
}

class _ThrowingStorage implements KeyValueStorage {
  @override
  Future<String?> read(String key) => Future.error(Exception('read failed'));

  @override
  Future<void> write(String key, String value) =>
      Future.error(Exception('write failed'));
}

void main() {
  const paris = LatLng(48.8566, 2.3522);

  group('AppSettingsStore', () {
    test('defaults to system theme and French, persists and reloads changes', () async {
      final storage = InMemoryStorage();
      final store = AppSettingsStore(storage);
      await store.load();

      expect(store.themeMode, ThemeMode.system);
      expect(store.language, AppLanguage.fr);
      expect(store.locale, const Locale('fr'));
      expect(store.preferredCurrency, isNull);

      var notifications = 0;
      store.addListener(() => notifications++);

      // Setting identical value does not notify.
      await store.setThemeMode(ThemeMode.system);
      await store.setLanguage(AppLanguage.fr);
      await store.setPreferredCurrency(null);
      expect(notifications, 0);

      await store.setThemeMode(ThemeMode.dark);
      await store.setLanguage(AppLanguage.en);
      await store.setPreferredCurrency(AppCurrency.czk);
      expect(notifications, 3);
      expect(store.themeMode, ThemeMode.dark);
      expect(store.language, AppLanguage.en);
      expect(store.locale, const Locale('en'));
      expect(store.preferredCurrency, AppCurrency.czk);

      // Reload in a fresh store using the same storage.
      final reloaded = AppSettingsStore(storage);
      await reloaded.load();
      expect(reloaded.themeMode, ThemeMode.dark);
      expect(reloaded.language, AppLanguage.en);
      expect(reloaded.preferredCurrency, AppCurrency.czk);

      await reloaded.setThemeMode(ThemeMode.light);
      await reloaded.setPreferredCurrency(null);
      final reloadedLight = AppSettingsStore(storage);
      await reloadedLight.load();
      expect(reloadedLight.themeMode, ThemeMode.light);
      expect(reloadedLight.preferredCurrency, isNull);
    });

    test('falls back cleanly on unknown values or storage errors', () async {
      final storage = InMemoryStorage()
        ..values[AppSettingsStore.themeModeStorageKey] = 'invalid_theme'
        ..values[AppSettingsStore.languageStorageKey] = 'de';
      final store = AppSettingsStore(storage);
      await store.load();
      expect(store.themeMode, ThemeMode.system);
      expect(store.language, AppLanguage.fr);

      final faultyStore = AppSettingsStore(_ThrowingStorage());
      await faultyStore.load();
      await faultyStore.setThemeMode(ThemeMode.dark);
      await faultyStore.setLanguage(AppLanguage.en);
      expect(faultyStore.themeMode, ThemeMode.dark);
      expect(faultyStore.language, AppLanguage.en);
    });
  });

  group('AppLocalizations', () {
    test('formats distances, prices, labels and compass hints in FR and EN', () {
      const fr = AppLocalizations(AppLanguage.fr);
      const en = AppLocalizations(AppLanguage.en);

      expect(fr.formatDistance(1500), '1,5 km');
      expect(en.formatDistance(1500), '1.5 km');
      expect(fr.formatEuro(6.5), '6,50 €');
      expect(en.formatEuro(6.5), '€6.50');

      const userHighlight = PriceHighlight(
        label: 'Pinte (HH)',
        amount: 4.5,
        isUserPrice: true,
        drink: DrinkType.pint,
        isHappyHour: true,
      );
      expect(fr.formatPriceHighlight(userHighlight), 'Pinte (HH) 4,50 €');
      expect(en.formatPriceHighlight(userHighlight), 'Pint (HH) €4.50');

      const osmHighlight = PriceHighlight(
        label: 'Bière',
        amount: 5.0,
        isUserPrice: false,
      );
      expect(fr.formatPriceHighlight(osmHighlight), 'Bière 5,00 €');
      expect(en.formatPriceHighlight(osmHighlight), 'Beer €5.00');

      const czkHighlight = PriceHighlight(
        label: 'Pinte',
        amount: 65,
        currencyCode: 'CZK',
        isUserPrice: true,
        drink: DrinkType.pint,
      );
      expect(fr.formatPriceHighlight(czkHighlight), 'Pinte 65 Kč');
      expect(en.formatPriceHighlight(czkHighlight), 'Pint 65 Kč');
      expect(
        fr.formatPriceHighlight(
          czkHighlight,
          preferredCurrency: AppCurrency.eur,
        ),
        'Pinte ≈ 2,60 €',
      );
      expect(
        en.formatPriceHighlight(
          czkHighlight,
          preferredCurrency: AppCurrency.eur,
        ),
        'Pint ≈ €2.60',
      );

      expect(fr.categoryLabel(BarCategory.biergarten), 'Biergarten');
      expect(en.categoryLabel(BarCategory.biergarten), 'Beer garden');

      expect(fr.compassRoseLabels, ['N', 'NE', 'E', 'SE', 'S', 'SO', 'O', 'NO']);
      expect(en.compassRoseLabels, ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW']);
      expect(en.cardinalDirectionLabel(270), 'West');
      expect(en.relativeDirectionHint(0), 'Straight ahead');
      expect(en.relativeDirectionHint(90), 'Turn right');
    });
  });

  group('Settings menu widget', () {
    Future<AppDependencies> buildDependencies(InMemoryStorage storage) async {
      final priceStore = UserPriceStore(storage);
      final settingsStore = AppSettingsStore(storage);
      await Future.wait([priceStore.load(), settingsStore.load()]);

      return AppDependencies(
        barRepository: BarRepository(
          primary: _FakeBarSource(const [
            Bar(
              id: 'node/1',
              name: 'Le Comptoir Parisien',
              category: BarCategory.bar,
              position: LatLng(48.8568, 2.3524),
              address: '10 Rue de Rivoli, 75004 Paris',
              osmPrices: [OsmPrice(label: 'Pinte', value: '6.50 EUR')],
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
        settingsStore: settingsStore,
        compassService: const _SilentCompassService(),
        tileProvider: _TestTileProvider(),
      );
    }

    testWidgets(
      'switches theme between light and dark and switches language between FR and EN live',
      (tester) async {
        final storage = InMemoryStorage();
        final dependencies = await buildDependencies(storage);

        await tester.pumpWidget(BarApp(dependencies: dependencies));
        await tester.pumpAndSettle();

        // Starts in French.
        expect(find.text('Bars à proximité'), findsOneWidget);
        expect(find.text('Paramètres'), findsOneWidget);

        // Open Settings tab.
        await tester.tap(find.text('Paramètres'));
        await tester.pumpAndSettle();

        expect(find.text('Apparence'), findsOneWidget);
        expect(find.text('Langue'), findsOneWidget);

        // Switch to dark theme.
        await tester.tap(find.text('Foncé'));
        await tester.pumpAndSettle();
        expect(dependencies.settingsStore.themeMode, ThemeMode.dark);
        expect(
          Theme.of(tester.element(find.byType(SettingsView))).brightness,
          Brightness.dark,
        );

        // Switch to light theme.
        await tester.tap(find.text('Clair'));
        await tester.pumpAndSettle();
        expect(dependencies.settingsStore.themeMode, ThemeMode.light);
        expect(
          Theme.of(tester.element(find.byType(SettingsView))).brightness,
          Brightness.light,
        );

        // Switch back to dark before changing language to English.
        await tester.tap(find.text('Foncé'));
        await tester.pumpAndSettle();

        // Switch language to English.
        await tester.tap(find.byKey(SettingsView.languageOptionKey(AppLanguage.en)));
        await tester.pumpAndSettle();

        expect(dependencies.settingsStore.language, AppLanguage.en);
        expect(find.text('Appearance'), findsOneWidget);
        expect(find.text('Language'), findsOneWidget);
        expect(find.text('Dark mode active'), findsOneWidget);
        expect(find.text('List'), findsOneWidget);
        expect(find.text('Map'), findsOneWidget);
        expect(find.text('Compass'), findsOneWidget);

        // Verify List tab is localized in English.
        await tester.tap(find.text('List'));
        await tester.pumpAndSettle();
        expect(find.text('Nearby bars'), findsOneWidget);
        expect(find.text('Closest bar'), findsOneWidget);
        expect(find.text('Other bars near you'), findsOneWidget);
        expect(find.text('Pint €6.50'), findsOneWidget);

        // Verify Bar details sheet is localized in English.
        await tester.tap(find.text('Le Comptoir Parisien'));
        await tester.pumpAndSettle();
        expect(find.text('Prices'), findsOneWidget);
        expect(find.text('Add a price'), findsOneWidget);
        expect(find.text('Information'), findsOneWidget);
        expect(find.text('Directions'), findsWidgets);

        // Dismiss details sheet and check Compass tab in English.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Compass'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final dialPaint = tester.widget<CustomPaint>(
          find.byKey(BarCompassView.dialPaintKey),
        );
        final dialPainter = dialPaint.painter! as CompassDialPainter;
        expect(
          dialPainter.cardinalLabels,
          ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'],
        );

        // Switch back to French from Settings.
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(SettingsView.languageOptionKey(AppLanguage.fr)));
        await tester.pumpAndSettle();
        expect(find.text('Apparence'), findsOneWidget);
        expect(find.text('Liste'), findsOneWidget);
      },
    );

    testWidgets(
      'loads persisted dark theme and English language at startup without overflow on narrow width',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final storage = InMemoryStorage()
          ..values[AppSettingsStore.themeModeStorageKey] = 'dark'
          ..values[AppSettingsStore.languageStorageKey] = 'en';
        final dependencies = await buildDependencies(storage);

        await tester.pumpWidget(BarApp(dependencies: dependencies));
        await tester.pumpAndSettle();

        expect(find.text('Nearby bars'), findsOneWidget);
        expect(find.text('Closest bar'), findsOneWidget);

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();

        expect(
          Theme.of(tester.element(find.byType(SettingsView))).brightness,
          Brightness.dark,
        );
        expect(find.text('Appearance'), findsOneWidget);
        expect(find.text('Light'), findsOneWidget);
        expect(find.text('Dark'), findsOneWidget);
        expect(find.text('System'), findsOneWidget);
        expect(find.text('Currency'), findsOneWidget);
      },
    );

    testWidgets(
      'switches display currency live to convert CZK bar prices to EUR and back to local',
      (tester) async {
        const prague = LatLng(50.0755, 14.4378);
        final storage = InMemoryStorage();
        final priceStore = UserPriceStore(storage);
        final settingsStore = AppSettingsStore(storage);
        await Future.wait([priceStore.load(), settingsStore.load()]);

        final dependencies = AppDependencies(
          barRepository: BarRepository(
            primary: _FakeBarSource(const [
              Bar(
                id: 'node/cz-1',
                name: 'U Fleků',
                category: BarCategory.pub,
                position: prague,
                countryCode: 'CZ',
                osmPrices: [OsmPrice(label: 'Pinte', value: '65 Kč')],
              ),
            ]),
          ),
          locationService: _FakeLocationService(const LocationFound(prague)),
          priceStore: priceStore,
          settingsStore: settingsStore,
          compassService: const _SilentCompassService(),
          tileProvider: _TestTileProvider(),
        );

        await tester.pumpWidget(BarApp(dependencies: dependencies));
        await tester.pumpAndSettle();

        // Local mode (default): shows CZK directly.
        expect(find.text('Pinte 65 Kč'), findsOneWidget);

        // Switch preferred display currency to EUR in Settings.
        await tester.tap(find.text('Paramètres'));
        await tester.pumpAndSettle();
        final settingsList = find.descendant(
          of: find.byType(SettingsView),
          matching: find.byType(ListView),
        );
        await tester.drag(settingsList, const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(SettingsView.currencyOptionKey(AppCurrency.eur)),
        );
        await tester.pumpAndSettle();
        expect(dependencies.settingsStore.preferredCurrency, AppCurrency.eur);

        // Back to List: CZK price is now shown converted to EUR.
        await tester.tap(find.text('Liste'));
        await tester.pumpAndSettle();
        expect(find.text('Pinte ≈ 2,60 €'), findsOneWidget);

        // Details sheet shows both original CZK price and EUR estimate.
        await tester.tap(find.text('U Fleků'));
        await tester.pumpAndSettle();
        expect(find.text('65 Kč'), findsOneWidget);
        expect(find.text('≈ 2,60 €'), findsOneWidget);

        // Dismiss sheet and switch back to local currency in Settings.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Paramètres'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(SettingsView.localCurrencyOptionKey));
        await tester.pumpAndSettle();
        expect(dependencies.settingsStore.preferredCurrency, isNull);

        await tester.tap(find.text('Liste'));
        await tester.pumpAndSettle();
        expect(find.text('Pinte 65 Kč'), findsOneWidget);
      },
    );
  });
}
