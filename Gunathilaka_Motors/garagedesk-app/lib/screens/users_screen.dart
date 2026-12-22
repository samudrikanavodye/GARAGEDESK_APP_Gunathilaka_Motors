import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../widgets/common.dart';

/// Staff accounts (owner only). Needs a connection: accounts live on the server.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  late Future<dynamic> _users = session.api.get('/users');

  void _reload() => setState(() => _users = session.api.get('/users'));

  static const _roles = {'owner': 'Owner', 'advisor': 'Service advisor', 'technician': 'Technician'};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Staff accounts')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add_alt), label: const Text('Add')),
      body: FutureBuilder<dynamic>(
        future: _users,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              EmptyNote('Staff accounts need a connection to the server.\n${snap.error}'),
              TextButton(onPressed: _reload, child: const Text('Try again')),
            ]);
          }
          final users = (snap.data as List).whereType<Map>().toList();
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.only(bottom: 88), children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Owner: everything. Service advisor: bookings, customers, stock, invoices. '
                    'Technician: works their jobs; cannot change prices or hand over vehicles.'),
              ),
              ...users.map((u) {
                final active = u['active'] == true;
                return ListTile(
                  leading: CircleAvatar(child: Text(initials('${u['name']}'))),
                  title: Text('${u['name']}${active ? '' : ' (disabled)'}'),
                  subtitle: Text('${u['email']} · ${_roles[u['role']] ?? u['role']}'
                      '${u['lastLoginAt'] == null ? '' : '\nLast sign-in ${whenText('${u['lastLoginAt']}')}'}'),
                  isThreeLine: u['lastLoginAt'] != null,
                  onTap: () => _edit(Map<String, dynamic>.from(u)),
                );
              }),
            ]),
          );
        },
      ),
    );
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final email = TextEditingController();
    final phone = TextEditingController();
    final password = TextEditingController();
    String role = 'technician';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('New staff account'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email (to sign in)', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              LabeledDropdown<String>(
                label: 'Role',
                value: role,
                onChanged: (v) => setLocal(() => role = v ?? role),
                items: _roles.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
              ),
              if (role == 'technician') ...[
                const SizedBox(height: 12),
                TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile', border: OutlineInputBorder())),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: password,
                decoration: const InputDecoration(
                  labelText: 'First password',
                  helperText: 'At least 8 characters, letters and numbers. Ask them to change it.',
                  helperMaxLines: 2,
                  border: OutlineInputBorder(),
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final done = await attempt(context, () async {
      await session.api.post('/users', {
        'name': name.text.trim(),
        'email': email.text.trim(),
        'role': role,
        'password': password.text,
        'phone': phone.text.trim(),
      });
    }, done: 'Account created');
    if (done) {
      _reload();
      store.scheduleSync(const Duration(milliseconds: 100)); // a new technician profile
    }
  }

  Future<void> _edit(Map<String, dynamic> u) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text('${u['name']}'), subtitle: Text('${u['email']}')),
          ListTile(leading: const Icon(Icons.badge_outlined), title: const Text('Change role'), onTap: () => Navigator.pop(ctx, 'role')),
          ListTile(leading: const Icon(Icons.password), title: const Text('Set a new password'), onTap: () => Navigator.pop(ctx, 'password')),
          ListTile(
            leading: Icon(u['active'] == true ? Icons.block : Icons.check_circle_outline),
            title: Text(u['active'] == true ? 'Disable account' : 'Enable account'),
            onTap: () => Navigator.pop(ctx, 'active'),
          ),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    final id = u['id'];
    if (action == 'role') {
      final role = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Role'),
          children: _roles.entries.map((e) => SimpleDialogOption(onPressed: () => Navigator.pop(ctx, e.key), child: Text(e.value))).toList(),
        ),
      );
      if (role == null || !mounted) return;
      if (await attempt(context, () => session.api.patch('/users/$id', {'role': role}), done: 'Role changed')) _reload();
    } else if (action == 'password') {
      final ctl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('New password'),
          content: TextField(
            controller: ctl,
            decoration: const InputDecoration(helperText: 'They are signed out on every phone and sign in with this.', helperMaxLines: 2),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Set password')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      await attempt(context, () => session.api.post('/users/$id/password', {'password': ctl.text}), done: 'Password set');
    } else if (action == 'active') {
      final enable = u['active'] != true;
      if (!enable &&
          !await confirm(context, title: 'Disable ${u['name']}?', message: 'They are signed out and cannot sign in until enabled again.', ok: 'Disable', danger: true)) {
        return;
      }
      if (!mounted) return;
      if (await attempt(context, () => session.api.patch('/users/$id', {'active': enable}), done: enable ? 'Account enabled' : 'Account disabled')) _reload();
    }
  }
}
