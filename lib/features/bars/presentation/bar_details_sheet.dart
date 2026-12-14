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

class _BarDetailsSheet extends StatelessWidget {
  const _BarDetailsSheet({required this.nearby, required this.priceStore});

  final NearbyBar nearby;
  final UserPriceStore priceStore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bar = nearby.bar;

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
                    label: Text(formatDistance(nearby.distanceMeters)),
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
                  'Aucun prix disponible pour ce bar pour le moment. Vous '
                  'pouvez noter un prix constaté sur place : il sera '
                  'enregistré sur votre téléphone.',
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
                    leading: const Icon(Icons.local_offer_outlined, size: 20),
                    title: Text(price.drink.label),
                    subtitle: Text(
                      'Noté le ${_formatDate(price.recordedAt)} (sur cet appareil)',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formatEuro(price.amount),
                          style: theme.textTheme.titleSmall,
                        ),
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
    final result = await showDialog<({DrinkType drink, double amount})>(
      context: context,
      builder: (_) => const _AddPriceDialog(),
    );
    if (result == null) return;
    await priceStore.add(
      barId: bar.id,
      drink: result.drink,
      amount: result.amount,
    );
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
  const _AddPriceDialog();

  @override
  State<_AddPriceDialog> createState() => _AddPriceDialogState();
}

class _AddPriceDialogState extends State<_AddPriceDialog> {
  final _controller = TextEditingController();
  DrinkType _drink = DrinkType.pint;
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
    Navigator.of(context).pop((drink: _drink, amount: amount));
  }

  @override
  Widget build(BuildContext context) {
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
            const SizedBox(height: 16),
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
