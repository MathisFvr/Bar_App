import '../../../core/utils/formatters.dart';
import '../../bars/domain/bar.dart';
import '../data/exchange_rate_service.dart';
import 'currency.dart';
import 'user_price.dart';

/// Prix mis en avant pour un bar (dans la liste, sur la carte et pour le tri).
class PriceHighlight {
  const PriceHighlight({
    required this.label,
    required this.amount,
    required this.isUserPrice,
    this.currencyCode = AppCurrency.defaultCode,
    this.drink,
    this.isShared = false,
    this.isHappyHour = false,
  });

  final String label;
  final double amount;

  /// Code ISO 4217 de la devise d'origine (`EUR`, `CZK`, `GBP`…).
  final String currencyCode;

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

  AppCurrency get currency => AppCurrency.fromCode(currencyCode);

  String get display => '$label ${formatPrice(amount, currency: currency)}';
}

/// Convertit un montant en équivalent EUR pour comparer deux prix exprimés
/// dans des devises différentes.
double comparableAmountInEur(
  double amount,
  AppCurrency currency, {
  ExchangeRateStore? exchangeRates,
}) {
  return exchangeRates?.toEur(amount, currency.code) ??
      currency.approxToEur(amount) ??
      amount;
}

/// Choisit le prix le plus représentatif :
/// 1. la pinte la plus récente relevée par les utilisateurs,
/// 2. sinon le prix utilisateur le plus bas (comparé en équivalent EUR),
/// 3. sinon le prix le plus bas publié dans OpenStreetMap.
PriceHighlight? highlightPrice(
  Bar bar,
  List<UserPrice> userPrices, {
  ExchangeRateStore? exchangeRates,
}) {
  if (userPrices.isNotEmpty) {
    final pints = userPrices.where((p) => p.drink == DrinkType.pint).toList()
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    final chosen = pints.isNotEmpty
        ? pints.first
        : userPrices.reduce((a, b) {
            final cmpA = comparableAmountInEur(
              a.amount,
              a.currency,
              exchangeRates: exchangeRates,
            );
            final cmpB = comparableAmountInEur(
              b.amount,
              b.currency,
              exchangeRates: exchangeRates,
            );
            return cmpA <= cmpB ? a : b;
          });
    final label =
        chosen.isHappyHour ? '${chosen.drink.label} (HH)' : chosen.drink.label;
    return PriceHighlight(
      label: label,
      amount: chosen.amount,
      currencyCode: chosen.currency.code,
      isUserPrice: true,
      drink: chosen.drink,
      isShared: chosen.isShared,
      isHappyHour: chosen.isHappyHour,
    );
  }

  final fallbackCurrency = bar.defaultCurrency;
  PriceHighlight? best;
  double? bestEur;
  for (final price in bar.osmPrices) {
    final parsed = parseOsmPrice(
      price.value,
      fallbackCurrency: fallbackCurrency,
    );
    if (parsed == null || parsed.amount <= 0) continue;
    final candidateEur = comparableAmountInEur(
      parsed.amount,
      parsed.currency,
      exchangeRates: exchangeRates,
    );
    if (best == null || candidateEur < bestEur!) {
      best = PriceHighlight(
        label: price.label,
        amount: parsed.amount,
        currencyCode: parsed.currency.code,
        isUserPrice: false,
      );
      bestEur = candidateEur;
    }
  }
  return best;
}
