import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/utils/launcher.dart';
import '../../prices/data/user_price_store.dart';
import '../../prices/domain/user_price.dart';
import '../domain/bar.dart';
import 'bars_controller.dart';

/// Affiche la fiche détaillée d'un bar (coordonnées, prix, actions).
Future<void> showBarDetails(
  BuildContext context, {
  required NearbyBar nearby,
  required UserPriceStore priceStore,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _BarDetailsSheet(nearby: nearby, priceStore: priceStore),
  );
}

class _BarDetailsSheet extends StatefulWidget {
  const _BarDetailsSheet({required this.nearby, required this.priceStore});

  final NearbyBar nearby;
  final UserPriceStore priceStore;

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
    final bar = widget.nearby.bar;
    final priceStore = widget.priceStore;

    return ListenableBuilder(
      listenable: priceStore,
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
              Text(bar.name, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(bar.category.label),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.near_me_outlined, size: 16),
                    label: Text(formatDistance(widget.nearby.distanceMeters)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _QuickActions(bar: bar),
              const SizedBox(height: 20),
              _SectionTitle(
                title: 'Prix',
                trailing: FilledButton.tonalIcon(
                  onPressed: () => _openAddPriceDialog(context, bar),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Noter un prix'),
                ),
              ),
              const SizedBox(height: 8),
              if (!hasAnyPrice)
                Text(
                  priceStore.isRemoteEnabled
                      ? 'Aucun prix disponible pour ce bar pour le moment. '
                          'Vous pouvez noter un prix constaté sur place : il '
                          'sera partagé avec les autres utilisateurs.'
                      : 'Aucun prix disponible pour ce bar pour le moment. '
                          'Vous pouvez noter un prix constaté sur place : il '
                          'sera enregistré sur votre téléphone.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (bar.osmPrices.isNotEmpty) ...[
                for (final price in bar.osmPrices)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.public, size: 20),
                    title: Text(price.label),
                    subtitle: const Text('Source : OpenStreetMap'),
                    trailing: Text(
                      price.value,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
              ],
              if (userPrices.isNotEmpty) ...[
                for (final price in userPrices)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(_priceIcon(price, priceStore), size: 20),
                    title: Text(
                      price.isHappyHour
                          ? '${price.drink.label} · Happy hour'
                          : price.drink.label,
                    ),
                    subtitle: Text(_priceSubtitle(price, priceStore)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formatEuro(price.amount),
                          style: theme.textTheme.titleSmall,
                        ),
                        if (price.pendingSync && priceStore.isRemoteEnabled)
                          IconButton(
                            tooltip: 'Réessayer le partage',
                            icon: const Icon(Icons.sync, size: 20),
                            onPressed: () => _retryPendingSync(context),
                          ),
                        if (priceStore.canDelete(price))
                          IconButton(
                            tooltip: 'Supprimer',
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () => priceStore.remove(price),
                          ),
                      ],
                    ),
                  ),
              ],
              const Divider(height: 28),
              const _SectionTitle(title: 'Informations'),
              const SizedBox(height: 4),
              if (bar.address != null)
                _InfoTile(
                  icon: Icons.place_outlined,
                  label: 'Adresse',
                  value: bar.address!,
                ),
              if (bar.openingHours != null)
                _InfoTile(
                  icon: Icons.schedule,
                  label: 'Horaires',
                  value: bar.openingHours!,
                ),
              if (bar.happyHours != null)
                _InfoTile(
                  icon: Icons.celebration_outlined,
                  label: 'Happy hours',
                  value: bar.happyHours!,
                ),
              if (bar.phone != null)
                _InfoTile(
                  icon: Icons.phone_outlined,
                  label: 'Téléphone',
                  value: bar.phone!,
                  onTap: () => _tryLaunch(context, () => callPhone(bar.phone!)),
                ),
              if (bar.website != null)
                _InfoTile(
                  icon: Icons.language,
                  label: 'Site web',
                  value: bar.website!,
                  onTap: () => _tryLaunch(
                    context,
                    () => openExternal(Uri.parse(bar.website!)),
                  ),
                ),
              if (bar.menuUrl != null)
                _InfoTile(
                  icon: Icons.menu_book_outlined,
                  label: 'Carte / Menu',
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
                    'Aucune information complémentaire renseignée sur '
                    'OpenStreetMap.',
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
                  label: const Text('Voir ou compléter sur OpenStreetMap'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openAddPriceDialog(BuildContext context, Bar bar) async {
    final priceStore = widget.priceStore;
    final result = await showDialog<
        ({DrinkType drink, double amount, bool isHappyHour})>(
      context: context,
      builder: (_) => _AddPriceDialog(
        isRemoteEnabled: priceStore.isRemoteEnabled,
      ),
    );
    if (result == null) return;
    final saved = await priceStore.add(
      barId: bar.id,
      drink: result.drink,
      amount: result.amount,
      isHappyHour: result.isHappyHour,
    );
    if (!context.mounted || !priceStore.isRemoteEnabled) return;
    final String message;
    if (saved.pendingSync) {
      final detail = priceStore.lastSyncError;
      message = detail == null
          ? 'Prix enregistré localement. Il sera partagé dès le retour de la connexion.'
          : 'En attente de partage ($detail)';
    } else {
      message = 'Prix partagé avec la communauté.';
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _retryPendingSync(BuildContext context) async {
    final priceStore = widget.priceStore;
    await priceStore.syncPending();
    if (!context.mounted) return;
    final message = priceStore.pendingSyncCount == 0
        ? 'Prix partagés avec la communauté.'
        : 'Partage toujours en attente (${priceStore.lastSyncError ?? 'réseau indisponible'})';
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

  static String _priceSubtitle(UserPrice price, UserPriceStore store) {
    final date = _formatDate(price.recordedAt);
    if (price.pendingSync) {
      return 'Noté le $date · En attente de partage';
    }
    if (price.isShared) {
      return store.isMine(price)
          ? 'Noté par vous le $date · Partagé'
          : 'Partagé par la communauté le $date';
    }
    return 'Noté le $date (sur cet appareil)';
  }

  static String _formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year}';
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.bar});

  final Bar bar;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: () => _tryLaunch(
            context,
            () => openDirections(bar.position, bar.name),
          ),
          icon: const Icon(Icons.directions),
          label: const Text('Itinéraire'),
        ),
        if (bar.phone != null)
          OutlinedButton.icon(
            onPressed: () => _tryLaunch(context, () => callPhone(bar.phone!)),
            icon: const Icon(Icons.phone_outlined),
            label: const Text('Appeler'),
          ),
        if (bar.menuUrl != null)
          OutlinedButton.icon(
            onPressed: () => _tryLaunch(
              context,
              () => openExternal(Uri.parse(bar.menuUrl!)),
            ),
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Carte'),
          ),
        if (bar.website != null)
          OutlinedButton.icon(
            onPressed: () => _tryLaunch(
              context,
              () => openExternal(Uri.parse(bar.website!)),
            ),
            icon: const Icon(Icons.language),
            label: const Text('Site'),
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
  const _AddPriceDialog({required this.isRemoteEnabled});

  final bool isRemoteEnabled;

  @override
  State<_AddPriceDialog> createState() => _AddPriceDialogState();
}

class _AddPriceDialogState extends State<_AddPriceDialog> {
  final _controller = TextEditingController();
  DrinkType _drink = DrinkType.pint;
  bool _isHappyHour = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = parseAmount(_controller.text);
    if (amount == null || amount <= 0 || amount > 500) {
      setState(() => _error = 'Indiquez un prix valide en euros (ex. 6,50).');
      return;
    }
    Navigator.of(context).pop((
      drink: _drink,
      amount: amount,
      isHappyHour: _isHappyHour,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Noter un prix'),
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
                    label: Text(drink.label),
                    selected: _drink == drink,
                    onSelected: (_) => setState(() => _drink = drink),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            FilterChip(
              avatar: const Icon(Icons.celebration_outlined, size: 18),
              label: const Text('Tarif Happy hour'),
              selected: _isHappyHour,
              onSelected: (selected) => setState(() => _isHappyHour = selected),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Prix en euros',
                hintText: '6,50',
                suffixText: '€',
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
                        ? 'Ce prix sera partagé avec les autres utilisateurs.'
                        : 'Enregistré uniquement sur cet appareil.',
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
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Enregistrer'),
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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Impossible d\'ouvrir ce lien.')),
    );
  }
}
