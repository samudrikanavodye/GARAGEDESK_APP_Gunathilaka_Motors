import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'config.dart';
import 'push.dart';

/// The signed-in person: a staff member or a customer.
class Me {
  Me({required this.id, required this.name, required this.email, required this.role, this.techId, this.customerId});

  factory Me.fromJson(Map<String, dynamic> j) => Me(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        email: '${j['email'] ?? ''}',
        role: '${j['role'] ?? ''}',
        techId: j['techId']?.toString(),
        customerId: j['customerId']?.toString(),
      );

  final String id;
  final String name;
  final String email;
  final String role;
  final String? techId;
  final String? customerId;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'email': email, 'role': role, 'techId': techId, 'customerId': customerId};

  bool get isCustomer => role == 'customer';

  bool get isOwner => role == 'owner';
  bool get isTechnician => role == 'technician';
  bool get isOffice => role == 'owner' || role == 'advisor';

  String get roleLabel => const {'owner': 'Owner', 'advisor': 'Service advisor', 'technician': 'Technician'}[role] ?? role;
}

/// Server address and sign-in. The token is kept in encrypted storage.
class Session extends ChangeNotifier {
  static const _storage = FlutterSecureStorage();

  bool loaded = false;
  String? server;
  String? token;
  Me? user;

  /// Set when the server rejected the token; the sign-in screen shows it.
  String? expiredMessage;

  bool get signedIn => token != null && user != null && server != null;

  Api get api => Api(server ?? '', token: token);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    server = prefs.getString('server') ?? (hasBuiltInServer ? Api.normalise(kServerUrl) : null);
    token = await _storage.read(key: 'token');
    final u = await _storage.read(key: 'user');
    user = u == null ? null : Me.fromJson(jsonDecode(u) as Map<String, dynamic>);
    loaded = true;
    notifyListeners();
  }

  Future<void> setServer(String url) async {
    server = Api.normalise(url);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server', server!);
    notifyListeners();
  }

  /// Health check of a server address: returns the reply or throws.
  static Future<Map<String, dynamic>> check(String url) async {
    final res = await Api(Api.normalise(url)).get('/health');
    return Map<String, dynamic>.from(res as Map);
  }

  Future<void> signIn(String email, String password) async {
    final res = await Api(server!).post('/auth/login', {'email': email.trim(), 'password': password});
    await _accept(res as Map);
  }

  /* ---------- customers ---------- */

  Future<void> customerSignIn(String email, String password) async {
    final res = await Api(server!).post('/customer/login', {'email': email.trim(), 'password': password});
    await _accept(res as Map);
  }

  Future<void> register({required String name, required String email, required String phone, required String password}) async {
    final res = await Api(server!).post('/customer/register',
        {'name': name.trim(), 'email': email.trim(), 'phone': phone.trim(), 'password': password});
    await _accept(res as Map);
  }

  /// Asks the server to email a reset code. Returns the message to show.
  Future<String> forgotPassword(String email) async {
    final res = await Api(server!).post('/customer/password/forgot', {'email': email.trim()});
    return '${(res as Map)['message'] ?? 'Check your email for the code.'}';
  }

  Future<void> resetPassword(String email, String code, String password) async {
    final res = await Api(server!).post('/customer/password/reset', {'email': email.trim(), 'code': code.trim(), 'password': password});
    await _accept(res as Map);
  }

  /// First-run set-up of a new server: garage profile and owner account.
  Future<void> setUp(Map<String, dynamic> body) async {
    final res = await Api(server!).post('/setup', body);
    await _accept(res as Map);
  }

  /// After a password change the server returns a new token.
  Future<void> acceptToken(Map res) => _accept(res);

  Future<void> _accept(Map res) async {
    token = res['token'] as String;
    user = Me.fromJson(Map<String, dynamic>.from(res['user'] as Map));
    expiredMessage = null;
    await _storage.write(key: 'token', value: token);
    await _storage.write(key: 'user', value: jsonEncode(user!.toJson()));
    notifyListeners();
    // New sign-in or new password: the server keeps the phone's token for the current sign-in only.
    unawaited(Push.instance.register(this));
  }

  /// The server no longer accepts the token. Data and unsent changes stay on the phone;
  /// signing in again as the same person continues where they left off.
  Future<void> expire(String message) async {
    token = null;
    expiredMessage = message;
    await _storage.delete(key: 'token');
    notifyListeners();
  }

  Future<void> signOut() async {
    // While the token still works: stop this account's notifications on this phone.
    if (token != null) await Push.instance.unregister(this);
    token = null;
    user = null;
    expiredMessage = null;
    await _storage.delete(key: 'token');
    await _storage.delete(key: 'user');
    notifyListeners();
  }

  /// Forget the server (to connect to another one). Apps built with a server address go back to it.
  Future<void> forgetServer() async {
    await signOut();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('server');
    server = hasBuiltInServer ? Api.normalise(kServerUrl) : null;
    notifyListeners();
  }
}
