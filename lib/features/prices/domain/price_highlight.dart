import '../../../core/utils/formatters.dart';
import '../../bars/domain/bar.dart';
import 'user_price.dart';

/// Prix mis en avant pour un bar (dans la liste, sur la carte et pour le tri).
class PriceHighlight {
  const PriceHighlight({
    required this.label,
    required this.amount,
    required this.isUserPrice,
    this.drink,
    this.isShared = false,
    this.isHappyHour = false,
  });

  final String label;
  final double amount;

  /// Type de boisson si le prix provient d'un relevé utilisateur (`null` pour
  /// les tags OpenStreetMap).
  final DrinkType? drink;

  /// `true` si le prix provient des utilisateurs (local ou partagé), `false`
  /// s'il provient des tags OpenStreetMap.
  final bool isUserPrice;

  /// `true` si le prix provient de la base communautaire partagée.
  final bool isShared;

  /// `true` si le prix correspond à un tarif happy hour.
  final bool isHappyHour;

  String get display => '$label ${formatEuro(amount)}';
}

/// Choisit le prix le plus représentatif :
/// 1. la pinte la plus récente relevée par les utilisateurs,
/// 2. sinon le prix utilisateur le plus bas,
/// 3. sinon le prix le plus bas publié dans OpenStreetMap.
PriceHighlight? highlightPrice(Bar bar, List<UserPrice> userPrices) {
  if (userPrices.isNotEmpty) {
    final pints = userPrices.where((p) => p.drink == DrinkType.pint).toList()
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    final chosen = pints.isNotEmpty
        ? pints.first
        : userPrices.reduce((a, b) => a.amount <= b.amount ? a : b);
    final label =
        chosen.isHappyHour ? '${chosen.drink.label} (HH)' : chosen.drink.label;
    return PriceHighlight(
      label: label,
      amount: chosen.amount,
      isUserPrice: true,
      drink: chosen.drink,
      isShared: chosen.isShared,
      isHappyHour: chosen.isHappyHour,
    );
  }

  PriceHighlight? best;
  for (final price in bar.osmPrices) {
    final amount = extractFirstNumber(price.value);
    if (amount == null || amount <= 0) continue;
    if (best == null || amount < best.amount) {
      best = PriceHighlight(
        label: price.label,
        amount: amount,
        isUserPrice: false,
      );
    }
  }
  return best;
}
