import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../widgets/common.dart';

/// Garage profile (owner), own password, server, sign out.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _form = GlobalKey<FormState>();
  final _g = store.garage;
  late final _name = TextEditingController(text: _g.name);
  late final _tagline = TextEditingController(text: _g.tagline);
  late final _address = TextEditingController(text: _g.address);
  late final _phone = TextEditingController(text: _g.phone);
  late final _email = TextEditingController(text: _g.email);
  late final _reg = TextEditingController(text: _g.reg);
  late final _rate = TextEditingController(text: qty(_g.labourRate));
  late final _tax = TextEditingController(text: qty(_g.taxRate));

  @override
  void dispose() {
    for (final c in [_name, _tagline, _address, _phone, _email, _reg, _rate, _tax]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _saveGarage() async {
    if (!_form.currentState!.validate()) return;
    await attempt(
      context,
      () => store.saveGarage({
        'name': _name.text.trim(),
        'tagline': _tagline.text.trim(),
        'address': _address.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'reg': _reg.text.trim(),
        'labourRate': double.tryParse(_rate.text) ?? 0,
        'taxRate': double.tryParse(_tax.text) ?? 0,
      }),
      done: 'Garage profile saved',
    );
  }

  Future<void> _changePassword() async {
    final current = TextEditingController();
    final next = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change password'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'Current password', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(
            controller: next,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'New password', helperText: 'At least 8 characters, letters and numbers', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Change')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await attempt(context, () async {
      if (store.pendingCount > 0) await store.sync();
      final res = await session.api.post('/auth/password', {'current': current.text, 'password': next.text});
      await session.acceptToken(res as Map);
    }, done: 'Password changed. Other phones are signed out.');
  }

  Future<void> _signOut() async {
    final pending = store.pendingCount;
    final message = pending > 0
        ? '$pending change${pending == 1 ? ' has' : 's have'} not reached the server yet and will be lost. Connect to the garage Wi-Fi first to send them.'
        : 'The garage data is removed from this phone. Sign in again to download it.';
    if (!await confirm(context, title: 'Sign out?', message: message, ok: 'Sign out', danger: pending > 0)) return;
    await store.wipe();
    await session.signOut();
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final me = session.user!;
    InputDecoration deco(String l, {String? helper}) => InputDecoration(labelText: l, helperText: helper, border: const OutlineInputBorder());
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Section(
          title: 'Your account',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(contentPadding: EdgeInsets.zero, title: Text(me.name), subtitle: Text('${me.email} · ${me.roleLabel}')),
            Wrap(spacing: 8, children: [
              OutlinedButton(onPressed: _changePassword, child: const Text('Change password')),
              OutlinedButton(onPressed: _signOut, child: const Text('Sign out')),
            ]),
          ]),
        ),
        Section(
          title: 'Server',
          child: ListenableBuilder(
            listenable: store,
            builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(session.server ?? ''),
              Text(store.online ? 'Connected' : 'Offline${store.lastError == null ? '' : ': ${store.lastError}'}'),
              if (store.lastSync != null) Text('Last synced ${whenText(store.lastSync!.toUtc().toIso8601String())}'),
              Text('Keeps open jobs and the last ${store.syncDays} days on this phone for offline use.', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
        Section(
          title: 'Garage profile',
          child: Form(
            key: _form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!me.isOwner) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Only the owner can change these.')),
              TextFormField(controller: _name, enabled: me.isOwner, decoration: deco('Garage name'),
                  validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null),
              gap,
              TextFormField(controller: _tagline, enabled: me.isOwner, decoration: deco('Tagline')),
              gap,
              TextFormField(controller: _address, enabled: me.isOwner, decoration: deco('Address')),
              gap,
              TextFormField(controller: _phone, enabled: me.isOwner, keyboardType: TextInputType.phone, decoration: deco('Phone')),
              gap,
              TextFormField(controller: _email, enabled: me.isOwner, keyboardType: TextInputType.emailAddress, decoration: deco('Email')),
              gap,
              TextFormField(controller: _reg, enabled: me.isOwner, decoration: deco('Business registration no.')),
              gap,
              Row(children: [
                Expanded(child: TextFormField(controller: _rate, enabled: me.isOwner, keyboardType: TextInputType.number, decoration: deco('Labour Rs/hour'))),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(controller: _tax, enabled: me.isOwner, keyboardType: TextInputType.number, decoration: deco('VAT %', helper: 'New invoices')),
                ),
              ]),
              if (me.isOwner) ...[gap, FilledButton(onPressed: _saveGarage, child: const Text('Save profile'))],
            ]),
          ),
        ),
      ]),
    );
  }
}
