import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../prices/data/key_value_storage.dart';

/// Préférences utilisateur persistées localement (thème et langue).
class AppSettingsStore extends ChangeNotifier {
  AppSettingsStore(
    this._storage, {
    ThemeMode initialThemeMode = ThemeMode.system,
    AppLanguage initialLanguage = AppLanguage.fr,
  })  : _themeMode = initialThemeMode,
        _language = initialLanguage;

  static const String themeModeStorageKey = 'app_theme_mode_v1';
  static const String languageStorageKey = 'app_language_v1';

  final KeyValueStorage _storage;

  ThemeMode _themeMode;
  AppLanguage _language;

  ThemeMode get themeMode => _themeMode;
  AppLanguage get language => _language;
  Locale get locale => _language.locale;

  /// Charge les préférences sauvegardées depuis le stockage local.
  Future<void> load() async {
    String? rawTheme;
    String? rawLanguage;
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

    final nextTheme = _decodeThemeMode(rawTheme);
    final nextLanguage = AppLanguage.fromCode(rawLanguage);
    final changed = nextTheme != _themeMode || nextLanguage != _language;
    _themeMode = nextTheme;
    _language = nextLanguage;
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
}
