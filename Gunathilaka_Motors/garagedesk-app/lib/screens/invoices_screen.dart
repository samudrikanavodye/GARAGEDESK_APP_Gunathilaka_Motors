import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import 'invoice_screen.dart';

class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  String _filter = 'Unpaid';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Invoices'), actions: const [SyncButton()]),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final list = store.invoices.where((i) => _filter == 'All' || i.status == _filter).toList()
            ..sort((a, b) => (b.no ?? 1 << 30).compareTo(a.no ?? 1 << 30));
          final sum = list.where((i) => i.status != 'Void').fold<double>(0, (a, i) => a + i.total);
          return Column(children: [
            const OfflineBanner(),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Unpaid', label: Text('Unpaid')),
                  ButtonSegment(value: 'Paid', label: Text('Paid')),
                  ButtonSegment(value: 'Void', label: Text('Void')),
                  ButtonSegment(value: 'All', label: Text('All')),
                ],
                selected: {_filter},
                onSelectionChanged: (s) => setState(() => _filter = s.first),
              ),
            ),
            Text('${list.length} invoices · ${money(sum)}'),
            Expanded(
              child: list.isEmpty
                  ? const EmptyNote('No invoices here. Create one from a job card.')
                  : ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final inv = list[i];
                        final j = store.job(inv.jobId);
                        final c = store.customer(j?.customerId);
                        final v = store.vehicle(j?.vehicleId);
                        return ListTile(
                          title: Text('${inv.label} · ${c?.name ?? ''}'),
                          subtitle: Text('${shortDate(inv.date)} · ${v?.reg ?? ''} · ${j?.type ?? ''}'),
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(money(inv.total), style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text(inv.status, style: Theme.of(context).textTheme.bodySmall),
                          ]),
                          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InvoiceScreen(invoiceId: inv.id))),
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
