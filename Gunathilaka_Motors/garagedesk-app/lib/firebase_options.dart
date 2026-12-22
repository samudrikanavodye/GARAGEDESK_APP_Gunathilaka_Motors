// Placeholder until Firebase is set up for this app.
//
// Run `flutterfire configure` in the app folder (see README, "Push notifications"). It REPLACES this file
// with your project's settings. Until then the app works normally, without push notifications.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform =>
      throw UnsupportedError('Firebase is not set up yet: run "flutterfire configure" (see README).');
}
