import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import 'session.dart';

/// A notification that arrived while the app was open.
class PushNote {
  PushNote({required this.title, required this.body, required this.type, this.id});

  factory PushNote.from(RemoteMessage m) => PushNote(
        title: m.notification?.title ?? 'GarageDesk',
        body: m.notification?.body ?? '',
        type: '${m.data['type'] ?? ''}',
        id: m.data['id']?.toString(),
      );

  final String title;
  final String body;

  /// "appointment" or "job".
  final String type;
  final String? id;
}

/// Push notifications through Firebase Cloud Messaging.
///
/// 1. [init] starts Firebase when the app starts. If Firebase is not set up (no `flutterfire configure`),
///    push is simply off and the rest of the app works as before.
/// 2. [register] runs after sign-in and on each start: it asks for permission (once) and sends this
///    phone's token to the server, which keeps it for the signed-in account.
/// 3. The server sends a notification when something happens. With the app closed, the phone shows it;
///    with the app open, [foreground] gets it and the app shows a banner.
/// 4. Tapping a notification sets [tapped]; the home screens open the right place.
/// 5. [unregister] on sign-out, so the next person on this phone does not get your notifications.
class Push {
  Push._();

  static final Push instance = Push._();

  /// Firebase started (push can work).
  bool available = false;

  /// Set when the user taps a notification; the home screen handles it and sets it back to null.
  final ValueNotifier<PushNote?> tapped = ValueNotifier<PushNote?>(null);

  final StreamController<PushNote> _foreground = StreamController<PushNote>.broadcast();

  /// Notifications that arrive while the app is on screen.
  Stream<PushNote> get foreground => _foreground.stream;

  String? _token;
  Future<void>? _registering;
  StreamSubscription<String>? _refresh;

  Future<void> init() async {
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      available = true;
    } catch (e) {
      debugPrint('Push notifications are off: $e');
      return;
    }
    FirebaseMessaging.onMessage.listen((m) => _foreground.add(PushNote.from(m)));
    FirebaseMessaging.onMessageOpenedApp.listen((m) => tapped.value = PushNote.from(m));
    try {
      // The app was closed and started by tapping a notification.
      final first = await FirebaseMessaging.instance.getInitialMessage();
      if (first != null) tapped.value = PushNote.from(first);
    } catch (_) {}
  }

  /// Customers and the owner get notifications; other staff use the web app.
  static bool _wanted(Session s) => s.signedIn && (s.user!.isCustomer || s.user!.isOwner);

  static String _path(Session s) => s.user!.isCustomer ? '/customer/devices' : '/devices';

  /// Tell the server this phone's token. Safe to call often: one run at a time, errors are ignored
  /// (no connection now means it is sent on the next start).
  Future<void> register(Session session) {
    if (!available || !_wanted(session)) return Future.value();
    return _registering ??= _register(session).whenComplete(() => _registering = null);
  }

  Future<void> _register(Session session) async {
    try {
      final fcm = FirebaseMessaging.instance;
      // Android 13+ and iOS show the "Allow notifications?" question the first time only.
      final settings = await fcm.requestPermission(alert: true, badge: true, sound: true);
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await fcm.getToken();
      if (token == null) return;
      await _send(session, token);
      // Firebase sometimes renews the token; the server must always have the current one.
      _refresh ??= fcm.onTokenRefresh.listen((t) {
        if (_wanted(session)) _send(session, t).catchError((Object _) {});
      });
    } catch (e) {
      debugPrint('Could not register for notifications: $e');
    }
  }

  Future<void> _send(Session session, String token) async {
    await session.api.post(_path(session), {'token': token, 'platform': Platform.isIOS ? 'ios' : 'android'});
    _token = token;
  }

  /// Before sign-out. Also drops this phone's token at Firebase, so even if the server could not be
  /// reached the old token stops working and the server forgets it on its next send.
  Future<void> unregister(Session session) async {
    if (!available) return;
    if (_wanted(session)) {
      try {
        final token = _token ?? await FirebaseMessaging.instance.getToken();
        if (token != null) {
          await session.api.post('${_path(session)}/remove', {'token': token}).timeout(const Duration(seconds: 5));
        }
      } catch (_) {}
    }
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    _token = null;
  }
}
