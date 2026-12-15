/// Formate une distance : « 350 m » ou « 1,2 km » (ou « 1.2 km »).
String formatDistance(double meters, {String decimalSeparator = ','}) {
  if (meters < 1000) {
    final rounded = (meters / 10).round() * 10;
    return '$rounded m';
  }
  final km = meters / 1000;
  final text = km < 10 ? km.toStringAsFixed(1) : km.toStringAsFixed(0);
  return '${text.replaceAll('.', decimalSeparator)} km';
}

/// Formate un rayon de recherche : « 500 m », « 2 km ».
String formatRadius(int meters, {String decimalSeparator = ','}) {
  if (meters < 1000) return '$meters m';
  final km = meters / 1000;
  final text = km == km.roundToDouble()
      ? km.toStringAsFixed(0)
      : km.toStringAsFixed(1).replaceAll('.', decimalSeparator);
  return '$text km';
}

/// Formate un prix en euros : « 6,50 € » ou « €6.50 ».
String formatEuro(
  double amount, {
  String decimalSeparator = ',',
  bool symbolBefore = false,
}) {
  final number = amount.toStringAsFixed(2).replaceAll('.', decimalSeparator);
  return symbolBefore ? '€$number' : '$number €';
}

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

/// Normalise un texte pour une recherche insensible à la casse et aux accents
/// (« L’Étoile Café » → « l'etoile cafe »).
String normalizeSearchText(String input) {
  final lower = input.toLowerCase().trim();
  if (lower.isEmpty) return '';
  final buffer = StringBuffer();
  for (final codeUnit in lower.codeUnits) {
    buffer.write(_foldSearchChar(codeUnit));
  }
  return buffer.toString();
}

String _foldSearchChar(int codeUnit) => switch (codeUnit) {
      0x00E0 || 0x00E1 || 0x00E2 || 0x00E3 || 0x00E4 || 0x00E5 => 'a',
      0x00E6 => 'ae',
      0x00E7 => 'c',
      0x00E8 || 0x00E9 || 0x00EA || 0x00EB => 'e',
      0x00EC || 0x00ED || 0x00EE || 0x00EF => 'i',
      0x00F1 => 'n',
      0x00F2 || 0x00F3 || 0x00F4 || 0x00F5 || 0x00F6 => 'o',
      0x0153 => 'oe',
      0x00F9 || 0x00FA || 0x00FB || 0x00FC => 'u',
      0x00FD || 0x00FF => 'y',
      0x2018 || 0x2019 => "'",
      _ => String.fromCharCode(codeUnit),
    };
