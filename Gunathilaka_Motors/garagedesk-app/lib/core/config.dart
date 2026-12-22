/// Build-time settings, passed with --dart-define when building the app:
///
///   flutter build apk --release --dart-define=SERVER_URL=https://garage.example.lk
///
/// With SERVER_URL set, the app goes straight to the garage's server: customers never see a
/// "server address" screen. Without it (development), the app asks for the address first.
const String kServerUrl = String.fromEnvironment('SERVER_URL');

bool get hasBuiltInServer => kServerUrl.isNotEmpty;
