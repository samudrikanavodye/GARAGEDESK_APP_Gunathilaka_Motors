import 'package:flutter/material.dart';

import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'customer_data.dart';

/// Where a job card is on its way to "Ready", for the progress bar.
double jobProgress(String status) {
  final i = jobFlow.indexOf(status == 'Waiting Parts' ? 'In Progress' : status);
  return i < 0 ? 0 : (i + 1) / jobFlow.length;
}

class JobCard extends StatelessWidget {
  const JobCard(this.job, {super.key});
  final CJob job;

  @override
  Widget build(BuildContext context) {
    final v = customerData.vehicle(job.vehicleId);
    final inv = customerData.invoiceForJob(job.id);
    final done = job.checklist.where((c) => c['done'] == true).length;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (v != null) Plate(v.reg),
            const SizedBox(width: 8),
            Expanded(child: Text(job.type, style: Theme.of(context).textTheme.titleMedium)),
            StatusChip(job.status),
          ]),
          const SizedBox(height: 12),
          if (job.status != 'Delivered') ...[
            LinearProgressIndicator(value: jobProgress(job.status)),
            const SizedBox(height: 8),
            Text(job.status == 'Ready'
                ? 'Your vehicle is ready to collect.'
                : job.status == 'Waiting Parts'
                    ? 'Waiting for parts.'
                    : 'Checklist: $done of ${job.checklist.length} done.'),
          ],
          Text('JC-${job.no} · ${niceDate(job.date)}', style: Theme.of(context).textTheme.bodySmall),
          if (inv != null)
            TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InvoiceView(inv))),
              child: Text('Invoice INV-${inv.no}: Rs ${money2(inv.total)} (${inv.status})'),
            )
          else if (job.estimate > 0)
            Text('Work so far: Rs ${money2(job.estimate)} (before tax and any discount)', style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }
}

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: customerData,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Service history')),
        body: RefreshIndicator(
          onRefresh: customerData.refresh,
          child: ListView(
            children: [
              if (customerData.jobs.isEmpty) const EmptyNote('No visits yet.'),
              for (final j in customerData.jobs) JobCard(j),
            ],
          ),
        ),
      ),
    );
  }
}

class InvoiceView extends StatelessWidget {
  const InvoiceView(this.inv, {super.key});
  final CInvoice inv;

  @override
  Widget build(BuildContext context) {
    final g = customerData.garage;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text('Invoice INV-${inv.no}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (g != null) ...[Text(g.name, style: t.titleLarge), if (g.address.isNotEmpty) Text(g.address)],
          const SizedBox(height: 8),
          Row(children: [Expanded(child: Text(niceDate(inv.date))), StatusChip(inv.status)]),
          const Divider(height: 24),
          for (final i in inv.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text('${i['desc']}')),
                Text('${qty(num.parse('${i['qty']}'))} × ${money2(num.parse('${i['price']}'))}'),
              ]),
            ),
          const Divider(height: 24),
          _row('Subtotal', money2(inv.subtotal)),
          if (inv.discount > 0) _row('Discount', '− ${money2(inv.discount)}'),
          if (inv.taxRate > 0) _row('VAT ${qty(inv.taxRate)}%', money2(inv.tax)),
          _row('Total (Rs)', money2(inv.total), bold: true),
          if (inv.status == 'Paid') _row('Paid', '${inv.method}, ${niceDate(inv.paidAt)}'),
        ],
      ),
    );
  }

  Widget _row(String a, String b, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(a, style: bold ? const TextStyle(fontWeight: FontWeight.bold) : null)),
          Text(b, style: bold ? const TextStyle(fontWeight: FontWeight.bold) : null),
        ]),
      );
}
