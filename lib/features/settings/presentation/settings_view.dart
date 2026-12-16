import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../prices/domain/currency.dart';
import '../app_settings_store.dart';

/// Menu paramètres : choix du thème (clair, foncé, système), de la langue et de
/// la devise d'affichage.
class SettingsView extends StatelessWidget {
  const SettingsView({
    super.key,
    required this.settingsStore,
    this.onShowAbout,
  });

  static const Key themeSegmentedButtonKey = Key('settings_theme_selector');
  static const Key localCurrencyOptionKey = Key('settings_currency_auto');

  static Key languageOptionKey(AppLanguage language) =>
      Key('settings_language_${language.code}');

  static Key currencyOptionKey(AppCurrency currency) =>
      Key('settings_currency_${currency.code}');

  final AppSettingsStore settingsStore;
  final VoidCallback? onShowAbout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return ListenableBuilder(
      listenable: settingsStore,
      builder: (context, _) {
        final currentThemeMode = settingsStore.themeMode;
        final currentLanguage = settingsStore.language;
        final currentCurrency = settingsStore.preferredCurrency;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _SectionHeader(
              icon: Icons.palette_outlined,
              title: l10n.appearanceSectionTitle,
            ),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _themeIcon(currentThemeMode),
                          size: 20,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.themeTitle,
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                l10n.themeModeDescription(currentThemeMode),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        key: themeSegmentedButtonKey,
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          padding: WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 6),
                          ),
                        ),
                        segments: [
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.light,
                            icon: const Icon(
                              Icons.light_mode_outlined,
                              size: 18,
                            ),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                l10n.themeModeLabel(ThemeMode.light),
                                maxLines: 1,
                              ),
                            ),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.dark,
                            icon: const Icon(
                              Icons.dark_mode_outlined,
                              size: 18,
                            ),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                l10n.themeModeLabel(ThemeMode.dark),
                                maxLines: 1,
                              ),
                            ),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.system,
                            icon: const Icon(
                              Icons.brightness_auto_outlined,
                              size: 18,
                            ),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                l10n.themeModeLabel(ThemeMode.system),
                                maxLines: 1,
                              ),
                            ),
                          ),
                        ],
                        selected: {currentThemeMode},
                        onSelectionChanged: (selection) => unawaited(
                          settingsStore.setThemeMode(selection.first),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            _SectionHeader(
              icon: Icons.translate,
              title: l10n.languageSectionTitle,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
              child: Text(
                l10n.languageDescription,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < AppLanguage.values.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _LanguageTile(
                      language: AppLanguage.values[i],
                      localizedName:
                          l10n.languageLocalizedName(AppLanguage.values[i]),
                      isSelected: currentLanguage == AppLanguage.values[i],
                      onTap: () => unawaited(
                        settingsStore.setLanguage(AppLanguage.values[i]),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            _SectionHeader(
              icon: Icons.currency_exchange,
              title: l10n.currencySectionTitle,
            ),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.payments_outlined,
                          size: 20,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.currencyTitle,
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                l10n.currencyModeDescription(currentCurrency),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          key: localCurrencyOptionKey,
                          label: Text(l10n.localCurrencyChipLabel),
                          selected: currentCurrency == null,
                          onSelected: (_) => unawaited(
                            settingsStore.setPreferredCurrency(null),
                          ),
                        ),
                        for (final currency
                            in AppCurrency.selectableCurrencies)
                          ChoiceChip(
                            key: currencyOptionKey(currency),
                            label: Text(l10n.currencyChipLabel(currency)),
                            selected: currentCurrency?.code == currency.code,
                            onSelected: (_) => unawaited(
                              settingsStore.setPreferredCurrency(currency),
                            ),
                          ),
                      ],
                    ),
                    if (currentCurrency != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        l10n.convertedCurrencyNote,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (onShowAbout != null) ...[
              const SizedBox(height: 20),
              _SectionHeader(
                icon: Icons.info_outline,
                title: l10n.applicationSectionTitle,
              ),
              const SizedBox(height: 8),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: Icon(
                    Icons.local_bar_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  title: Text(l10n.aboutTileTitle),
                  subtitle: Text(l10n.aboutTileSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: onShowAbout,
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  static IconData _themeIcon(ThemeMode mode) => switch (mode) {
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.system => Icons.brightness_auto_outlined,
      };
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageTile extends StatelessWidget {
  const _LanguageTile({
    required this.language,
    required this.localizedName,
    required this.isSelected,
    required this.onTap,
  });

  final AppLanguage language;
  final String localizedName;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: isSelected,
      button: true,
      child: ListTile(
        key: SettingsView.languageOptionKey(language),
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: isSelected
              ? theme.colorScheme.primary
              : theme.colorScheme.surfaceContainerHighest,
          foregroundColor: isSelected
              ? theme.colorScheme.onPrimary
              : theme.colorScheme.onSurfaceVariant,
          child: Text(
            language.code.toUpperCase(),
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: isSelected
                  ? theme.colorScheme.onPrimary
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        title: Text(
          language.nativeName,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        subtitle: Text(
          localizedName,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: Icon(
          isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
          color: isSelected
              ? theme.colorScheme.primary
              : theme.colorScheme.outline,
        ),
        selected: isSelected,
        onTap: onTap,
      ),
    );
  }
}
