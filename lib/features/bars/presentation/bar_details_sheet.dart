import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/launcher.dart';
import '../../prices/data/exchange_rate_service.dart';
import '../../prices/data/user_price_store.dart';
import '../../prices/domain/currency.dart';
import '../../prices/domain/user_price.dart';
import '../domain/bar.dart';
import 'bars_controller.dart';

/// Affiche la fiche détaillée d'un bar (coordonnées, prix, actions).
Future<void> showBarDetails(
  BuildContext context, {
  required NearbyBar nearby,
  required UserPriceStore priceStore,
  AppCurrency? preferredCurrency,
  ExchangeRateStore? exchangeRates,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _BarDetailsSheet(
      nearby: nearby,
      priceStore: priceStore,
      preferredCurrency: preferredCurrency,
      exchangeRates: exchangeRates,
    ),
  );
}

class _BarDetailsSheet extends StatefulWidget {
  const _BarDetailsSheet({
    required this.nearby,
    required this.priceStore,
    this.preferredCurrency,
    this.exchangeRates,
  });

  final NearbyBar nearby;
  final UserPriceStore priceStore;
  final AppCurrency? preferredCurrency;
  final ExchangeRateStore? exchangeRates;

  @override
  State<_BarDetailsSheet> createState() => _BarDetailsSheetState();
}

class _BarDetailsSheetState extends State<_BarDetailsSheet> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.priceStore.syncBars([widget.nearby.bar.id]));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final bar = widget.nearby.bar;
    final priceStore = widget.priceStore;
    final preferredCurrency = widget.preferredCurrency;
    final exchangeRates = widget.exchangeRates;
    final fallbackCurrency = bar.defaultCurrency;

    return ListenableBuilder(
      listenable: exchangeRates == null
          ? priceStore
          : Listenable.merge([priceStore, exchangeRates]),
      builder: (context, _) {
        final userPrices = priceStore.pricesFor(bar.id);
        final hasAnyPrice = bar.osmPrices.isNotEmpty || userPrices.isNotEmpty;

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          builder: (context, scrollController) => ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(l10n.barDisplayName(bar), style: theme.textTheme.headlineSmall),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(l10n.categoryLabel(bar.category)),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.near_me_outlined, size: 16),
                    label: Text(l10n.formatDistance(widget.nearby.distanceMeters)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _QuickActions(bar: bar),
              const SizedBox(height: 20),
              _SectionTitle(
                title: l10n.pricesSectionTitle,
                trailing: FilledButton.tonalIcon(
                  onPressed: () => _openAddPriceDialog(context, bar),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(l10n.addPriceAction),
                ),
              ),
              const SizedBox(height: 8),
              if (!hasAnyPrice)
                Text(
                  priceStore.isRemoteEnabled
                      ? l10n.noPricesSharedDescription
                      : l10n.noPricesLocalDescription,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (bar.osmPrices.isNotEmpty) ...[
                for (final price in bar.osmPrices)
                  _buildOsmPriceTile(
                    theme: theme,
                    l10n: l10n,
                    price: price,
                    fallbackCurrency: fallbackCurrency,
                    preferredCurrency: preferredCurrency,
                    exchangeRates: exchangeRates,
                  ),
              ],
              if (userPrices.isNotEmpty) ...[
                for (final price in userPrices)
                  _buildUserPriceTile(
                    context: context,
                    theme: theme,
                    l10n: l10n,
                    price: price,
                    priceStore: priceStore,
                    preferredCurrency: preferredCurrency,
                    exchangeRates: exchangeRates,
                  ),
              ],
              const Divider(height: 28),
              _SectionTitle(title: l10n.informationSectionTitle),
              const SizedBox(height: 4),
              if (bar.address != null)
                _InfoTile(
                  icon: Icons.place_outlined,
                  label: l10n.addressLabel,
                  value: bar.address!,
                ),
              if (bar.openingHours != null)
                _InfoTile(
                  icon: Icons.schedule,
                  label: l10n.openingHoursLabel,
                  value: bar.openingHours!,
                ),
              if (bar.happyHours != null)
                _InfoTile(
                  icon: Icons.celebration_outlined,
                  label: l10n.happyHoursLabel,
                  value: bar.happyHours!,
                ),
              if (bar.phone != null)
                _InfoTile(
                  icon: Icons.phone_outlined,
                  label: l10n.phoneLabel,
                  value: bar.phone!,
                  onTap: () => _tryLaunch(context, () => callPhone(bar.phone!)),
                ),
              if (bar.website != null)
                _InfoTile(
                  icon: Icons.language,
                  label: l10n.websiteLabel,
                  value: bar.website!,
                  onTap: () => _tryLaunch(
                    context,
                    () => openExternal(Uri.parse(bar.website!)),
                  ),
                ),
              if (bar.menuUrl != null)
                _InfoTile(
                  icon: Icons.menu_book_outlined,
                  label: l10n.menuLabel,
                  value: bar.menuUrl!,
                  onTap: () => _tryLaunch(
                    context,
                    () => openExternal(Uri.parse(bar.menuUrl!)),
                  ),
                ),
              if (bar.address == null &&
                  bar.openingHours == null &&
                  bar.happyHours == null &&
                  bar.phone == null &&
                  bar.website == null &&
                  bar.menuUrl == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    l10n.noAdditionalOsmInfo,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      _tryLaunch(context, () => openExternal(bar.osmUrl)),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(l10n.viewOrEditOnOsm),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOsmPriceTile({
    required ThemeData theme,
    required AppLocalizations l10n,
    required OsmPrice price,
    required AppCurrency fallbackCurrency,
    required AppCurrency? preferredCurrency,
    required ExchangeRateStore? exchangeRates,
  }) {
    final parsed = parseOsmPrice(
      price.value,
      fallbackCurrency: fallbackCurrency,
    );
    final converted = parsed == null
        ? null
        : l10n.formatConvertedEstimate(
            parsed.amount,
            parsed.currency,
            preferredCurrency: preferredCurrency,
            exchangeRates: exchangeRates,
          );
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.public, size: 20),
      title: Text(l10n.osmPriceLabel(price.label)),
      subtitle: Text(l10n.osmSourceSubtitle),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            price.value,
            style: theme.textTheme.titleSmall,
          ),
          if (converted != null)
            Text(
              converted,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildUserPriceTile({
    required BuildContext context,
    required ThemeData theme,
    required AppLocalizations l10n,
    required UserPrice price,
    required UserPriceStore priceStore,
    required AppCurrency? preferredCurrency,
    required ExchangeRateStore? exchangeRates,
  }) {
    final converted = l10n.formatConvertedEstimate(
      price.amount,
      price.currency,
      preferredCurrency: preferredCurrency,
      exchangeRates: exchangeRates,
    );
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(_priceIcon(price, priceStore), size: 20),
      title: Text(
        price.isHappyHour
            ? l10n.drinkHappyHourTitle(price.drink)
            : l10n.drinkLabel(price.drink),
      ),
      subtitle: Text(_priceSubtitle(price, priceStore, l10n)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                l10n.formatPrice(price.amount, price.currency),
                style: theme.textTheme.titleSmall,
              ),
              if (converted != null)
                Text(
                  converted,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (price.pendingSync && priceStore.isRemoteEnabled)
            IconButton(
              tooltip: l10n.retryUploadTooltip,
              icon: const Icon(Icons.sync, size: 20),
              onPressed: () => _retryPendingSync(context),
            ),
          if (priceStore.canDelete(price))
            IconButton(
              tooltip: l10n.delete,
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () => priceStore.remove(price),
            ),
        ],
      ),
    );
  }

  Future<void> _openAddPriceDialog(BuildContext context, Bar bar) async {
    final priceStore = widget.priceStore;
    final result = await showDialog<
        ({
          DrinkType drink,
          double amount,
          String currencyCode,
          bool isHappyHour,
        })>(
      context: context,
      builder: (_) => _AddPriceDialog(
        isRemoteEnabled: priceStore.isRemoteEnabled,
        initialCurrency: bar.defaultCurrency,
      ),
    );
    if (result == null) return;
    final saved = await priceStore.add(
      barId: bar.id,
      drink: result.drink,
      amount: result.amount,
      currencyCode: result.currencyCode,
      isHappyHour: result.isHappyHour,
    );
    if (!context.mounted || !priceStore.isRemoteEnabled) return;
    final l10n = AppLocalizations.of(context);
    final String message;
    if (saved.pendingSync) {
      final detail = priceStore.lastSyncError;
      message = detail == null
          ? l10n.priceSavedLocallyOffline
          : l10n.pricePendingUploadWithDetail(detail);
    } else {
      message = l10n.priceSharedWithCommunity;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _retryPendingSync(BuildContext context) async {
    final priceStore = widget.priceStore;
    await priceStore.syncPending();
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);
    final message = priceStore.pendingSyncCount == 0
        ? l10n.pricesSharedWithCommunity
        : l10n.uploadStillPending(priceStore.lastSyncError);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  static IconData _priceIcon(UserPrice price, UserPriceStore store) {
    if (price.pendingSync) return Icons.cloud_upload_outlined;
    if (price.isShared) {
      return store.isMine(price)
          ? Icons.cloud_done_outlined
          : Icons.groups_outlined;
    }
    return Icons.local_offer_outlined;
  }

  static String _priceSubtitle(
    UserPrice price,
    UserPriceStore store,
    AppLocalizations l10n,
  ) {
    if (price.pendingSync) {
      return l10n.priceSubtitlePending(price.recordedAt);
    }
    if (price.isShared) {
      return store.isMine(price)
          ? l10n.priceSubtitleSharedByYou(price.recordedAt)
          : l10n.priceSubtitleSharedByCommunity(price.recordedAt);
    }
    return l10n.priceSubtitleLocal(price.recordedAt);
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.bar});

  final Bar bar;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: () => _tryLaunch(
            context,
            () => openDirections(bar.position, l10n.barDisplayName(bar)),
          ),
          icon: const Icon(Icons.directions),
          label: Text(l10n.directionsAction),
        ),
        if (bar.phone != null)
          OutlinedButton.icon(
            onPressed: () => _tryLaunch(context, () => callPhone(bar.phone!)),
            icon: const Icon(Icons.phone_outlined),
            label: Text(l10n.callAction),
          ),
        if (bar.menuUrl != null)
          OutlinedButton.icon(
            onPressed: () => _tryLaunch(
              context,
              () => openExternal(Uri.parse(bar.menuUrl!)),
            ),
            icon: const Icon(Icons.menu_book_outlined),
            label: Text(l10n.menuQuickAction),
          ),
        if (bar.website != null)
          OutlinedButton.icon(
            onPressed: () => _tryLaunch(
              context,
              () => openExternal(Uri.parse(bar.website!)),
            ),
            icon: const Icon(Icons.language),
            label: Text(l10n.websiteQuickAction),
          ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        ?trailing,
      ],
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 20),
      title: Text(label),
      subtitle: Text(value),
      trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _AddPriceDialog extends StatefulWidget {
  const _AddPriceDialog({
    required this.isRemoteEnabled,
    required this.initialCurrency,
  });

  final bool isRemoteEnabled;
  final AppCurrency initialCurrency;

  @override
  State<_AddPriceDialog> createState() => _AddPriceDialogState();
}

class _AddPriceDialogState extends State<_AddPriceDialog> {
  final _controller = TextEditingController();
  DrinkType _drink = DrinkType.pint;
  late AppCurrency _currency;
  bool _isHappyHour = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _currency = widget.initialCurrency;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<AppCurrency> get _currencyChoices {
    if (AppCurrency.selectableCurrencies.contains(_currency)) {
      return AppCurrency.selectableCurrencies;
    }
    return [_currency, ...AppCurrency.selectableCurrencies];
  }

  void _submit() {
    final amount = parseAmount(_controller.text);
    if (amount == null || amount <= 0 || amount > _currency.maxPriceAmount) {
      setState(
        () => _error =
            AppLocalizations.of(context).invalidPriceForCurrencyError(_currency),
      );
      return;
    }
    Navigator.of(context).pop((
      drink: _drink,
      amount: amount,
      currencyCode: _currency.code,
      isHappyHour: _isHappyHour,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.addPriceAction),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final drink in DrinkType.values)
                  ChoiceChip(
                    label: Text(l10n.drinkLabel(drink)),
                    selected: _drink == drink,
                    onSelected: (_) => setState(() => _drink = drink),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            FilterChip(
              avatar: const Icon(Icons.celebration_outlined, size: 18),
              label: Text(l10n.happyHourPriceChip),
              selected: _isHappyHour,
              onSelected: (selected) => setState(() => _isHappyHour = selected),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.currencyLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final currency in _currencyChoices)
                  ChoiceChip(
                    key: Key('price_currency_${currency.code}'),
                    visualDensity: VisualDensity.compact,
                    label: Text(l10n.currencyChipLabel(currency)),
                    selected: _currency == currency,
                    onSelected: (_) => setState(() {
                      _currency = currency;
                      _error = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: l10n.priceInCurrencyLabel(_currency),
                hintText: l10n.priceInputHintFor(_currency),
                suffixText: _currency.symbol,
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  widget.isRemoteEnabled
                      ? Icons.groups_outlined
                      : Icons.phone_android,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    widget.isRemoteEnabled
                        ? l10n.priceWillBeSharedNote
                        : l10n.priceSavedLocallyNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

Future<void> _tryLaunch(
  BuildContext context,
  Future<bool> Function() action,
) async {
  final ok = await action();
  if (!ok && context.mounted) {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.cannotOpenLink)),
    );
  }
}
