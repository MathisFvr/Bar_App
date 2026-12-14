/// Boissons pour lesquelles l'utilisateur peut noter un prix.
enum DrinkType {
  pint('pint', 'Pinte'),
  halfPint('half_pint', 'Demi'),
  bottledBeer('bottled_beer', 'Bière bouteille'),
  wine('wine', 'Verre de vin'),
  cocktail('cocktail', 'Cocktail'),
  softDrink('soft_drink', 'Soft'),
  coffee('coffee', 'Café'),
  other('other', 'Autre');

  const DrinkType(this.storageKey, this.label);

  /// Valeur persistée : ne jamais la modifier pour une valeur existante.
  final String storageKey;
  final String label;

  static DrinkType fromStorage(String? key) {
    for (final type in values) {
      if (type.storageKey == key) return type;
    }
    return DrinkType.other;
  }
}

/// Prix relevé par l'utilisateur, stocké sur le téléphone.
class UserPrice {
  const UserPrice({
    required this.id,
    required this.barId,
    required this.drink,
    required this.amount,
    required this.recordedAt,
  });

  final String id;
  final String barId;
  final DrinkType drink;

  /// Montant en euros.
  final double amount;
  final DateTime recordedAt;

  Map<String, Object> toJson() => {
        'id': id,
        'barId': barId,
        'drink': drink.storageKey,
        'amount': amount,
        'recordedAt': recordedAt.toIso8601String(),
      };

  /// Renvoie `null` si l'entrée est corrompue (elle est alors ignorée).
  static UserPrice? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final barId = json['barId'];
    final amount = json['amount'];
    final recordedAt = DateTime.tryParse(json['recordedAt']?.toString() ?? '');
    if (id is! String || barId is! String || amount is! num || recordedAt == null) {
      return null;
    }
    return UserPrice(
      id: id,
      barId: barId,
      drink: DrinkType.fromStorage(json['drink']?.toString()),
      amount: amount.toDouble(),
      recordedAt: recordedAt,
    );
  }
}
