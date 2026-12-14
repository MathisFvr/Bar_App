/// Formate une distance : « 350 m » ou « 1,2 km ».
String formatDistance(double meters) {
  if (meters < 1000) {
    final rounded = (meters / 10).round() * 10;
    return '$rounded m';
  }
  final km = meters / 1000;
  final text = km < 10 ? km.toStringAsFixed(1) : km.toStringAsFixed(0);
  return '${text.replaceAll('.', ',')} km';
}

/// Formate un rayon de recherche : « 500 m », « 2 km ».
String formatRadius(int meters) {
  if (meters < 1000) return '$meters m';
  final km = meters / 1000;
  final text = km == km.roundToDouble()
      ? km.toStringAsFixed(0)
      : km.toStringAsFixed(1).replaceAll('.', ',');
  return '$text km';
}

/// Formate un prix en euros : « 6,50 € ».
String formatEuro(double amount) =>
    '${amount.toStringAsFixed(2).replaceAll('.', ',')} €';

/// Lit un montant saisi par l'utilisateur (« 6,5 », « 6.50 », « 6 € »).
/// Renvoie `null` si la saisie n'est pas un montant valide.
double? parseAmount(String input) {
  final cleaned = input.replaceAll('€', '').replaceAll(' ', '').replaceAll(',', '.').trim();
  if (cleaned.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(cleaned)) return null;
  return double.tryParse(cleaned);
}

/// Extrait le premier nombre d'un texte libre (« 5.50 EUR » → 5.5).
double? extractFirstNumber(String text) {
  final match = RegExp(r'(\d+(?:[.,]\d+)?)').firstMatch(text);
  if (match == null) return null;
  return double.tryParse(match.group(1)!.replaceAll(',', '.'));
}
