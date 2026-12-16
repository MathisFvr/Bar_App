import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

import 'core/config/app_config.dart';
import 'features/bars/data/bar_repository.dart';
import 'features/bars/data/nominatim_bar_source.dart';
import 'features/bars/data/overpass_bar_source.dart';
import 'features/compass/compass_service.dart';
import 'features/location/location_service.dart';
import 'features/prices/data/exchange_rate_service.dart';
import 'features/prices/data/firebase_auth_service.dart';
import 'features/prices/data/firestore_price_repository.dart';
import 'features/prices/data/remote_price_repository.dart';
import 'features/prices/data/user_price_store.dart';
import 'features/settings/app_settings_store.dart';

/// Conteneur des services de l'application.
///
/// Toutes les dépendances sont créées ici : pour ajouter une fonctionnalité
/// (favoris, backend de prix partagés…), on crée son service ici et on le
/// passe aux écrans qui en ont besoin. Les tests peuvent fournir leurs
/// propres implémentations.
class AppDependencies {
  AppDependencies({
    required this.barRepository,
    required this.locationService,
    required this.priceStore,
    AppSettingsStore? settingsStore,
    ExchangeRateStore? exchangeRates,
    this.compassService = const PlatformCompassService(),
    this.tileProvider,
  })  : settingsStore = settingsStore ?? AppSettingsStore(InMemoryStorage()),
        exchangeRates = exchangeRates ?? ExchangeRateStore(InMemoryStorage());

  final BarRepository barRepository;
  final LocationService locationService;
  final UserPriceStore priceStore;
  final AppSettingsStore settingsStore;
  final ExchangeRateStore exchangeRates;
  final CompassService compassService;
  final TileProvider? tileProvider;

  static Future<AppDependencies> create() async {
    final client = http.Client();
    final storage = SharedPreferencesStorage();
    final RemotePriceRepository? remotePrices = AppConfig.isFirebaseConfigured
        ? FirestorePriceRepository(
            client: client,
            auth: FirebaseAuthService(
              client: client,
              storage: storage,
              apiKey: AppConfig.firebaseApiKey,
            ),
            projectId: AppConfig.firebaseProjectId,
            databaseId: AppConfig.firebaseDatabaseId,
          )
        : null;
    final priceStore = UserPriceStore(storage, remote: remotePrices);
    final settingsStore = AppSettingsStore(storage);
    final exchangeRates = ExchangeRateStore(storage, client: client);
    final barRepository = BarRepository(
      primary: OverpassBarSource(client: client),
      quick: NominatimBarSource(client: client),
      storage: storage,
    );
    await Future.wait([
      priceStore.load(),
      barRepository.loadCache(),
      settingsStore.load(),
      exchangeRates.load(),
    ]);
    unawaited(exchangeRates.refreshIfStale());

    return AppDependencies(
      barRepository: barRepository,
      locationService: const GeolocatorLocationService(),
      priceStore: priceStore,
      settingsStore: settingsStore,
      exchangeRates: exchangeRates,
    );
  }
}
