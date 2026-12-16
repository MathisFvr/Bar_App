import 'currency.dart';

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

/// Prix relevé par un utilisateur (enregistré localement et/ou partagé via
/// Firebase Firestore).
class UserPrice {
  const UserPrice({
    required this.id,
    required this.barId,
    required this.drink,
    required this.amount,
    required this.recordedAt,
    this.currencyCode = AppCurrency.defaultCode,
    this.isHappyHour = false,
    this.authorId,
    this.isShared = false,
    this.pendingSync = false,
  });

  final String id;
  final String barId;
  final DrinkType drink;

  /// Montant dans la devise [currencyCode].
  final double amount;

  /// Code ISO 4217 de la devise (`EUR`, `CZK`, `GBP`…).
  final String currencyCode;

  final DateTime recordedAt;

  /// `true` si le tarif correspond à un happy hour.
  final bool isHappyHour;

  /// Identifiant Firebase anonyme de l'auteur du relevé (`null` pour un relevé
  /// purement local).
  final String? authorId;

  /// `true` si ce prix provient ou a été publié dans la base partagée.
  final bool isShared;

  /// `true` si ce prix a été noté hors-ligne et attend d'être envoyé à la base
  /// partagée.
  final bool pendingSync;

  AppCurrency get currency => AppCurrency.fromCode(currencyCode);

  UserPrice copyWith({
    String? id,
    String? barId,
    DrinkType? drink,
    double? amount,
    String? currencyCode,
    DateTime? recordedAt,
    bool? isHappyHour,
    String? authorId,
    bool clearAuthorId = false,
    bool? isShared,
    bool? pendingSync,
  }) {
    return UserPrice(
      id: id ?? this.id,
      barId: barId ?? this.barId,
      drink: drink ?? this.drink,
      amount: amount ?? this.amount,
      currencyCode: currencyCode ?? this.currencyCode,
      recordedAt: recordedAt ?? this.recordedAt,
      isHappyHour: isHappyHour ?? this.isHappyHour,
      authorId: clearAuthorId ? null : (authorId ?? this.authorId),
      isShared: isShared ?? this.isShared,
      pendingSync: pendingSync ?? this.pendingSync,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'barId': barId,
        'drink': drink.storageKey,
        'amount': amount,
        'currency': currency.code,
        'recordedAt': recordedAt.toIso8601String(),
        if (isHappyHour) 'isHappyHour': true,
        if (authorId != null) 'authorId': authorId,
        if (isShared) 'isShared': true,
        if (pendingSync) 'pendingSync': true,
      };

  /// Renvoie `null` si l'entrée est corrompue (elle est alors ignorée).
  /// Compatible avec les anciennes sauvegardes locales (sans devise ni champs
  /// partagés).
  static UserPrice? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final barId = json['barId'];
    final amount = json['amount'];
    final recordedAt = DateTime.tryParse(json['recordedAt']?.toString() ?? '');
    if (id is! String ||
        barId is! String ||
        amount is! num ||
        recordedAt == null) {
      return null;
    }
    final authorId = json['authorId'];
    final rawCurrency = json['currency'];
    final currencyCode =
        AppCurrency.normalizeCode(rawCurrency is String ? rawCurrency : null) ??
            AppCurrency.defaultCode;
    return UserPrice(
      id: id,
      barId: barId,
      drink: DrinkType.fromStorage(json['drink']?.toString()),
      amount: amount.toDouble(),
      currencyCode: currencyCode,
      recordedAt: recordedAt,
      isHappyHour: json['isHappyHour'] == true,
      authorId: authorId is String && authorId.isNotEmpty ? authorId : null,
      isShared: json['isShared'] == true,
      pendingSync: json['pendingSync'] == true,
    );
  }
}
