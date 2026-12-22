import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'customer_detail_screen.dart';
import 'invoice_screen.dart';
import 'job_form_screen.dart';
import 'signature_screen.dart';

/// One job card: status, checklist, parts and labour, photos, notes, signature, billing.
class JobDetailScreen extends StatelessWidget {
  const JobDetailScreen({super.key, required this.jobId});
  final String jobId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final j = store.job(jobId);
        if (j == null) {
          return Scaffold(appBar: AppBar(), body: const EmptyNote('This job card is no longer on this phone.'));
        }
        final me = session.user!;
        return Scaffold(
          appBar: AppBar(
            title: Text(j.label),
            actions: [
              if (me.isOffice && j.isOpen)
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JobFormScreen(job: j))),
                ),
              const SyncButton(),
              if (me.isOwner)
                PopupMenuButton<String>(
                  onSelected: (v) => _delete(context, j),
                  itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete job card'))],
                ),
            ],
          ),
          body: Column(children: [
            const OfflineBanner(),
            Expanded(
              child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                _StatusSection(job: j),
                _CustomerSection(job: j),
                _ChecklistSection(job: j),
                _LinesSection(job: j),
                _PhotosSection(job: j),
                _NotesSection(job: j),
                _SignatureSection(job: j),
                if (me.isOffice) _BillingSection(job: j),
                Section(
                  title: 'Activity',
                  child: Column(
                    children: j.history.reversed
                        .map((h) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.circle, size: 10, color: statusColors[h.status]),
                              title: Text(h.status),
                              subtitle: h.author.isEmpty ? null : Text(h.author),
                              trailing: Text(whenText(h.at)),
                            ))
                        .toList(),
                  ),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }

  Future<void> _delete(BuildContext context, Job j) async {
    if (!await confirm(context,
        title: 'Delete ${j.label}?', message: 'Parts on this job go back into stock. This needs a connection to the server.', ok: 'Delete', danger: true)) {
      return;
    }
    if (!context.mounted) return;
    final ok = await attempt(context, () => store.deleteJob(j), done: 'Job card deleted');
    if (ok && context.mounted) Navigator.pop(context);
  }
}

/* ---------------- status ---------------- */

class _StatusSection extends StatelessWidget {
  const _StatusSection({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final j = job;
    final me = session.user!;
    final idx = jobFlow.indexOf(j.status == 'Waiting Parts' ? 'In Progress' : j.status);
    final String? next = j.status == 'Waiting Parts' ? 'In Progress' : (idx >= 0 && idx + 1 < jobFlow.length ? jobFlow[idx + 1] : null);
    const labels = {'In Progress': 'Start work', 'Quality Check': 'Send to quality check', 'Ready': 'Mark ready for pickup', 'Delivered': 'Deliver to customer'};
    final nextLabel = j.status == 'Waiting Parts' ? 'Parts arrived · resume' : labels[next];
    final canNext = next != null && (next != 'Delivered' || me.isOffice);
    final colour = statusColors[j.status] ?? Colors.grey;

    return Section(
      title: '${j.type} · ${j.date == todayIso() ? 'Today' : niceDate(j.date)} ${j.start}',
      trailing: StatusChip(j.status),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 8),
        Row(
          children: List.generate(
            jobFlow.length,
            (i) => Expanded(
              child: Container(
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: i <= idx ? colour : Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text('${qty(j.hours)} h booked', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (canNext)
            FilledButton.icon(onPressed: () => _move(context, next!), icon: const Icon(Icons.check), label: Text(nextLabel ?? next!)),
          if (next == 'Delivered' && !me.isOffice) const Text('Ready. The office hands the vehicle over.'),
          if (j.status == 'In Progress')
            OutlinedButton(onPressed: () => _move(context, 'Waiting Parts'), child: const Text('Waiting for parts')),
          if (j.status == 'Ready')
            OutlinedButton.icon(onPressed: () => _notify(context), icon: const Icon(Icons.chat_outlined), label: const Text('Notify customer')),
          if (j.status == 'Delivered' && me.isOwner) OutlinedButton(onPressed: () => _move(context, 'Ready'), child: const Text('Reopen')),
        ]),
      ]),
    );
  }

  Future<void> _move(BuildContext context, String status) async {
    final j = job;
    if (status == 'Quality Check' && j.checklistDone < j.checklist.length) {
      if (!await confirm(context,
          title: 'Checklist not complete', message: '${j.checklist.length - j.checklistDone} items are still open. Send to quality check anyway?', ok: 'Send')) {
        return;
      }
    }
    if (!context.mounted) return;
    if (status == 'Delivered' && j.invoiceId == null) {
      if (!await confirm(context, title: 'Deliver without an invoice?', message: 'You can still create the invoice later.', ok: 'Deliver')) return;
    }
    if (!context.mounted) return;
    await attempt(context, () => store.setStatus(j, status), done: '${j.label}: $status');
  }

  Future<void> _notify(BuildContext context) async {
    final j = job;
    final c = store.customer(j.customerId);
    final v = store.vehicle(j.vehicleId);
    if (c == null) return;
    final inv = store.invoice(j.invoiceId);
    final due = inv != null && inv.status == 'Unpaid' ? ' Amount due: Rs ${money2(inv.total)}.' : '';
    await whatsApp(context, c.phone,
        'Hello ${firstName(c.name)}, your ${v?.title ?? 'vehicle'} (${v?.reg ?? ''}) is ready for pickup at ${store.garage.name}.$due Thank you!');
    await store.addNote(j, 'Customer notified: vehicle ready.');
  }
}

/* ---------------- customer & vehicle ---------------- */

class _CustomerSection extends StatelessWidget {
  const _CustomerSection({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final c = store.customer(job.customerId);
    final v = store.vehicle(job.vehicleId);
    final t = store.tech(job.techId);
    return Section(
      title: 'Customer and vehicle',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(c?.name ?? 'Unknown customer'),
          subtitle: Text(c?.phone ?? ''),
          onTap: c == null ? null : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CustomerDetailScreen(customerId: c.id))),
          trailing: c == null
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(tooltip: 'Call', icon: const Icon(Icons.call_outlined), onPressed: () => callNumber(context, c.phone)),
                  IconButton(
                    tooltip: 'WhatsApp',
                    icon: const Icon(Icons.chat_outlined),
                    onPressed: () => whatsApp(context, c.phone,
                        'Hello ${firstName(c.name)}, this is ${store.garage.name} about your ${v?.title ?? 'vehicle'} (${v?.reg ?? ''}).'),
                  ),
                ]),
        ),
        if (v != null)
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Plate(v.reg),
            Text([v.title, if (v.year != null) '${v.year}', v.fuel].where((s) => s.isNotEmpty).join(' · ')),
          ]),
        const SizedBox(height: 8),
        Text('Odometer in: ${job.odoIn == 0 ? 'not recorded' : '${job.odoIn} km'}'),
        Text('Technician: ${t?.name ?? 'Unassigned'}'),
        if (job.complaint.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Complaint', style: Theme.of(context).textTheme.labelLarge),
          Text(job.complaint),
        ],
      ]),
    );
  }
}

/* ---------------- checklist ---------------- */

class _ChecklistSection extends StatelessWidget {
  const _ChecklistSection({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final j = job;
    return Section(
      title: 'Checklist',
      trailing: Text('${j.checklistDone}/${j.checklist.length}'),
      child: Column(
        children: List.generate(j.checklist.length, (i) {
          final item = j.checklist[i];
          return CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: item.done,
            title: Text(item.text, style: item.done ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
            onChanged: (v) => attempt(context, () => store.toggleChecklist(j, i, v ?? false)),
          );
        }),
      ),
    );
  }
}

/* ---------------- parts & labour ---------------- */

class _LinesSection extends StatelessWidget {
  const _LinesSection({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final j = job;
    final inv = store.invoice(j.invoiceId);
    final locked = inv != null && inv.status != 'Void';
    return Section(
      title: 'Parts and labour',
      trailing: locked
          ? const Chip(avatar: Icon(Icons.lock_outline, size: 16), label: Text('Invoiced'))
          : PopupMenuButton<String>(
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Add',
              onSelected: (v) => v == 'part' ? _addPart(context) : _addLabour(context),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'part', child: Text('Add part')),
                PopupMenuItem(value: 'labour', child: Text('Add labour')),
              ],
            ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (j.parts.isEmpty && j.labour.isEmpty) const EmptyNote('No parts or labour yet. Parts are taken from stock when added.'),
        ...j.parts.map((p) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(p.name),
              subtitle: Text('${qty(p.qty)} × ${money2(p.price)}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(money2(p.amount)),
                if (!locked)
                  IconButton(icon: const Icon(Icons.close, size: 18), tooltip: 'Remove', onPressed: () => attempt(context, () => store.removePart(j, p), done: 'Part returned to stock')),
              ]),
            )),
        ...j.labour.map((l) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('Labour · ${l.desc}'),
              subtitle: Text('${qty(l.hours)} h × ${money2(l.rate)}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(money2(l.amount)),
                if (!locked)
                  IconButton(icon: const Icon(Icons.close, size: 18), tooltip: 'Remove', onPressed: () => attempt(context, () => store.removeLabour(j, l))),
              ]),
            )),
        if (j.parts.isNotEmpty || j.labour.isNotEmpty) ...[
          const Divider(),
          Row(children: [
            Expanded(child: Text('Parts ${money(j.partsTotal)} · Labour ${money(j.labourTotal)}', style: Theme.of(context).textTheme.bodySmall)),
            Text('Rs ${money2(j.total)}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
        ],
      ]),
    );
  }

  Future<void> _addPart(BuildContext context) async {
    final office = session.user!.isOffice;
    final available = store.parts.where((p) => p.stock > 0).toList()..sort((a, b) => a.name.compareTo(b.name));
    if (available.isEmpty) {
      showMessage(context, 'No parts in stock');
      return;
    }
    Part selected = available.first;
    final qtyCtl = TextEditingController(text: '1');
    final priceCtl = TextEditingController(text: qty(selected.price));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Add part to ${job.label}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            LabeledDropdown<Part>(
              label: 'Part',
              value: selected,
              onChanged: (p) => setLocal(() {
                if (p == null) return;
                selected = p;
                priceCtl.text = qty(p.price);
              }),
              items: available
                  .map((p) => DropdownMenuItem(value: p, child: Text('${p.name} (${qty(p.stock)} ${p.unit})', overflow: TextOverflow.ellipsis)))
                  .toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: qtyCtl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Quantity', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: priceCtl,
              enabled: office,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Unit price (Rs)',
                helperText: office ? null : 'List price',
                border: const OutlineInputBorder(),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    final q = double.tryParse(qtyCtl.text) ?? 0;
    final price = double.tryParse(priceCtl.text);
    if (ok != true || !context.mounted) return;
    if (q <= 0) {
      showMessage(context, 'Enter a quantity');
      return;
    }
    await attempt(context, () => store.addPart(job, selected, q, price: office ? price : null),
        done: '${selected.name} added · ${qty(selected.stock - q)} left');
  }

  Future<void> _addLabour(BuildContext context) async {
    final office = session.user!.isOffice;
    final desc = TextEditingController(text: '${job.type} labour');
    final hours = TextEditingController(text: '1');
    final rate = TextEditingController(text: qty(store.garage.labourRate));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add labour'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: desc, decoration: const InputDecoration(labelText: 'Work done', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(
            controller: hours,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Hours', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: rate,
            enabled: office,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Rate (Rs/hour)', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    final d = desc.text.trim();
    final h = double.tryParse(hours.text) ?? 0;
    final r = double.tryParse(rate.text);
    if (ok != true || !context.mounted) return;
    if (d.isEmpty || h <= 0) {
      showMessage(context, 'Enter the work done and the hours');
      return;
    }
    await attempt(context, () => store.addLabour(job, d, h, rate: office ? r : null));
  }
}

/* ---------------- photos ---------------- */

class _PhotosSection extends StatelessWidget {
  const _PhotosSection({required this.job});
  final Job job;

  Widget _thumb(Photo p) {
    if (p.dataUrl != null) return dataUrlImage(p.dataUrl!);
    return Image.network(
      '${session.server}${p.url}',
      headers: session.api.authHeaders,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.image_not_supported_outlined)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Section(
      title: 'Photos',
      trailing: IconButton(tooltip: 'Add photo', icon: const Icon(Icons.add_a_photo_outlined), onPressed: () => _add(context)),
      child: job.photos.isEmpty
          ? const EmptyNote('No photos yet.')
          : Wrap(
              spacing: 8,
              runSpacing: 8,
              children: job.photos
                  .map((p) => InkWell(
                        onTap: () => _view(context, p),
                        child: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 96, height: 96, child: _thumb(p))),
                      ))
                  .toList(),
            ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take photo'), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
        ]),
      ),
    );
    if (source == null) return;
    try {
      final file = await ImagePicker().pickImage(source: source, maxWidth: 1280, maxHeight: 1280, imageQuality: 70);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final mime = file.mimeType ?? (file.path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg');
      await store.addPhoto(job, 'data:$mime;base64,${base64Encode(bytes)}');
      if (context.mounted) showMessage(context, 'Photo added');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _view(BuildContext context, Photo p) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(borderRadius: const BorderRadius.vertical(top: Radius.circular(28)), child: _thumb(p)),
          OverflowBar(alignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Close')),
          ]),
        ]),
      ),
    );
    if (remove == true && context.mounted) await attempt(context, () => store.removePhoto(job, p));
  }
}

/* ---------------- notes ---------------- */

class _NotesSection extends StatelessWidget {
  const _NotesSection({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    return Section(
      title: 'Notes',
      trailing: IconButton(tooltip: 'Add note', icon: const Icon(Icons.note_add_outlined), onPressed: () => _add(context)),
      child: job.notes.isEmpty
          ? const EmptyNote('No notes.')
          : Column(
              children: job.notes.reversed
                  .map((n) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(n.text),
                        subtitle: Text([if (n.author.isNotEmpty) n.author, whenText(n.at)].join(' · ')),
                      ))
                  .toList(),
            ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final ctl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add note'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Findings, customer approval, parts on order...', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (text == null || text.isEmpty || !context.mounted) return;
    await attempt(context, () => store.addNote(job, text));
  }
}

/* ---------------- signature ---------------- */

class _SignatureSection extends StatelessWidget {
  const _SignatureSection({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final c = store.customer(job.customerId);
    return Section(
      title: 'Customer sign-off',
      trailing: job.signature == null
          ? null
          : TextButton(onPressed: () => attempt(context, () => store.setSignature(job, null)), child: const Text('Clear')),
      child: job.signature == null
          ? Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.draw_outlined),
                label: const Text('Capture signature'),
                onPressed: () async {
                  final dataUrl = await Navigator.push<String>(
                    context,
                    MaterialPageRoute<String>(builder: (_) => SignatureScreen(name: c?.name ?? 'Customer', jobLabel: job.label)),
                  );
                  if (dataUrl != null && context.mounted) await attempt(context, () => store.setSignature(job, dataUrl), done: 'Signature saved');
                },
              ),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(4),
                child: dataUrlImage(job.signature!, fit: BoxFit.contain, height: 110),
              ),
              const SizedBox(height: 4),
              Text('Signed by ${c?.name ?? 'customer'}${job.signedAt == null ? '' : ' · ${whenText(job.signedAt)}'}',
                  style: Theme.of(context).textTheme.bodySmall),
            ]),
    );
  }
}

/* ---------------- billing ---------------- */

class _BillingSection extends StatelessWidget {
  const _BillingSection({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final inv = store.invoice(job.invoiceId);
    final live = inv != null && inv.status != 'Void';
    return Section(
      title: 'Billing',
      child: live
          ? ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text('${inv.label} · Rs ${money2(inv.total)}'),
              subtitle: Text(inv.status),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InvoiceScreen(invoiceId: inv.id))),
            )
          : Row(children: [
              Expanded(child: Text(job.total > 0 ? 'Ready to bill Rs ${money2(job.total)}' : 'Add parts or labour to bill this job.')),
              FilledButton.tonal(onPressed: job.total > 0 ? () => _create(context) : null, child: const Text('Create invoice')),
            ]),
    );
  }

  Future<void> _create(BuildContext context) async {
    final ctl = TextEditingController(text: '0');
    final tax = store.garage.taxRate;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Invoice for ${job.label}'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Parts and labour: Rs ${money2(job.total)}${tax > 0 ? '\nVAT ${qty(tax)}% is added.' : ''}'),
          const SizedBox(height: 4),
          const Text('After invoicing, the parts and labour are locked.'),
          const SizedBox(height: 12),
          TextField(
            controller: ctl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Discount (Rs)', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create invoice')),
        ],
      ),
    );
    final discount = double.tryParse(ctl.text) ?? 0;
    if (ok != true || !context.mounted) return;
    try {
      final inv = await store.createInvoice(job, discount);
      if (context.mounted) {
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InvoiceScreen(invoiceId: inv.id)));
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}
