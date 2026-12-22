import 'package:flutter/material.dart';

import '../app_state.dart';

/// Advisors and technicians work in the staff web app; the mobile app is for customers and the owner.
class WebAppOnlyScreen extends StatelessWidget {
  const WebAppOnlyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = session.user;
    return Scaffold(
      appBar: AppBar(title: const Text('GarageDesk')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(Icons.computer, size: 56, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text('Hello ${user?.name ?? ''}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(
            'Your work (${user?.roleLabel ?? 'staff'}) is in the GarageDesk web app. '
            'Open it in the browser on the garage computer or a tablet on the garage Wi-Fi:',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          SelectableText('${session.server}/staff', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 24),
          OutlinedButton(onPressed: () => session.signOut(), child: const Text('Sign out')),
        ],
      ),
    );
  }
}
