import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/config.dart';
import '../screens/login_screen.dart';
import '../widgets/common.dart';
import 'customer_auth.dart';
import 'customer_data.dart';

/// First screen for anyone not signed in: the garage, and the way in for customers.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late Future<GarageInfo> _garage = CustomerData.loadGarage();

  void _open(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<GarageInfo>(
          future: _garage,
          builder: (context, snap) {
            final g = snap.data;
            return RefreshIndicator(
              onRefresh: () async {
                setState(() => _garage = CustomerData.loadGarage());
                await _garage.catchError((_) => GarageInfo({}));
              },
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 24),
                  Icon(Icons.car_repair, size: 64, color: theme.colorScheme.primary),
                  const SizedBox(height: 12),
                  Text(g?.name ?? 'GarageDesk', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
                  if ((g?.tagline ?? '').isNotEmpty)
                    Text(g!.tagline, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 8),
                  const Text('Book a service, inspection or repair and follow your car while it is with us.', textAlign: TextAlign.center),
                  const SizedBox(height: 28),
                  FilledButton(onPressed: () => _open(const CustomerSignInScreen()), child: const Text('Sign in')),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: () => _open(const RegisterScreen()), child: const Text('Create an account')),
                  const SizedBox(height: 24),
                  if (snap.connectionState == ConnectionState.waiting) const Center(child: CircularProgressIndicator()),
                  if (snap.hasError)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.cloud_off),
                        title: const Text('Cannot reach the garage'),
                        subtitle: Text('${snap.error}'),
                        trailing: IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => _garage = CustomerData.loadGarage())),
                      ),
                    ),
                  if (g != null) _GarageCard(g),
                  const SizedBox(height: 24),
                  TextButton(onPressed: () => _open(const LoginScreen()), child: const Text('Garage staff sign-in')),
                  if (!hasBuiltInServer)
                    TextButton(onPressed: () => session.forgetServer(), child: Text('Server: ${session.server} (change)')),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GarageCard extends StatelessWidget {
  const _GarageCard(this.g);
  final GarageInfo g;

  @override
  Widget build(BuildContext context) {
    final open = g.hours.where((h) => h['open'] == true).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (g.address.isNotEmpty) Row(children: [const Icon(Icons.place_outlined, size: 18), const SizedBox(width: 8), Expanded(child: Text(g.address))]),
          if (g.phone.isNotEmpty)
            TextButton.icon(onPressed: () => callNumber(context, g.phone), icon: const Icon(Icons.call), label: Text(g.phone)),
          if (open.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Opening hours', style: Theme.of(context).textTheme.titleSmall),
            for (final h in open) Text('${h['day']}: ${h['opens']} – ${h['closes']}'),
          ],
        ]),
      ),
    );
  }
}
