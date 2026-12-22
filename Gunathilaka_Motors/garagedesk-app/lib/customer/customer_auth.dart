import 'package:flutter/material.dart';

import '../app_state.dart';
import '../widgets/common.dart';
import 'customer_data.dart';

/// After a successful sign-in the root screen shows the customer app; close the sign-in pages.
/// A phone that held the owner's offline copy of the garage's data is cleared first.
Future<void> _backToRoot(BuildContext context) async {
  if (store.hasData) await store.wipe();
  if (context.mounted && Navigator.canPop(context)) Navigator.popUntil(context, (r) => r.isFirst);
}

String? _emailError(String v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim()) ? null : 'Enter a valid email address';

String? _passwordError(String v) {
  if (v.length < 8) return 'At least 8 characters';
  if (!RegExp(r'[A-Za-z]').hasMatch(v) || !RegExp(r'\d').hasMatch(v)) return 'Use letters and numbers';
  return null;
}

class CustomerSignInScreen extends StatefulWidget {
  const CustomerSignInScreen({super.key});

  @override
  State<CustomerSignInScreen> createState() => _CustomerSignInScreenState();
}

class _CustomerSignInScreenState extends State<CustomerSignInScreen> {
  final _email = TextEditingController(text: session.user?.isCustomer == true ? session.user!.email : '');
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() => _busy = true);
    customerData.clear();
    final ok = await attempt(context, () => session.customerSignIn(_email.text, _password.text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) await _backToRoot(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (session.expiredMessage != null && session.user?.isCustomer == true)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(session.expiredMessage!)),
            ),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: _hide,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'Password',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
            ),
            onSubmitted: (_) => _signIn(),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _signIn, child: Text(_busy ? 'Signing in...' : 'Sign in')),
          TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ForgotPasswordScreen(email: _email.text))),
            child: const Text('Forgot your password?'),
          ),
        ],
      ),
    );
  }
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _busy = false;
  bool _hide = true;

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    customerData.clear();
    final ok = await attempt(context,
        () => session.register(name: _name.text, email: _email.text, phone: _phone.text, password: _password.text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) await _backToRoot(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create an account')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Your name', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
              validator: (v) => _emailError(v ?? ''),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Mobile number', hintText: '07X XXX XXXX', border: OutlineInputBorder()),
              validator: (v) => RegExp(r'^[+0-9 ()-]{7,30}$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid phone number',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: _hide,
              decoration: InputDecoration(
                labelText: 'Password',
                helperText: 'At least 8 characters, letters and numbers',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
              ),
              validator: (v) => _passwordError(v ?? ''),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _repeat,
              obscureText: _hide,
              decoration: const InputDecoration(labelText: 'Repeat password', border: OutlineInputBorder()),
              validator: (v) => v == _password.text ? null : 'The passwords are different',
            ),
            const SizedBox(height: 12),
            const Text('The garage uses your name, phone number and email for your bookings and to contact you about your vehicle.'),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _create, child: Text(_busy ? 'Creating...' : 'Create account')),
            const SizedBox(height: 8),
            const EmptyNote('Already a customer of the garage? Sign up with the same phone number; the garage links your service history to your account.'),
          ],
        ),
      ),
    );
  }
}

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});
  final String email;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final err = _emailError(_email.text);
    if (err != null) {
      showMessage(context, err);
      return;
    }
    setState(() => _busy = true);
    await attempt(context, () async {
      _message = await session.forgotPassword(_email.text);
      _sent = true;
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reset() async {
    final err = _passwordError(_password.text);
    if (err != null) {
      showMessage(context, err);
      return;
    }
    setState(() => _busy = true);
    customerData.clear();
    final ok = await attempt(context, () => session.resetPassword(_email.text, _code.text, _password.text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) await _backToRoot(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reset password')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          TextField(
            controller: _email,
            enabled: !_sent,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          if (!_sent) FilledButton(onPressed: _busy ? null : _send, child: const Text('Email me a code')),
          if (_sent) ...[
            if (_message != null) Text(_message!),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(labelText: '6-digit code', border: OutlineInputBorder()),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _reset, child: const Text('Set new password')),
            TextButton(onPressed: _busy ? null : () => setState(() => _sent = false), child: const Text('Send another code')),
          ],
          const SizedBox(height: 16),
          const EmptyNote('No email? Call the garage and ask them to set a new password for you.'),
        ],
      ),
    );
  }
}
