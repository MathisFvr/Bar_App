# Bar App

Application mobile Android (Flutter) permettant de trouver les bars, pubs et biergartens les plus proches en **France** et en **Irlande**, avec affichage des prix lorsqu'ils sont disponibles.

## Fonctionnalités

- **Localisation automatique + recherche libre sur carte** : trouve les bars autour de votre position GPS ou dans n'importe quelle zone déplacée sur la carte.
- **Couverture France et Irlande** : filtre OpenStreetMap sur `FR` et `IE` (bars, pubs, biergartens).
- **Double vue simple** :
  - **Liste** structurée en deux espaces : **Le bar le plus proche** (recherché automatiquement quelle que soit la distance, même s'il est hors du rayon choisi) puis **les autres bars dans la zone**, triables par **Distance** ou par **Prix**, avec choix du rayon (`500 m`, `1 km`, `2 km`, `5 km`, `10 km`).
  - **Carte interactive** (OpenStreetMap) avec mise en avant du bar le plus proche, marqueurs de prix et bouton *« Chercher dans cette zone »*.
- **Prix disponibles + relevés personnels** :
  - Affiche les prix publiés dans OpenStreetMap lorsqu'ils existent.
  - Permet de noter un prix constaté sur place (pinte, demi, cocktail, etc.), sauvegardé sur le téléphone et immédiatement utilisé pour le tri et l'affichage.
- **Fiche bar pratique** : itinéraire (Google Maps / Waze / OsmAnd…), horaires, happy hours, téléphone, site web, carte/menu et lien direct vers la fiche OpenStreetMap.
- **Résilience réseau** : interroge Overpass (complet, avec rotation entre plusieurs serveurs) et Nominatim en parallèle pour afficher les premiers résultats rapidement et garder un secours si Overpass est saturé.

## Télécharger et installer l'APK sur mobile

Chaque mise à jour sur `main` (ou sur un tag `v*`) compile, teste et publie automatiquement un APK prêt à installer dans l'onglet **Releases** de GitHub :

1. Depuis votre téléphone Android, ouvrez la page **Releases** du dépôt (`https://github.com/MathisFvr/Bar_App/releases`).
2. Téléchargez **`bar-app.apk`**.
3. Ouvrez le fichier téléchargé et autorisez l'installation depuis cette source si Android le demande.

> **Astuce pour les mises à jour futures** : par défaut, l'APK est signé avec la clé debug générée par l'environnement de build. Si vous souhaitez installer les futures versions par-dessus une version existante sans désinstaller l'application, générez un keystore Android une seule fois et ajoutez ces 4 secrets dans *Settings → Secrets and variables → Actions* :
> `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.

## Architecture (pensée pour ajouter des features facilement)

Le code est organisé par fonctionnalité dans `lib/` avec des interfaces découplées :

```text
lib/
├── main.dart                         # Point d'entrée
├── app.dart                          # Thème Material 3 clair/sombre et MaterialApp
├── app_dependencies.dart             # Injection de toutes les dépendances
├── core/
│   ├── config/app_config.dart        # Pays, rayons, endpoints, limites
│   └── utils/                        # Calculs géo, formatage FR, ouverture de liens
└── features/
    ├── bars/
    │   ├── domain/bar.dart           # Modèle métier Bar / BarCategory / OsmPrice
    │   ├── data/
    │   │   ├── bar_data_source.dart  # Interface BarDataSource
    │   │   ├── overpass_bar_source.dart
    │   │   ├── nominatim_bar_source.dart
    │   │   ├── osm_tag_parser.dart
    │   │   └── bar_repository.dart   # Cache, fusion, stratégie rapide + complet
    │   └── presentation/
    │       ├── bars_controller.dart  # État, tri, gestion des recherches
    │       ├── home_screen.dart      # Navigation Liste / Carte, rayon, statuts
    │       ├── bar_details_sheet.dart# Fiche bar + ajout/suppression de prix
    │       └── widgets/              # BarListView, BarMapView
    ├── location/
    │   └── location_service.dart     # Abstraction GPS (geolocator)
    └── prices/
        ├── domain/                   # UserPrice, DrinkType, PriceHighlight
        └── data/user_price_store.dart# Persistance locale (KeyValueStorage)
```

### Exemples d'extensions rapides

- **Ajouter un pays** : ajoutez son code ISO dans `AppConfig.supportedCountryCodes` (`lib/core/config/app_config.dart`).
- **Brancher un backend de prix partagés** : implémentez `BarDataSource` (ou remplacez `UserPriceStore` / `KeyValueStorage`) et injectez-le dans `AppDependencies.create()` (`lib/app_dependencies.dart`) sans modifier les écrans.
- **Ajouter un nouvel onglet (ex. Favoris, Filtres)** : créez `lib/features/favorites/`, enregistrez son store dans `AppDependencies`, puis ajoutez une `NavigationDestination` dans `HomeScreen`.

## Développement local

Prérequis : Flutter SDK (stable, Dart ≥ 3.14) et Android SDK (API 36) pour compiler l'APK.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

L'APK généré se trouve dans `build/app/outputs/flutter-apk/app-release.apk`.

## Données & Licence

Données cartographiques et bars fournis par les contributeurs [OpenStreetMap](https://www.openstreetmap.org/copyright) (licence ODbL).
