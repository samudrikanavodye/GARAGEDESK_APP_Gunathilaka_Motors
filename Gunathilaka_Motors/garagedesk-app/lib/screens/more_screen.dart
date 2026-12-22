import 'package:flutter/material.dart';

import '../app_state.dart';
import '../widgets/common.dart';
import 'appointments_screen.dart';
import 'booking_settings_screen.dart';
import 'invoices_screen.dart';
import 'parts_screen.dart';
import 'settings_screen.dart';
import 'sync_screen.dart';
import 'technicians_screen.dart';
import 'users_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final me = session.user!;
    void open(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    return Scaffold(
      appBar: AppBar(title: const Text('More'), actions: const [SyncButton()]),
      body: ListView(children: [
        if (me.isOffice)
          ListTile(
            leading: const Icon(Icons.event_note_outlined),
            title: const Text('Bookings from customers'),
            trailing: const WaitingBadge(),
            onTap: () => open(const AppointmentsScreen()),
          ),
        if (me.isOwner)
          ListTile(leading: const Icon(Icons.schedule), title: const Text('Booking settings'), onTap: () => open(const BookingSettingsScreen())),
        ListTile(leading: const Icon(Icons.inventory_2_outlined), title: const Text('Parts and stock'), onTap: () => open(const PartsScreen())),
        if (me.isOffice)
          ListTile(leading: const Icon(Icons.receipt_long_outlined), title: const Text('Invoices'), onTap: () => open(const InvoicesScreen())),
        ListTile(leading: const Icon(Icons.engineering_outlined), title: const Text('Technicians'), onTap: () => open(const TechniciansScreen())),
        if (me.isOwner)
          ListTile(leading: const Icon(Icons.manage_accounts_outlined), title: const Text('Staff accounts'), onTap: () => open(const UsersScreen())),
        ListTile(leading: const Icon(Icons.sync), title: const Text('Sync and offline changes'), onTap: () => open(const SyncScreen())),
        ListTile(leading: const Icon(Icons.settings_outlined), title: const Text('Settings'), onTap: () => open(const SettingsScreen())),
        const Divider(),
        ListTile(
          leading: CircleAvatar(child: Text(me.name.isEmpty ? '?' : me.name[0].toUpperCase())),
          title: Text(me.name),
          subtitle: Text('${me.roleLabel} · ${store.garage.name}'),
        ),
      ]),
    );
  }
}
