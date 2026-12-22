import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../widgets/common.dart';

/// Technicians: who is on shift, their jobs today, clock in and out.
class TechniciansScreen extends StatelessWidget {
  const TechniciansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final me = session.user!;
    return Scaffold(
      appBar: AppBar(title: const Text('Technicians'), actions: const [SyncButton()]),
      floatingActionButton: me.isOffice
          ? FloatingActionButton(tooltip: 'Add technician', onPressed: () => _add(context), child: const Icon(Icons.person_add_alt))
          : null,
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final today = todayIso();
          final techs = store.techs.where((t) => t.active).toList();
          if (techs.isEmpty) {
            return const EmptyNote('No technicians yet. A technician profile is created with each technician account (More › Staff accounts).');
          }
          return ListView(padding: const EdgeInsets.only(bottom: 88), children: [
            const OfflineBanner(),
            for (final t in techs)
              Builder(builder: (context) {
                final todayJobs = store.jobs.where((j) => j.techId == t.id && j.date == today).length;
                final active = store.jobs.where((j) => j.techId == t.id && ['In Progress', 'Waiting Parts', 'Quality Check'].contains(j.status)).toList();
                final canClock = !me.isTechnician || me.techId == t.id;
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(child: Text(initials(t.name))),
                        title: Text(t.name + (me.techId == t.id ? ' (you)' : '')),
                        subtitle: Text('${t.role} · ${t.phone}'),
                        trailing: Chip(label: Text(t.clockedIn ? 'On shift' : 'Off')),
                      ),
                      Text('Jobs today: $todayJobs'),
                      ...active.map((j) => Text('${j.status}: ${j.type} · ${store.vehicle(j.vehicleId)?.reg ?? ''}')),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, children: [
                        if (canClock)
                          FilledButton.tonal(
                            onPressed: () => attempt(context, () => store.clock(t), done: '${firstName(t.name)} clocked ${t.clockedIn ? 'out' : 'in'}'),
                            child: Text(t.clockedIn ? 'Clock out' : 'Clock in'),
                          ),
                        if (t.phone.isNotEmpty)
                          OutlinedButton.icon(onPressed: () => callNumber(context, t.phone), icon: const Icon(Icons.call_outlined), label: const Text('Call')),
                      ]),
                    ]),
                  ),
                );
              }),
          ]);
        },
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final name = TextEditingController();
    final role = TextEditingController(text: 'Mechanic');
    final phone = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add technician'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('For someone who will not use the app. Staff who sign in get a profile with their account.'),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: role, decoration: const InputDecoration(labelText: 'Job title', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile', border: OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || !context.mounted || name.text.trim().isEmpty) return;
    await attempt(context, () => store.addTechnician(name.text.trim(), role.text.trim(), phone.text.trim()), done: 'Technician added');
  }
}
