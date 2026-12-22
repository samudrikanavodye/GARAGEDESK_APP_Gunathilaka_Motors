import 'dart:async';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'core/push.dart';
import 'customer/customer_data.dart';
import 'customer/customer_home.dart';
import 'customer/welcome_screen.dart';
import 'screens/connect_screen.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/web_app_only_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await store.db.open();
  await session.load();
  await store.load();
  await Push.instance.init();
  // Only the owner's app keeps an offline copy and syncs; customers work online.
  if (session.signedIn && session.user!.isOwner) store.start();
  runApp(const GarageDeskApp());
}

class GarageDeskApp extends StatefulWidget {
  const GarageDeskApp({super.key});

  static const Color brand = Color(0xFF0F5C66);

  /// Lets the notification banner appear over whatever screen is open.
  static final GlobalKey<ScaffoldMessengerState> messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  State<GarageDeskApp> createState() => _GarageDeskAppState();
}

class _GarageDeskAppState extends State<GarageDeskApp> {
  StreamSubscription<PushNote>? _notes;

  @override
  void initState() {
    super.initState();
    _notes = Push.instance.foreground.listen(_showNote);
  }

  @override
  void dispose() {
    _notes?.cancel();
    super.dispose();
  }

  /// A notification while the app is open: fetch the news and show it as a banner.
  void _showNote(PushNote note) {
    final user = session.user;
    if (!session.signedIn || user == null) return;
    if (user.isCustomer) {
      customerData.refresh();
    } else if (user.isOwner) {
      store.scheduleSync(const Duration(milliseconds: 300));
    }
    GarageDeskApp.messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(note.body.isEmpty ? note.title : '${note.title}\n${note.body}'),
        duration: const Duration(seconds: 6),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(label: 'Open', onPressed: () => Push.instance.tapped.value = note),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GarageDesk',
      scaffoldMessengerKey: GarageDeskApp.messenger,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: GarageDeskApp.brand, useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: GarageDeskApp.brand, brightness: Brightness.dark, useMaterial3: true),
      home: const RootGate(),
    );
  }
}

/// Picks the first screen: connect to a server, sign in, or the customer / owner app.
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        if (!session.loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        if (session.server == null) return const ConnectScreen();
        final user = session.user;
        if (!session.signedIn) {
          // A staff sign-in that expired goes straight back to the staff sign-in (unsent changes are kept).
          if (user != null && !user.isCustomer && session.expiredMessage != null) return const LoginScreen();
          return const WelcomeScreen();
        }
        if (user!.isCustomer) return const CustomerHome();
        if (user.isOwner) return const HomeShell();
        return const WebAppOnlyScreen();
      },
    );
  }
}
