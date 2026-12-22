# GarageDesk app (Flutter)

The phone app for the GarageDesk workshop system at Gunathilaka Motors. Every screen uses standard Flutter
Material widgets. One app has two modes, picked by the account that signs in:

| Who | What they get |
| --- | --- |
| **Customers** (sign up in the app with email + password) | Book a service, inspection or repair at a free time; see the garage's answer (confirmed, new time offered, declined); follow their car in the workshop; service history and invoices; manage vehicles and profile; delete their account. Works online. |
| **The owner** | The full workshop app: job cards, schedule, customers, parts, invoices, staff accounts, plus booking requests and booking settings (opening hours, bays, slot length, holidays). Keeps an offline copy in SQLite and syncs. |
| Service advisors, technicians | Are shown a note to use the **staff web app** (`https://<server>/staff`) on the garage computer. |

The server is the `garagedesk-backend` project.

## What works offline (owner mode)

| Works offline (saved on the phone, sent later) | Needs the server |
| --- | --- |
| Book jobs (new customers and vehicles too), edit jobs, change status | First sign-in, first-run set-up |
| Checklist, parts (stock is updated), labour, notes, photos, signature | Delete a job card, void an invoice |
| Create invoices, record payments | Garage profile, staff accounts, add a technician |
| Add and edit customers and vehicles, clock in and out | Delete a part, stock history |
| Add and edit parts, adjust stock | Change your password |

The phone keeps all customers, vehicles, parts and technicians, every open job, and jobs and invoices from the
last 120 days (the server's `SYNC_DAYS`).

## How sync works

1. A change is applied on the phone straight away, saved in SQLite, and added to a queue (the outbox).
2. The queue is sent to the server in order. Each change carries its own id (`Idempotency-Key`), so a change
   that is sent twice after a lost connection is still applied only once.
3. When the queue is empty, the phone downloads a fresh copy from `/api/sync`.
4. Sync runs every 30 seconds, right after each change, when the app returns to the foreground, and on
   pull-to-refresh.
5. The server can refuse a change. For example, two phones offline may both use the last oil filter. The refused
   change is listed on **More › Sync and offline changes** with the reason; tap it to try again or discard it.
   The records then show the server's version.

The cloud icon in each app bar shows the state: up to date, changes waiting, offline, or refused changes.
New jobs and invoices are numbered (JC-…, INV-…) by the server when they arrive, and show "New job" or
"New invoice" until then.

## Requirements

- Flutter 3.38 or newer (`flutter doctor` without errors under Flutter and Android toolchain)
- Android Studio, and an Android phone or emulator
- The GarageDesk server running (see the backend README)

## Set up and run

```
setup.bat          (Windows; on Mac or Linux: bash setup.sh)
flutter analyze
flutter test
flutter run
```

`setup.bat` runs `flutter create` (the platform folders) and `flutter pub get`; your `lib/`, `test/` and
`AndroidManifest.xml` are kept.

During development the app asks for the server address on first start, e.g. `http://192.168.1.10:8080`.
On a new server, choose **Garage staff sign-in**: it offers **Set up the garage and owner account**
(set-up works only from the garage network). After that, the owner adds staff in **More › Staff accounts** and
sets booking hours in **More › Booking settings** (customer booking stays off until the hours are set).

| Phone | Server address |
| --- | --- |
| Real phone on the garage Wi-Fi | `http://<garage PC IP>:8080` |
| Android emulator on the same PC as the server | `http://10.0.2.2:8080` |
| Phone on USB, after `adb reverse tcp:8080 tcp:8080` | `http://localhost:8080` |

## Release build

**Build the server address into the app**, so customers never see a server screen:

```
flutter build apk --release --dart-define=SERVER_URL=https://garage.example.lk
flutter build appbundle --release --dart-define=SERVER_URL=https://garage.example.lk   (Google Play)
```

Use the Cloudflare Tunnel address from the backend's deployment guide. Without `--dart-define`, the app asks for
an address (development).

For Google Play you also need: a privacy policy URL (what the app stores: name, email, phone, vehicles, bookings),
the Data safety form, and the in-app account deletion (Account › Delete my account) which the store requires.

Signing:

1. Set the app name and version in `pubspec.yaml` (`version: 2.0.0+2`: raise the number after `+` on every release).
2. Create a signing key once and keep it safe; you need the same key for every update:
   ```
   keytool -genkey -v -keystore %USERPROFILE%\garagedesk-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias garagedesk
   ```
3. Create `android/key.properties` (never share or commit it):
   ```
   storePassword=<the password you chose>
   keyPassword=<the password you chose>
   keyAlias=garagedesk
   storeFile=C:\\Users\\<you>\\garagedesk-release.jks
   ```
4. In `android/app/build.gradle.kts`, load it and use it for release builds. Add above `android {`:
   ```kotlin
   import java.util.Properties
   import java.io.FileInputStream

   val keyProperties = Properties().apply {
       val f = rootProject.file("key.properties")
       if (f.exists()) load(FileInputStream(f))
   }
   ```
   and inside `android { ... }`:
   ```kotlin
   signingConfigs {
       create("release") {
           keyAlias = keyProperties["keyAlias"] as String
           keyPassword = keyProperties["keyPassword"] as String
           storeFile = file(keyProperties["storeFile"] as String)
           storePassword = keyProperties["storePassword"] as String
       }
   }
   buildTypes {
       release {
           signingConfig = signingConfigs.getByName("release")
       }
   }
   ```
   (replace the existing `buildTypes` block, which signs release builds with the debug key).
5. Build: `flutter build apk --release --dart-define=SERVER_URL=https://<your address>`. The file is `build/app/outputs/flutter-apk/app-release.apk`.
   Copy it to each phone and install it (allow "Install unknown apps" for the file manager once).

To publish on Google Play instead, build an app bundle with `flutter build appbundle --release`.

## Push notifications

The app gets notifications through **Firebase Cloud Messaging** (free). Until you do the steps below the app works
normally without them (`lib/firebase_options.dart` is a placeholder that turns push off).

| Who | Notified when |
|---|---|
| Customer | The garage confirms, declines or cancels a booking, or offers a new time; their vehicle is **Ready** |
| Owner | A customer asks for a booking, cancels one, or accepts a new time |

Tapping a notification opens Bookings (customer) or the booking requests (owner). If the app is open, a banner
shows instead, with **Open**.

### One-time set-up (about 15 minutes)

1. Run `setup.bat` (or `bash setup.sh`) first, so the `android` folder exists.
2. Create a Firebase project at <https://console.firebase.google.com> (Analytics not needed).
3. Install the tools once:
   ```
   npm install -g firebase-tools        (needs Node.js)
   firebase login
   dart pub global activate flutterfire_cli
   ```
4. In this folder: `flutterfire configure` → pick your project → platforms **android** (and **ios** if you build for
   iPhone). It writes `lib/firebase_options.dart` and `android/app/google-services.json`, and adds the Google services
   Gradle plugin to the Android build files.
5. `flutter pub get`, then `flutter run`. After sign-in the phone asks **Allow notifications?** → Allow.
6. On the server, add the Firebase service-account key (backend README, "6c. Push notifications").
7. Test: sign in as a customer on a phone, book a time, then confirm it in the staff web app. The phone should buzz
   within a few seconds, even with the app closed.

If `flutter pub get` reports a version conflict with the Firebase packages, run
`flutter pub add firebase_core firebase_messaging` to take the newest versions.

**iPhone:** also needs an Apple Developer account. In Xcode, add the **Push Notifications** and **Background Modes ›
Remote notifications** capabilities to Runner, and upload an APNs key under Firebase **Project settings › Cloud
Messaging**.

**Not arriving?** Check: the server's `/api/health` shows `"push": true`; the phone allowed notifications (Android
Settings › Apps › GarageDesk › Notifications); battery saver is not blocking the app; the customer signed in after
Firebase was set up (the token is sent at sign-in and on each app start).

`google-services.json` and `firebase_options.dart` hold the app's Firebase identifiers. They are not passwords (they
ship inside every app) and can be committed. The **server's** service-account key is secret and stays on the garage PC.

## Security notes

- The sign-in token is kept in the phone's encrypted storage (Android Keystore, iOS Keychain). It lasts 30 days,
  so a phone can work offline for that long. Changing a password, or the owner disabling an account, signs that
  person out on every phone at the next sync.
- Signing out removes the garage's data from the phone. If changes are still waiting, the app warns first.
- Outside the garage network the app only talks HTTPS: it refuses an `http://` address that is not a private
  network address (192.168.x.x, 10.x.x.x, 172.16–31.x.x). Plain HTTP is allowed only on the garage Wi-Fi for the
  owner; use a strong WPA2/WPA3 password there and keep customers on a separate guest network.
- Customer accounts can only reach the customer part of the API, and only their own records. Staff accounts
  cannot use the customer screens, and customer accounts cannot sign in as staff.
- Job photos are only served to signed-in staff (the app sends the token with each photo request).

## Project layout

```
lib/
  main.dart                  start-up: open SQLite, load session and data, pick the first screen
  app_state.dart             the shared Session and Store
  core/api.dart              HTTP calls (https outside the garage network), error types
  core/config.dart           SERVER_URL built into the app (--dart-define)
  customer/                  customer mode: welcome, sign-in/up, password reset, booking, bookings,
                             vehicles, history and invoices, account (online, CustomerData)
  core/session.dart          server address, sign-in, token storage
  core/push.dart             push notifications (Firebase): permission, token to the server, taps
  firebase_options.dart      Firebase settings, written by `flutterfire configure` (placeholder until then)
  core/format.dart, ids.dart money, dates, UUIDs
  data/models.dart           Job, Customer, Vehicle, Part, Invoice, ... (JSON in and out)
  data/local_db.dart         SQLite: records, outbox, meta
  data/store.dart            the local copy, every change, the sync engine
  screens/                   one file per screen
  widgets/common.dart        shared widgets and helpers
test/widget_test.dart        unit tests (flutter test)
```
