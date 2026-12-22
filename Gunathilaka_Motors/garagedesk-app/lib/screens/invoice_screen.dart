import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'job_detail_screen.dart';

/// One invoice: lines, totals, payment, share.
class InvoiceScreen extends StatelessWidget {
  const InvoiceScreen({super.key, required this.invoiceId});
  final String invoiceId;

  String _text(Invoice inv) {
    final j = store.job(inv.jobId);
    final c = store.customer(j?.customerId);
    final v = store.vehicle(j?.vehicleId);
    final g = store.garage;
    final b = StringBuffer()
      ..writeln(g.name)
      ..writeln('Invoice ${inv.label} · ${niceDate(inv.date)}')
      ..writeln('${c?.name ?? ''} · ${v?.reg ?? ''} ${v?.title ?? ''}')
      ..writeln();
    for (final i in inv.items) {
      b.writeln('${i.desc}  ${qty(i.qty)} × ${money2(i.price)} = ${money2(i.amount)}');
    }
    b
      ..writeln()
      ..writeln('Subtotal: Rs ${money2(inv.subtotal)}');
    if (inv.discount > 0) b.writeln('Discount: -Rs ${money2(inv.discount)}');
    if (inv.tax > 0) b.writeln('VAT ${qty(inv.tax)}%: Rs ${money2(inv.taxAmount)}');
    b
      ..writeln('TOTAL: Rs ${money2(inv.total)}')
      ..writeln('Status: ${inv.status}${inv.method == null ? '' : ' (${inv.method})'}');
    if (g.phone.isNotEmpty) b.writeln(g.phone);
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final inv = store.invoice(invoiceId);
        if (inv == null) return Scaffold(appBar: AppBar(), body: const EmptyNote('This invoice is no longer on this phone.'));
        final me = session.user!;
        final j = store.job(inv.jobId);
        final c = store.customer(j?.customerId);
        final v = store.vehicle(j?.vehicleId);
        final g = store.garage;
        final t = Theme.of(context).textTheme;
        return Scaffold(
          appBar: AppBar(
            title: Text(inv.label),
            actions: [
              IconButton(tooltip: 'Share', icon: const Icon(Icons.share_outlined), onPressed: () => shareText(_text(inv), subject: '${g.name} ${inv.label}')),
              const SyncButton(),
              if (me.isOwner && inv.status != 'Void')
                PopupMenuButton<String>(
                  onSelected: (_) => _void(context, inv),
                  itemBuilder: (_) => const [PopupMenuItem(value: 'void', child: Text('Void invoice'))],
                ),
            ],
          ),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: Text(g.name, style: t.titleLarge)),
              Chip(label: Text(inv.status)),
            ]),
            if (g.address.isNotEmpty) Text(g.address),
            if (g.phone.isNotEmpty) Text(g.phone),
            if (g.reg.isNotEmpty) Text('Reg. ${g.reg}'),
            const Divider(height: 24),
            Text('${inv.label} · ${niceDate(inv.date)}', style: t.titleMedium),
            const SizedBox(height: 8),
            Text('Bill to: ${c?.name ?? '-'}${c?.phone.isNotEmpty == true ? ' · ${c!.phone}' : ''}'),
            if (v != null) Text('Vehicle: ${v.reg} · ${v.title}'),
            if (j != null)
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JobDetailScreen(jobId: j.id))),
                child: Text('Job card ${j.label} · ${j.type}'),
              ),
            const Divider(height: 24),
            ...inv.items.map((i) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(i.desc),
                  subtitle: Text('${qty(i.qty)} × ${money2(i.price)}'),
                  trailing: Text(money2(i.amount)),
                )),
            const Divider(),
            _row('Subtotal', money2(inv.subtotal)),
            if (inv.discount > 0) _row('Discount', '-${money2(inv.discount)}'),
            if (inv.tax > 0) _row('VAT ${qty(inv.tax)}%', money2(inv.taxAmount)),
            _row('Total (LKR)', money2(inv.total), bold: true),
            const SizedBox(height: 8),
            if (inv.status == 'Paid') Text('Paid by ${inv.method ?? '-'} on ${niceDate(inv.paidAt)}.'),
            if (inv.no == null) Text('The invoice number is given when this phone syncs.', style: t.bodySmall),
            const SizedBox(height: 16),
            if (inv.status == 'Unpaid' && me.isOffice)
              FilledButton.icon(onPressed: () => _pay(context, inv), icon: const Icon(Icons.payments_outlined), label: const Text('Record payment')),
            const SizedBox(height: 8),
            if (c != null)
              OutlinedButton.icon(
                onPressed: () => whatsApp(context, c.phone, _text(inv)),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('Send by WhatsApp'),
              ),
          ]),
        );
      },
    );
  }

  Widget _row(String label, String value, {bool bold = false}) {
    final style = bold ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 16) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [Expanded(child: Text(label, style: style)), Text(value, style: style)]),
    );
  }

  Future<void> _pay(BuildContext context, Invoice inv) async {
    String method = paymentMethods.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Payment for ${inv.label}'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Amount due: Rs ${money2(inv.total)}'),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: paymentMethods.map((m) => ButtonSegment(value: m, label: Text(m))).toList(),
              selected: {method},
              onSelectionChanged: (s) => setLocal(() => method = s.first),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mark as paid')),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) await attempt(context, () => store.payInvoice(inv, method), done: 'Payment recorded');
  }

  Future<void> _void(BuildContext context, Invoice inv) async {
    if (!await confirm(context,
        title: 'Void ${inv.label}?',
        message: 'It stays on record marked VOID, and the job\'s parts and labour unlock. This needs a connection to the server.',
        ok: 'Void',
        danger: true)) {
      return;
    }
    if (context.mounted) await attempt(context, () => store.voidInvoice(inv), done: 'Invoice voided');
  }
}
