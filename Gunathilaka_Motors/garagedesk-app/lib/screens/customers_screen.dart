import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import 'customer_detail_screen.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final me = session.user!;
    return Scaffold(
      appBar: AppBar(title: const Text('Customers'), actions: const [SyncButton()]),
      floatingActionButton: me.isOffice
          ? FloatingActionButton(
              tooltip: 'Add customer',
              onPressed: () => editCustomer(context, null),
              child: const Icon(Icons.person_add_alt),
            )
          : null,
      body: Column(children: [
        const OfflineBanner(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Name, phone or plate', border: OutlineInputBorder(), isDense: true),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: store,
            builder: (context, _) {
              var list = List.of(store.customers)..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
              if (_query.isNotEmpty) {
                list = list.where((c) {
                  final regs = store.vehiclesOf(c.id).map((v) => '${v.reg} ${v.model}').join(' ');
                  return '${c.name} ${c.phone} $regs'.toLowerCase().contains(_query);
                }).toList();
              }
              if (list.isEmpty) return const EmptyNote('No customers yet.');
              return ListView.separated(
                padding: const EdgeInsets.only(bottom: 88),
                itemCount: list.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final c = list[i];
                  final vs = store.vehiclesOf(c.id);
                  final open = store.jobs.where((j) => j.customerId == c.id && j.isOpen).length;
                  return ListTile(
                    leading: CircleAvatar(child: Text(initials(c.name))),
                    title: Text(c.name),
                    subtitle: Text('${c.phone} · ${vs.length} vehicle${vs.length == 1 ? '' : 's'}${vs.isEmpty ? '' : ' · ${vs.first.reg}'}'),
                    trailing: open > 0 ? Badge(label: Text('$open'), child: const Icon(Icons.build_outlined)) : null,
                    onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CustomerDetailScreen(customerId: c.id))),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
