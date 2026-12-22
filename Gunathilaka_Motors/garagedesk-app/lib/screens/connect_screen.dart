import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/api.dart';
import '../core/session.dart';
import '../widgets/common.dart';

/// First screen on a new phone: the address of the garage server.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _address = TextEditingController(text: 'http://');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Session.check(_address.text);
      // The sign-in screen opens next; on a new server it offers the first-run set-up.
      await session.setServer(_address.text);
    } on OfflineException catch (e) {
      setState(() => _error = 'Could not reach the server: $e\n${e.detail ?? ''}');
    } catch (e) {
      setState(() => _error = 'Could not reach the server: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 32),
            Icon(Icons.car_repair, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text('GarageDesk', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text('Connect this phone to your garage server.', textAlign: TextAlign.center),
            const SizedBox(height: 32),
            TextField(
              controller: _address,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Server address',
                hintText: 'http://192.168.1.10:8080',
                helperText: 'Shown on the garage PC where GarageDesk runs',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _connect(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _busy ? null : _connect,
              icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link),
              label: const Text('Connect'),
            ),
            const SizedBox(height: 24),
            const EmptyNote('The phone must be on the garage Wi-Fi the first time. After that it keeps working offline.'),
          ],
        ),
      ),
    );
  }
}