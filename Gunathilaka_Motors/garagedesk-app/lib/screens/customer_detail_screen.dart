import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'job_detail_screen.dart';
import 'job_form_screen.dart';

/// Add or edit a customer (works offline). Returns the customer, or null if cancelled.
Future<Customer?> editCustomer(BuildContext context, Customer? existing) async {
  final name = TextEditingController(text: existing?.name ?? '');
  final phone = TextEditingController(text: existing?.phone ?? '');
  final email = TextEditingController(text: existing?.email ?? '');
  final address = TextEditingController(text: existing?.address ?? '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(existing == null ? 'New customer' : 'Edit customer'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: address, decoration: const InputDecoration(labelText: 'Address', border: OutlineInputBorder())),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return null;
  if (name.text.trim().isEmpty || phone.text.trim().isEmpty) {
    showMessage(context, 'Name and mobile are required');
    return null;
  }
  Customer? saved;
  await attempt(context, () async {
    saved = await store.saveCustomer(
      existing: existing,
      name: name.text.trim(),
      phone: phone.text.trim(),
      email: email.text.trim(),
      address: address.text.trim(),
    );
  }, done: 'Customer saved');
  return saved;
}

class CustomerDetailScreen extends StatelessWidget {
  const CustomerDetailScreen({super.key, required this.customerId});
  final String customerId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = store.customer(customerId);
        if (c == null) return Scaffold(appBar: AppBar(), body: const EmptyNote('This customer is no longer on this phone.'));
        final me = session.user!;
        final vehicles = store.vehiclesOf(c.id);
        final jobs = store.jobs.where((j) => j.customerId == c.id).toList()..sort((a, b) => b.date.compareTo(a.date));
        final paid = store.invoices
            .where((i) => i.status == 'Paid' && jobs.any((j) => j.id == i.jobId))
            .fold<double>(0, (a, i) => a + i.total);
        return Scaffold(
          appBar: AppBar(
            title: Text(c.name),
            actions: [
              if (me.isOffice) IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => editCustomer(context, c)),
              const SyncButton(),
            ],
          ),
          body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            Section(
              title: 'Contact',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(child: Text(initials(c.name))),
                  title: Text(c.phone),
                  subtitle: Text([c.email, c.address].where((s) => s.isNotEmpty).join('\n')),
                ),
                Wrap(spacing: 8, children: [
                  OutlinedButton.icon(onPressed: () => callNumber(context, c.phone), icon: const Icon(Icons.call_outlined), label: const Text('Call')),
                  OutlinedButton.icon(
                    onPressed: () => whatsApp(context, c.phone, 'Hello ${firstName(c.name)}, this is ${store.garage.name}.'),
                    icon: const Icon(Icons.chat_outlined),
                    label: const Text('WhatsApp'),
                  ),
                ]),
                const SizedBox(height: 8),
                Text('Visits on this phone: ${jobs.length} · Paid: ${money(paid)}', style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            Section(
              title: 'Vehicles',
              trailing: me.isOffice
                  ? IconButton(tooltip: 'Add vehicle', icon: const Icon(Icons.add), onPressed: () => _addVehicle(context, c.id))
                  : null,
              child: vehicles.isEmpty
                  ? const EmptyNote('No vehicles yet.')
                  : Column(
                      children: vehicles
                          .map((v) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.directions_car_outlined),
                                title: Text('${v.title} ${v.year ?? ''}'),
                                subtitle: Text('${v.reg} · ${v.fuel} · ${v.odo} km'),
                                trailing: me.isOffice
                                    ? TextButton(
                                        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JobFormScreen(vehicleId: v.id))),
                                        child: const Text('Book'),
                                      )
                                    : null,
                              ))
                          .toList(),
                    ),
            ),
            Section(
              title: 'Service history',
              child: jobs.isEmpty
                  ? EmptyNote('No visits in the last ${store.syncDays} days.')
                  : Column(
                      children: jobs
                          .map((j) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('${j.type} · ${store.vehicle(j.vehicleId)?.reg ?? ''}'),
                                subtitle: Text('${j.label} · ${shortDate(j.date)}${j.total > 0 ? ' · ${money(j.total)}' : ''}'),
                                trailing: StatusChip(j.status),
                                onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JobDetailScreen(jobId: j.id))),
                              ))
                          .toList(),
                    ),
            ),
          ]),
        );
      },
    );
  }

  Future<void> _addVehicle(BuildContext context, String customerId) async {
    final reg = TextEditingController();
    final make = TextEditingController();
    final model = TextEditingController();
    final year = TextEditingController();
    final odo = TextEditingController();
    String fuel = fuels.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Add vehicle'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: reg,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Registration no.', hintText: 'WP CAB-1234', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(controller: make, decoration: const InputDecoration(labelText: 'Make', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: model, decoration: const InputDecoration(labelText: 'Model', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: year, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Year', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              LabeledDropdown<String>(
                label: 'Fuel',
                value: fuel,
                onChanged: (v) => setLocal(() => fuel = v ?? fuel),
                items: fuels.map((f) => DropdownMenuItem(value: f, child: Text(f))).toList(),
              ),
              const SizedBox(height: 12),
              TextField(controller: odo, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Odometer (km)', border: OutlineInputBorder())),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    if (reg.text.trim().isEmpty) {
      showMessage(context, 'Enter the registration number');
      return;
    }
    await attempt(
      context,
      () => store.addVehicle(customerId,
          reg: reg.text, make: make.text.trim(), model: model.text.trim(), year: int.tryParse(year.text), fuel: fuel, odo: int.tryParse(odo.text) ?? 0),
      done: 'Vehicle added',
    );
  }
}
