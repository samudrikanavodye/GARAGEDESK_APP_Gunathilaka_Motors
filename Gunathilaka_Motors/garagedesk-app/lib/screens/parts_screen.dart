import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';

/// Parts catalogue and stock.
class PartsScreen extends StatefulWidget {
  const PartsScreen({super.key});

  @override
  State<PartsScreen> createState() => _PartsScreenState();
}

class _PartsScreenState extends State<PartsScreen> {
  String _query = '';
  String _cat = 'All';

  @override
  Widget build(BuildContext context) {
    final me = session.user!;
    return Scaffold(
      appBar: AppBar(title: const Text('Parts and stock'), actions: const [SyncButton()]),
      floatingActionButton: me.isOffice
          ? FloatingActionButton(
              tooltip: 'Add part',
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PartScreen())),
              child: const Icon(Icons.add),
            )
          : null,
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final cats = ['All', 'Low stock', ...{for (final p in store.parts) p.cat}];
          var list = store.parts.where((p) => _cat == 'All' || (_cat == 'Low stock' ? p.isLow : p.cat == _cat)).toList();
          if (_query.isNotEmpty) list = list.where((p) => '${p.name} ${p.sku}'.toLowerCase().contains(_query)).toList();
          list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          final value = store.parts.fold<double>(0, (a, p) => a + p.stock * p.cost);
          return Column(children: [
            const OfflineBanner(),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Part name or SKU', border: OutlineInputBorder(), isDense: true),
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: cats
                    .map((c) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(label: Text(c), selected: _cat == c, onSelected: (_) => setState(() => _cat = c)),
                        ))
                    .toList(),
              ),
            ),
            if (me.isOffice)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(alignment: Alignment.centerLeft, child: Text('${store.parts.length} parts · stock value ${money(value)}')),
              ),
            Expanded(
              child: list.isEmpty
                  ? const EmptyNote('No parts here yet.')
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 88),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final p = list[i];
                        return ListTile(
                          title: Text(p.name),
                          subtitle: Text('${p.sku} · ${p.cat} · ${money(p.price)} / ${p.unit}'),
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(qty(p.stock), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                            if (p.isLow)
                              Text('reorder', style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12))
                            else
                              Text('min ${qty(p.reorder)}', style: Theme.of(context).textTheme.bodySmall),
                          ]),
                          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PartScreen(partId: p.id))),
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }
}

/// Add or edit a part; adjust its stock.
class PartScreen extends StatefulWidget {
  const PartScreen({super.key, this.partId});
  final String? partId;

  @override
  State<PartScreen> createState() => _PartScreenState();
}

class _PartScreenState extends State<PartScreen> {
  final _form = GlobalKey<FormState>();
  late final Part? _part = store.part(widget.partId);
  late final _sku = TextEditingController(text: _part?.sku ?? '');
  late final _name = TextEditingController(text: _part?.name ?? '');
  late final _cat = TextEditingController(text: _part?.cat ?? '');
  late final _unit = TextEditingController(text: _part?.unit ?? 'pc');
  late final _price = TextEditingController(text: _part == null ? '' : qty(_part!.price));
  late final _cost = TextEditingController(text: _part == null ? '' : qty(_part!.cost));
  late final _reorder = TextEditingController(text: _part == null ? '0' : qty(_part!.reorder));
  final _stock = TextEditingController(text: '0');

  @override
  void dispose() {
    for (final c in [_sku, _name, _cat, _unit, _price, _cost, _reorder, _stock]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await attempt(
      context,
      () => store.savePart(
        existing: _part,
        sku: _sku.text,
        name: _name.text.trim(),
        cat: _cat.text.trim().isEmpty ? 'Other' : _cat.text.trim(),
        unit: _unit.text.trim().isEmpty ? 'pc' : _unit.text.trim(),
        price: double.tryParse(_price.text) ?? 0,
        cost: double.tryParse(_cost.text) ?? 0,
        reorder: double.tryParse(_reorder.text) ?? 0,
        openingStock: double.tryParse(_stock.text) ?? 0,
      ),
      done: 'Part saved',
    );
    if (ok && mounted) Navigator.pop(context);
  }

  Future<void> _adjust(Part p, double change) async {
    await attempt(context, () => store.adjustStock(p, change, change > 0 ? 'Stock received' : 'Stock correction'));
  }

  @override
  Widget build(BuildContext context) {
    final office = session.user!.isOffice;
    String? required(String? v) => v == null || v.trim().isEmpty ? 'Required' : null;
    InputDecoration deco(String label) => InputDecoration(labelText: label, border: const OutlineInputBorder());
    return Scaffold(
      appBar: AppBar(
        title: Text(_part?.name ?? 'New part'),
        actions: [
          if (_part != null && session.user!.isOwner)
            PopupMenuButton<String>(
              onSelected: (_) async {
                if (!await confirm(context, title: 'Delete part?', message: 'Existing job cards keep their lines. Needs a connection.', ok: 'Delete', danger: true)) {
                  return;
                }
                if (!context.mounted) return;
                final ok = await attempt(context, () => store.deletePart(_part!), done: 'Part deleted');
                if (ok && context.mounted) Navigator.pop(context);
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete part'))],
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_part != null)
            ListenableBuilder(
              listenable: store,
              builder: (context, _) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('In stock', style: Theme.of(context).textTheme.labelLarge),
                    Text('${qty(_part!.stock)} ${_part!.unit}', style: Theme.of(context).textTheme.headlineMedium),
                    if (office) ...[
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, children: [
                        for (final n in [-1.0, 1.0, 5.0, 10.0])
                          OutlinedButton(onPressed: () => _adjust(_part!, n), child: Text(n > 0 ? '+${qty(n)}' : qty(n))),
                      ]),
                    ],
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 12),
          TextFormField(controller: _name, enabled: office, validator: required, decoration: deco('Part name')),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextFormField(controller: _sku, enabled: office, validator: required, textCapitalization: TextCapitalization.characters, decoration: deco('SKU'))),
            const SizedBox(width: 12),
            Expanded(child: TextFormField(controller: _cat, enabled: office, decoration: deco('Category'))),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            if (office) ...[
              Expanded(child: TextFormField(controller: _cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Cost (Rs)'))),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: TextFormField(
                controller: _price,
                enabled: office,
                validator: required,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: deco('Selling price (Rs)'),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(width: 80, child: TextFormField(controller: _unit, enabled: office, decoration: deco('Unit'))),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            if (_part == null) ...[
              Expanded(child: TextFormField(controller: _stock, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Opening stock'))),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: TextFormField(
                controller: _reorder,
                enabled: office,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: deco('Reorder level'),
              ),
            ),
          ]),
          const SizedBox(height: 20),
          if (office) FilledButton(onPressed: _save, child: Text(_part == null ? 'Add part' : 'Save')),
          if (_part != null) _Movements(partId: _part!.id),
        ]),
      ),
    );
  }
}

/// Recent stock changes, fetched from the server (needs a connection).
class _Movements extends StatelessWidget {
  const _Movements({required this.partId});
  final String partId;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: FutureBuilder<dynamic>(
        future: session.api.get('/parts/$partId/movements'),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
          if (snap.hasError || snap.data is! List) return const EmptyNote('Stock history shows when the phone is connected.');
          final rows = (snap.data as List).whereType<Map>().take(15).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Recent stock changes', style: Theme.of(context).textTheme.titleMedium),
            ...rows.map((m) {
              final change = (m['change'] as num?)?.toDouble() ?? 0;
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Text(change > 0 ? '+${qty(change)}' : qty(change),
                    style: TextStyle(fontWeight: FontWeight.bold, color: change > 0 ? Colors.green.shade700 : Theme.of(context).colorScheme.error)),
                title: Text('${m['reason'] ?? ''}'),
                subtitle: Text('${m['author'] ?? ''} · ${whenText('${m['at'] ?? ''}')}'),
              );
            }),
          ]);
        },
      ),
    );
  }
}
