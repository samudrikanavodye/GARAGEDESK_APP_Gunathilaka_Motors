import 'package:flutter/material.dart';

import '../app_state.dart';
import '../widgets/common.dart';

/// First-run set-up of a new server: the garage profile and the owner's account.
/// The server allows this only once, while it has no users.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _form = GlobalKey<FormState>();
  final _garage = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _gEmail = TextEditingController();
  final _reg = TextEditingController();
  final _rate = TextEditingController(text: '2500');
  final _tax = TextEditingController(text: '0');
  final _owner = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_garage, _address, _phone, _gEmail, _reg, _rate, _tax, _owner, _email, _password, _password2]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) => v == null || v.trim().isEmpty ? 'Required' : null;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final ok = await attempt(context, () async {
      await session.setUp({
        'garage': {
          'name': _garage.text.trim(),
          'address': _address.text.trim(),
          'phone': _phone.text.trim(),
          'email': _gEmail.text.trim(),
          'reg': _reg.text.trim(),
          'labourRate': double.tryParse(_rate.text) ?? 0,
          'taxRate': double.tryParse(_tax.text) ?? 0,
        },
        'ownerName': _owner.text.trim(),
        'email': _email.text.trim(),
        'password': _password.text,
      });
      await store.signedInAs(session.user!.id);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Widget _field(TextEditingController c, String label, {String? Function(String?)? validator, TextInputType? type, bool obscure = false, String? helper}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: c,
        validator: validator,
        keyboardType: type,
        obscureText: obscure,
        decoration: InputDecoration(labelText: label, helperText: helper, border: const OutlineInputBorder()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Set up this server')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('This server is new. Enter the garage details and create the owner account. '
                'The owner adds the other staff accounts afterwards.'),
            const SizedBox(height: 16),
            Text('Garage', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _field(_garage, 'Garage name', validator: _required),
            _field(_address, 'Address'),
            _field(_phone, 'Phone', type: TextInputType.phone),
            _field(_gEmail, 'Email', type: TextInputType.emailAddress),
            _field(_reg, 'Business registration no.'),
            Row(children: [
              Expanded(child: _field(_rate, 'Labour rate (Rs/hour)', type: TextInputType.number)),
              const SizedBox(width: 12),
              Expanded(child: _field(_tax, 'VAT %', type: TextInputType.number, helper: '0 if not VAT-registered')),
            ]),
            const SizedBox(height: 8),
            Text('Owner account', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _field(_owner, 'Your name', validator: _required),
            _field(_email, 'Email (used to sign in)', type: TextInputType.emailAddress, validator: _required),
            _field(_password, 'Password', obscure: true, helper: 'At least 8 characters, letters and numbers',
                validator: (v) => v == null || v.length < 8 ? 'At least 8 characters' : null),
            _field(_password2, 'Repeat password', obscure: true,
                validator: (v) => v != _password.text ? 'Passwords do not match' : null),
            const SizedBox(height: 8),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Setting up...' : 'Create owner account')),
          ],
        ),
      ),
    );
  }
}
