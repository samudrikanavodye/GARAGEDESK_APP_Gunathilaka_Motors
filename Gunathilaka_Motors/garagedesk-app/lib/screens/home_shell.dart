import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/push.dart';
import 'appointments_screen.dart';
import 'customers_screen.dart';
import 'dashboard_screen.dart';
import 'jobs_screen.dart';
import 'more_screen.dart';
import 'schedule_screen.dart';

/// Bottom navigation with the five main areas.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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

  /// A tapped notification: booking news opens the booking requests, "job" news the Jobs tab.
  void _openTapped() {
    final note = Push.instance.tapped.value;
    if (note == null || !mounted) return;
    Push.instance.tapped.value = null;
    store.scheduleSync(const Duration(milliseconds: 300));
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst);
    if (note.type == 'appointment') {
      nav.push(MaterialPageRoute<void>(builder: (_) => const AppointmentsScreen()));
    } else {
      setState(() => _tab = 1);
    }
  }

  /// Back in the foreground: send waiting changes and fetch others' changes.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) store.scheduleSync(const Duration(milliseconds: 300));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          DashboardScreen(onOpenJobs: () => setState(() => _tab = 1)),
          const JobsScreen(),
          const ScheduleScreen(),
          const CustomersScreen(),
          const MoreScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.build_outlined), selectedIcon: Icon(Icons.build), label: 'Jobs'),
          NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Schedule'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Customers'),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}
