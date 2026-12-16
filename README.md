# Bar App

Android mobile app (Flutter) to find the nearest bars, pubs, and beer gardens across **France**, **Ireland**, the **Czech Republic**, and **Latvia**, with community-shared and OpenStreetMap prices in local or preferred currencies.

## Features

- **Automatic location + free map browsing**: discovers bars around your GPS position or anywhere you pan on the map, with quick-jump shortcuts to Paris, Dublin, Prague, and Riga.
- **Multi-country coverage**: filters OpenStreetMap venues in `FR`, `IE`, `CZ`, and `LV` (bars, pubs, and beer gardens).
- **Four-tab interface**:
  - **List**: organized into two sections — **Closest bar** (automatically searched regardless of distance, even outside the chosen radius) and **other bars in the area**, sortable by **Distance** or **Price** (normalized across currencies), with selectable search radius (`500 m`, `1 km`, `2 km`, `5 km`, `10 km`) and an accent-insensitive local search bar.
  - **Interactive Map** (OpenStreetMap): highlights the closest bar, displays price badges, and includes a *"Search this area"* action.
  - **Compass**: Sea of Thieves-style compass pointing to the closest bar, with live GPS updates and progressive needle agitation starting at `50 m` (stepping up every `10 m`) until full frenzy within `10 m`.
  - **Settings**: light / dark / system theme, French / English interface language, and display currency preference.
- **Foreign currency support**:
  - Automatically detects each bar's local currency (e.g., `CZK / Kč` in the Czech Republic, `EUR / €` in France, Ireland, and Latvia) and parses currency symbols/ISO codes from OpenStreetMap tags.
  - Lets you pick the currency when recording a price (`EUR`, `CZK`, `GBP`, `CHF`, `PLN`, `USD`, or any ISO 4217 code from OSM/Firestore).
  - Supports displaying prices either in each bar's local currency or converted to your preferred currency using cached ECB exchange rates (via Frankfurter API, with built-in offline fallback rates).
- **Community-shared prices + OpenStreetMap**:
  - Displays community prices synced through Firebase Cloud Firestore (free Spark plan) alongside OpenStreetMap price tags.
  - Record drink prices on the spot (pint, half pint, cocktail, etc., with an optional **Happy hour** flag), immediately reflected in sorting and markers, with automatic offline queue sync.
  - Also works completely without Firebase in local-only mode.
- **Practical bar details sheet**: turn-by-turn directions (Google Maps / Waze / OsmAnd…), opening hours, happy hours, phone, website, menu link, and direct link to edit/view on OpenStreetMap.
- **Network resilience & persistent spatial cache**: queries Overpass (full dataset, rotating across multiple endpoints) and Nominatim in parallel for fast initial results, and caches explored areas locally across refreshes and restarts.

## Download and install the APK on Android

Every push to `main` (or to a `v*` tag) automatically builds, tests, and publishes a ready-to-install APK under GitHub **Releases**:

1. On your Android phone, open the repository's **Releases** page (`https://github.com/MathisFvr/Bar_App/releases`).
2. Download **`bar-app.apk`**.
3. Open the downloaded file and allow installation from this source if prompted by Android.

### Quick extension examples

- **Add a country**: add its ISO 3166-1 alpha-2 code to `AppConfig.supportedCountryCodes` (`lib/core/config/app_config.dart`), map its local currency in `AppCurrency.countryDefaultCurrencyCodes` (`lib/features/prices/domain/currency.dart`) if it does not use EUR, and update localized country labels in `AppLocalizations`.
- **Replace the shared prices backend**: implement `RemotePriceRepository` and wire it into `UserPriceStore` in `AppDependencies.create()` (`lib/app_dependencies.dart`) without touching any UI screens.
- **Add a new tab (e.g., Favorites, Filters)**: create `lib/features/favorites/`, register its store in `AppDependencies`, and add a `NavigationDestination` in `HomeScreen`.

## Local development

Prerequisites: Flutter SDK (stable, Dart ≥ 3.14) and Android SDK (API 36) to build the APK.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The generated APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## Data & License

- Map tiles and bar data are provided by [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (ODbL license).
- Indicative currency exchange rates are fetched from [Frankfurter](https://frankfurter.dev/) (European Central Bank reference rates).
