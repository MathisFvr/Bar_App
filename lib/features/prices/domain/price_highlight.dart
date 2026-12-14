import '../../../core/utils/formatters.dart';
import '../../bars/domain/bar.dart';
import 'user_price.dart';

/// Prix mis en avant pour un bar (dans la liste et pour le tri).
class PriceHighlight {
  const PriceHighlight({
    required this.label,
    required this.amount,
    required this.isUserPrice,
  });

  final String label;
  final double amount;

  /// `true` si le prix vient de l'utilisateur, `false` s'il vient d'OSM.
  final bool isUserPrice;

  String get display => '$label ${formatEuro(amount)}';
}

/// Choisit le prix le plus représentatif :
/// 1. la pinte relevée par l'utilisateur (la plus récente),
/// 2. sinon le prix le plus bas relevé par l'utilisateur,
/// 3. sinon le prix le plus bas publié dans OpenStreetMap.
PriceHighlight? highlightPrice(Bar bar, List<UserPrice> userPrices) {
  if (userPrices.isNotEmpty) {
    final pints = userPrices.where((p) => p.drink == DrinkType.pint).toList()
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    final chosen = pints.isNotEmpty
        ? pints.first
        : userPrices.reduce((a, b) => a.amount <= b.amount ? a : b);
    return PriceHighlight(
      label: chosen.drink.label,
      amount: chosen.amount,
      isUserPrice: true,
    );
  }

  PriceHighlight? best;
  for (final price in bar.osmPrices) {
    final amount = extractFirstNumber(price.value);
    if (amount == null || amount <= 0) continue;
    if (best == null || amount < best.amount) {
      best = PriceHighlight(label: price.label, amount: amount, isUserPrice: false);
    }
  }
  return best;
}
