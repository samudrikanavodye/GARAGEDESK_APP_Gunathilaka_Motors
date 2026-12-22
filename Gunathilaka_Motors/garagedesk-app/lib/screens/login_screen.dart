import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/config.dart';
import '../core/session.dart';
import '../widgets/common.dart';
import 'setup_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController(text: session.user?.email ?? '');
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  bool _setupRequired = false;

  @override
  void initState() {
    super.initState();
    _checkServer();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _checkServer() async {
    try {
      final h = await Session.check(session.server!);
      if (mounted) setState(() => _setupRequired = h['setupRequired'] == true);
    } catch (_) {
      // Offline: the sign-in button will say so.
    }
  }

  Future<void> _signIn() async {
    setState(() => _busy = true);
    final ok = await attempt(context, () async {
      await session.signIn(_email.text, _password.text);
      if (session.user!.isOwner) await store.signedInAs(session.user!.id);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    // Opened from the welcome screen: go back to the root, which now shows the signed-in app.
    if (ok && Navigator.canPop(context)) Navigator.popUntil(context, (r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final pending = store.pendingCount;
    return Scaffold(
      appBar: Navigator.canPop(context) ? AppBar(title: const Text('Garage staff sign-in')) : null,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 24),
            Icon(Icons.car_repair, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 8),
            Text(store.hasData ? store.garage.name : 'GarageDesk', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 24),
            if (session.expiredMessage != null)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('${session.expiredMessage}'
                      '${pending > 0 ? '\n$pending unsent change${pending == 1 ? ' is' : 's are'} kept and will be sent after you sign in.' : ''}'),
                ),
              ),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: _hide,
              decoration: InputDecoration(
                labelText: 'Password',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
              ),
              onSubmitted: (_) => _signIn(),
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _signIn, child: Text(_busy ? 'Signing in...' : 'Sign in')),
            if (_setupRequired) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('This server is new and has no accounts yet.'),
                    const SizedBox(height: 8),
                    FilledButton.tonal(
                      onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SetupScreen())),
                      child: const Text('Set up the garage and owner account'),
                    ),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 32),
            Text('Server: ${session.server}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            if (!hasBuiltInServer)
            TextButton(
              onPressed: () async {
                if (pending > 0 &&
                    !await confirm(context, title: 'Change server?', message: 'Unsent changes on this phone will be lost.', ok: 'Change', danger: true)) {
                  return;
                }
                await store.wipe();
                await session.forgetServer();
              },
              child: const Text('Use a different server'),
            ),
            const EmptyNote('Forgot your password? Ask the garage owner to set a new one.\n'
                'Service advisors and technicians work in the GarageDesk web app on the garage computer.'),
          ],
        ),
      ),
    );
  }
}
