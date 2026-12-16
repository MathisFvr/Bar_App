import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../prices/data/key_value_storage.dart';
import '../prices/domain/currency.dart';

/// Préférences utilisateur persistées localement (thème, langue et devise).
class AppSettingsStore extends ChangeNotifier {
  AppSettingsStore(
    this._storage, {
    ThemeMode initialThemeMode = ThemeMode.system,
    AppLanguage initialLanguage = AppLanguage.fr,
    String? initialPreferredCurrencyCode,
  })  : _themeMode = initialThemeMode,
        _language = initialLanguage,
        _preferredCurrencyCode =
            AppCurrency.normalizeCode(initialPreferredCurrencyCode);

  static const String themeModeStorageKey = 'app_theme_mode_v1';
  static const String languageStorageKey = 'app_language_v1';
  static const String preferredCurrencyStorageKey = 'app_preferred_currency_v1';

  final KeyValueStorage _storage;

  ThemeMode _themeMode;
  AppLanguage _language;
  String? _preferredCurrencyCode;

  ThemeMode get themeMode => _themeMode;
  AppLanguage get language => _language;
  Locale get locale => _language.locale;

  /// Devise préférée pour afficher les prix convertis, ou `null` pour afficher
  /// la devise locale de chaque bar (par défaut).
  AppCurrency? get preferredCurrency => _preferredCurrencyCode == null
      ? null
      : AppCurrency.fromCode(_preferredCurrencyCode);

  String? get preferredCurrencyCode => _preferredCurrencyCode;

  /// Charge les préférences sauvegardées depuis le stockage local.
  Future<void> load() async {
    String? rawTheme;
    String? rawLanguage;
    String? rawCurrency;
    try {
      rawTheme = await _storage.read(themeModeStorageKey);
    } catch (error) {
      debugPrint('Lecture du thème impossible : $error');
    }
    try {
      rawLanguage = await _storage.read(languageStorageKey);
    } catch (error) {
      debugPrint('Lecture de la langue impossible : $error');
    }
    try {
      rawCurrency = await _storage.read(preferredCurrencyStorageKey);
    } catch (error) {
      debugPrint('Lecture de la devise impossible : $error');
    }

    final nextTheme = _decodeThemeMode(rawTheme);
    final nextLanguage = AppLanguage.fromCode(rawLanguage);
    final nextCurrency = _decodePreferredCurrency(rawCurrency);
    final changed = nextTheme != _themeMode ||
        nextLanguage != _language ||
        nextCurrency != _preferredCurrencyCode;
    _themeMode = nextTheme;
    _language = nextLanguage;
    _preferredCurrencyCode = nextCurrency;
    if (changed) notifyListeners();
  }

  /// Change le thème (clair, foncé ou système) et le persiste.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      await _storage.write(themeModeStorageKey, _encodeThemeMode(mode));
    } catch (error) {
      debugPrint('Enregistrement du thème impossible : $error');
    }
  }

  /// Change la langue de l'application et la persiste.
  Future<void> setLanguage(AppLanguage language) async {
    if (language == _language) return;
    _language = language;
    notifyListeners();
    try {
      await _storage.write(languageStorageKey, language.code);
    } catch (error) {
      debugPrint('Enregistrement de la langue impossible : $error');
    }
  }

  /// Change la devise d'affichage préférée (`null` = devise locale du bar).
  Future<void> setPreferredCurrency(AppCurrency? currency) async {
    final nextCode = currency?.code;
    if (nextCode == _preferredCurrencyCode) return;
    _preferredCurrencyCode = nextCode;
    notifyListeners();
    try {
      await _storage.write(preferredCurrencyStorageKey, nextCode ?? 'auto');
    } catch (error) {
      debugPrint('Enregistrement de la devise impossible : $error');
    }
  }

  static String _encodeThemeMode(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };

  static ThemeMode _decodeThemeMode(String? raw) => switch (raw?.trim()) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.system,
      };

  static String? _decodePreferredCurrency(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null ||
        trimmed.isEmpty ||
        trimmed.toLowerCase() == 'auto') {
      return null;
    }
    return AppCurrency.normalizeCode(trimmed);
  }
}
