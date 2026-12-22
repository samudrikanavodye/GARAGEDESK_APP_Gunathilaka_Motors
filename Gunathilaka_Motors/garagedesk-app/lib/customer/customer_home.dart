import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/push.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import 'book_screen.dart';
import 'bookings_tab.dart';
import 'customer_data.dart';
import 'history_screen.dart';
import 'vehicles_tab.dart';

/// The customer app: home, bookings, vehicles, account.
class CustomerHome extends StatefulWidget {
  const CustomerHome({super.key});

  @override
  State<CustomerHome> createState() => _CustomerHomeState();
}

class _CustomerHomeState extends State<CustomerHome> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    customerData.refresh();
    Push.instance.tapped.addListener(_openTapped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Push.instance.register(session);
      _openTapped(); // the app was started by tapping a notification
    });
  }

  @override
  void dispose() {
    Push.instance.tapped.removeListener(_openTapped);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A tapped notification: bookings news opens Bookings, "vehicle ready" opens Home.
  void _openTapped() {
    final note = Push.instance.tapped.value;
    if (note == null || !mounted) return;
    Push.instance.tapped.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _tab = note.type == 'appointment' ? 1 : 0);
    customerData.refresh();
  }

  /// Back in the app: fetch the latest booking answers and job status.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) customerData.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          _HomeTab(onBookings: () => setState(() => _tab = 1)),
          const BookingsTab(),
          const VehiclesTab(),
          const _AccountTab(),
        ],
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: customerData,
        builder: (context, _) {
          final proposed = customerData.bookings.where((b) => b.status == 'Proposed').length;
          return NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
              NavigationDestination(
                icon: Badge(isLabelVisible: proposed > 0, label: Text('$proposed'), child: const Icon(Icons.event_note_outlined)),
                selectedIcon: const Icon(Icons.event_note),
                label: 'Bookings',
              ),
              const NavigationDestination(icon: Icon(Icons.directions_car_outlined), selectedIcon: Icon(Icons.directions_car), label: 'Vehicles'),
              const NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Account'),
            ],
          );
        },
      ),
    );
  }
}

class _HomeTab extends StatelessWidget {
  const _HomeTab({required this.onBookings});
  final VoidCallback onBookings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: customerData,
      builder: (context, _) {
        final d = customerData;
        final g = d.garage;
        final next = d.upcoming;
        return Scaffold(
          appBar: AppBar(title: Text(g?.name ?? 'GarageDesk')),
          floatingActionButton: g == null
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BookScreen())),
                  icon: const Icon(Icons.event_available),
                  label: const Text('Book a visit'),
                ),
          body: RefreshIndicator(
            onRefresh: d.refresh,
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text('Hello ${firstName('${d.me['name'] ?? session.user?.name ?? ''}')}',
                      style: Theme.of(context).textTheme.headlineSmall),
                ),
                if (d.loading && g == null) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
                if (d.error != null && g == null)
                  Card(
                    margin: const EdgeInsets.all(12),
                    child: ListTile(
                      leading: const Icon(Icons.cloud_off),
                      title: const Text('Cannot reach the garage'),
                      subtitle: Text(d.error!),
                      trailing: IconButton(icon: const Icon(Icons.refresh), onPressed: d.refresh),
                    ),
                  ),
                if (d.inWorkshop.isNotEmpty) ...[
                  const _Title('At the garage now'),
                  for (final j in d.inWorkshop) JobCard(j),
                ],
                if (next.isNotEmpty) ...[
                  const _Title('Next booking'),
                  BookingTile(next.first),
                  if (next.length > 1) TextButton(onPressed: onBookings, child: Text('See all ${next.length} bookings')),
                ],
                if (g != null && d.inWorkshop.isEmpty && next.isEmpty)
                  const EmptyNote('Nothing booked. Tap "Book a visit" to ask for a service, inspection or repair.'),
                if (g != null && !g.bookingsEnabled)
                  const EmptyNote('Online booking is closed at the moment. You can still call the garage.'),
                if (g != null && g.phone.isNotEmpty)
                  Card(
                    margin: const EdgeInsets.all(12),
                    child: Row(children: [
                      Expanded(child: ListTile(leading: const Icon(Icons.call), title: const Text('Call the garage'), subtitle: Text(g.phone), onTap: () => callNumber(context, g.phone))),
                      IconButton(
                        tooltip: 'WhatsApp',
                        icon: const Icon(Icons.chat_outlined),
                        onPressed: () => whatsApp(context, g.phone, 'Hello ${g.name}, '),
                      ),
                    ]),
                  ),
                const SizedBox(height: 80),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text(text, style: Theme.of(context).textTheme.titleMedium));
}

class _AccountTab extends StatelessWidget {
  const _AccountTab();

  Future<void> _editProfile(BuildContext context) async {
    final me = customerData.me;
    final name = TextEditingController(text: '${me['name'] ?? ''}');
    final phone = TextEditingController(text: '${me['phone'] ?? ''}');
    final address = TextEditingController(text: '${me['address'] ?? ''}');
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('My details'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile number')),
            TextField(controller: address, decoration: const InputDecoration(labelText: 'Address')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (save == true && context.mounted) {
      await attempt(context, () => customerData.updateProfile(name: name.text.trim(), phone: phone.text.trim(), address: address.text.trim()),
          done: 'Saved');
    }
  }

  Future<void> _changePassword(BuildContext context) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change password'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'Current password')),
          TextField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'New password (8+, letters and numbers)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Change')),
        ],
      ),
    );
    if (save == true && context.mounted) {
      await attempt(context, () => customerData.changePassword(current.text, next.text),
          done: 'Password changed. Other phones are signed out.');
    }
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final password = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Your sign-in is deleted and open bookings are cancelled. '
              'The garage keeps its service and invoice records of your vehicles.'),
          TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Your password')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep account')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (go == true && context.mounted) await attempt(context, () => customerData.deleteAccount(password.text));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: customerData,
      builder: (context, _) {
        final me = customerData.me;
        return Scaffold(
          appBar: AppBar(title: const Text('Account')),
          body: ListView(
            children: [
              ListTile(
                leading: CircleAvatar(child: Text(initials('${me['name'] ?? session.user?.name ?? ''}'))),
                title: Text('${me['name'] ?? session.user?.name ?? ''}'),
                subtitle: Text('${session.user?.email ?? ''}\n${me['phone'] ?? ''}'),
                isThreeLine: true,
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => _editProfile(context),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.history),
                title: const Text('Service history and invoices'),
                onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const HistoryScreen())),
              ),
              ListTile(leading: const Icon(Icons.password), title: const Text('Change password'), onTap: () => _changePassword(context)),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Sign out'),
                onTap: () async {
                  customerData.clear();
                  await session.signOut();
                },
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error),
                title: Text('Delete my account', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                onTap: () => _deleteAccount(context),
              ),
            ],
          ),
        );
      },
    );
  }
}
