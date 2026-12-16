import '../domain/currency.dart';
import '../domain/user_price.dart';

/// Dépôt distant de prix partagés entre utilisateurs (Firebase Firestore,
/// futur backend, faux dépôt pour les tests…).
abstract interface class RemotePriceRepository {
  /// Identifiant de l'utilisateur courant si une session existe déjà
  /// (`null` tant qu'aucun prix n'a été publié sur cet appareil).
  String? get currentUserId;

  /// Charge la session persistée éventuelle sans effectuer d'appel réseau.
  Future<void> init();

  /// Récupère les prix partagés pour les bars listés.
  ///
  /// La map renvoyée contient une entrée pour chaque `barId` interrogé
  /// (liste vide si aucun prix n'existe encore pour ce bar).
  Future<Map<String, List<UserPrice>>> fetchForBars(Iterable<String> barIds);

  /// Publie un nouveau prix partagé et renvoie l'entrée enregistrée côté
  /// serveur (avec son identifiant distant et son `authorId`).
  Future<UserPrice> addPrice({
    required String barId,
    required DrinkType drink,
    required double amount,
    String currencyCode = AppCurrency.defaultCode,
    required bool isHappyHour,
    required DateTime recordedAt,
  });

  /// Supprime un prix partagé publié par l'utilisateur courant.
  Future<void> deletePrice(String priceId);
}

class RemotePriceException implements Exception {
  const RemotePriceException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode == null
      ? 'RemotePriceException: $message'
      : 'RemotePriceException(HTTP $statusCode): $message';
}
