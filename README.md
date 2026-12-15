# Bar App

Application mobile Android (Flutter) permettant de trouver les bars, pubs et biergartens les plus proches en **France**, en **Irlande** et en **République tchèque**, avec affichage des prix lorsqu'ils sont disponibles.

## Fonctionnalités

- **Localisation automatique + recherche libre sur carte** : trouve les bars autour de votre position GPS ou dans n'importe quelle zone déplacée sur la carte.
- **Couverture France, Irlande et République tchèque** : filtre OpenStreetMap sur `FR`, `IE` et `CZ` (bars, pubs, biergartens).
- **Double vue simple** :
  - **Liste** structurée en deux espaces : **Le bar le plus proche** (recherché automatiquement quelle que soit la distance, même s'il est hors du rayon choisi) puis **les autres bars dans la zone**, triables par **Distance** ou par **Prix**, avec choix du rayon (`500 m`, `1 km`, `2 km`, `5 km`, `10 km`).
  - **Carte interactive** (OpenStreetMap) avec mise en avant du bar le plus proche, marqueurs de prix et bouton *« Chercher dans cette zone »*.
- **Prix partagés entre utilisateurs + OpenStreetMap** :
  - Affiche les prix partagés par la communauté (Firebase Cloud Firestore, plan gratuit Spark) et ceux publiés dans OpenStreetMap.
  - Permet de noter un prix constaté sur place (pinte, demi, cocktail, avec option **Happy hour**), immédiatement utilisé pour le tri et l'affichage, et synchronisé automatiquement dès que la connexion est disponible.
  - Fonctionne aussi sans Firebase (mode local sur le téléphone).
- **Fiche bar pratique** : itinéraire (Google Maps / Waze / OsmAnd…), horaires, happy hours, téléphone, site web, carte/menu et lien direct vers la fiche OpenStreetMap.
- **Résilience réseau** : interroge Overpass (complet, avec rotation entre plusieurs serveurs) et Nominatim en parallèle pour afficher les premiers résultats rapidement et garder un secours si Overpass est saturé.

## Télécharger et installer l'APK sur mobile

Chaque mise à jour sur `main` (ou sur un tag `v*`) compile, teste et publie automatiquement un APK prêt à installer dans l'onglet **Releases** de GitHub :

1. Depuis votre téléphone Android, ouvrez la page **Releases** du dépôt (`https://github.com/MathisFvr/Bar_App/releases`).
2. Téléchargez **`bar-app.apk`**.
3. Ouvrez le fichier téléchargé et autorisez l'installation depuis cette source si Android le demande.

> **Astuce pour les mises à jour futures** : par défaut, l'APK est signé avec la clé debug générée par l'environnement de build. Si vous souhaitez installer les futures versions par-dessus une version existante sans désinstaller l'application, générez un keystore Android une seule fois et ajoutez ces 4 secrets dans *Settings → Secrets and variables → Actions* :
> `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.

## Activer la base de prix partagés (Firebase, 100 % gratuit)

L'application utilise l'API REST officielle de **Cloud Firestore** + **Firebase Authentication (Anonyme)** sans SDK natif lourd (aucun fichier `google-services.json` requis, fonctionne sur le **plan gratuit Spark sans carte bancaire** : 50 000 lectures/jour et 20 000 écritures/jour).

1. Créez un projet gratuit sur la [console Firebase](https://console.firebase.google.com/) (plan **Spark**, aucune carte bancaire demandée).
2. Dans **Build → Authentication → Sign-in method**, activez le fournisseur **Anonyme** (*Anonymous*).
3. Dans **Build → Firestore Database**, créez une base en région Europe (ex. `eur3` ou `europe-west9`), puis dans l'onglet **Règles** (*Rules*), collez le contenu du fichier `firestore.rules` présent à la racine du dépôt et publiez.
4. Dans **Paramètres du projet → Général**, ajoutez une application Web (juste pour générer la clé API Web) et récupérez :
   - **ID du projet** (`projectId`)
   - **Clé API Web** (`apiKey`)
5. Ajoutez ces 2 secrets dans GitHub (*Settings → Secrets and variables → Actions*) :
   - `FIREBASE_PROJECT_ID`
   - `FIREBASE_API_KEY`

Les prochains APK compilés par GitHub Actions seront automatiquement connectés à votre base partagée. Tant que ces secrets ne sont pas renseignés, l'application fonctionne sans erreur en mode local.

Pour tester en local avec votre projet Firebase :

```bash
flutter run \
  --dart-define=FIREBASE_PROJECT_ID=votre-projet-id \
  --dart-define=FIREBASE_API_KEY=votre-cle-api-web
```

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
        ├── domain/                     # UserPrice, DrinkType, PriceHighlight
        └── data/
            ├── key_value_storage.dart  # Stockage clé/valeur local
            ├── remote_price_repository.dart
            ├── firebase_auth_service.dart
            ├── firestore_price_repository.dart
            └── user_price_store.dart   # Cache local + synchro Firebase hors-ligne
```

### Exemples d'extensions rapides

- **Ajouter un pays** : ajoutez son code ISO dans `AppConfig.supportedCountryCodes` (`lib/core/config/app_config.dart`).
- **Remplacer le backend de prix partagés** : implémentez `RemotePriceRepository` et injectez-le dans `UserPriceStore` depuis `AppDependencies.create()` (`lib/app_dependencies.dart`) sans modifier les écrans.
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
