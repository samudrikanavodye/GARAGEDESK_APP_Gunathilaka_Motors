import 'package:flutter/foundation.dart';

import '../app_state.dart';
import '../core/api.dart';
import '../core/ids.dart';

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
String _s(Object? v) => v == null ? '' : '$v';

class GarageInfo {
  GarageInfo(this.j);
  final Map<String, dynamic> j;

  String get name => _s(j['name']).isEmpty ? 'GarageDesk' : _s(j['name']);
  String get tagline => _s(j['tagline']);
  String get address => _s(j['address']);
  String get phone => _s(j['phone']);
  String get email => _s(j['email']);
  bool get bookingsEnabled => j['bookingsEnabled'] == true;
  int get daysAhead => _n(j['daysAhead']).toInt();
  String get today => _s(j['today']);
  List<String> get kinds => [for (final k in (j['kinds'] as List? ?? const ['Service', 'Inspection', 'Repair'])) '$k'];
  List<String> get serviceTypes => [for (final k in (j['serviceTypes'] as List? ?? const [])) '$k'];

  /// weekday (1 = Monday) -> {open, opens, closes, day}
  List<Map<String, dynamic>> get hours => [for (final h in (j['hours'] as List? ?? const [])) Map<String, dynamic>.from(h as Map)];
  Set<String> get closedDates => {for (final c in (j['closedDates'] as List? ?? const [])) _s((c as Map)['date'])};

  bool isOpenOn(DateTime d) {
    final iso = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    if (closedDates.contains(iso)) return false;
    for (final h in hours) {
      if (_n(h['weekday']).toInt() == d.weekday) return h['open'] == true;
    }
    return false;
  }
}

class CVehicle {
  CVehicle(this.j);
  final Map<String, dynamic> j;
  String get id => _s(j['id']);
  String get reg => _s(j['reg']);
  String get make => _s(j['make']);
  String get model => _s(j['model']);
  int? get year => j['year'] == null ? null : _n(j['year']).toInt();
  String get fuel => _s(j['fuel']).isEmpty ? 'Petrol' : _s(j['fuel']);
  int get odo => _n(j['odo']).toInt();
  String get title => [make, model].where((s) => s.isNotEmpty).join(' ');
}

class Booking {
  Booking(this.j);
  final Map<String, dynamic> j;
  String get id => _s(j['id']);
  int get no => _n(j['no']).toInt();
  String get vehicleId => _s(j['vehicleId']);
  String get vehicleReg => _s(j['vehicleReg']);
  String get vehicleTitle => _s(j['vehicleTitle']);
  String get kind => _s(j['kind']);
  String get serviceType => _s(j['serviceType']);
  String get date => _s(j['date']);
  String get start => _s(j['start']);
  int get minutes => _n(j['minutes']).toInt();
  String get status => _s(j['status']);
  String get customerNote => _s(j['customerNote']);
  String get staffNote => _s(j['staffNote']);
  String get requestedDate => _s(j['requestedDate']);
  String get requestedTime => _s(j['requestedTime']);

  bool get isOpen => status == 'Requested' || status == 'Proposed' || status == 'Confirmed';
  String get sortKey => '$date $start';
}

class CJob {
  CJob(this.j);
  final Map<String, dynamic> j;
  String get id => _s(j['id']);
  int get no => _n(j['no']).toInt();
  String get vehicleId => _s(j['vehicleId']);
  String get type => _s(j['type']);
  String get status => _s(j['status']);
  String get date => _s(j['date']);
  num get estimate => _n(j['estimate']);
  String? get invoiceId => j['invoiceId']?.toString();
  List<Map<String, dynamic>> get history => [for (final h in (j['history'] as List? ?? const [])) Map<String, dynamic>.from(h as Map)];
  List<Map<String, dynamic>> get checklist => [for (final c in (j['checklist'] as List? ?? const [])) Map<String, dynamic>.from(c as Map)];
}

class CInvoice {
  CInvoice(this.j);
  final Map<String, dynamic> j;
  String get id => _s(j['id']);
  int get no => _n(j['no']).toInt();
  String get jobId => _s(j['jobId']);
  String get date => _s(j['date']);
  String get status => _s(j['status']);
  String get method => _s(j['method']);
  String get paidAt => _s(j['paidAt']);
  num get discount => _n(j['discount']);
  num get taxRate => _n(j['tax']);
  List<Map<String, dynamic>> get items => [for (final i in (j['items'] as List? ?? const [])) Map<String, dynamic>.from(i as Map)];
  num get subtotal => items.fold<num>(0, (a, i) => a + _n(i['qty']) * _n(i['price']));
  num get tax => ((subtotal - discount) * taxRate / 100 * 100).round() / 100;
  num get total => subtotal - discount + tax;
}

/// Everything the customer app shows, loaded from the server (customers work online).
class CustomerData extends ChangeNotifier {
  GarageInfo? garage;
  Map<String, dynamic> me = {};
  List<CVehicle> vehicles = [];
  List<Booking> bookings = [];
  List<CJob> jobs = [];
  List<CInvoice> invoices = [];
  bool loading = false;
  String? error;

  Api get _api => session.api;

  /// Public garage details, before sign-in.
  static Future<GarageInfo> loadGarage() async =>
      GarageInfo(Map<String, dynamic>.from(await Api(session.server!).get('/customer/garage') as Map));

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on ApiException catch (e) {
      if (e.status == 401) await session.expire(e.message);
      rethrow;
    }
  }

  Future<void> refresh() async {
    loading = true;
    notifyListeners();
    try {
      await _guard(() async {
        final r = await Future.wait([
          _api.get('/customer/garage'),
          _api.get('/customer/me'),
          _api.get('/customer/vehicles'),
          _api.get('/customer/appointments'),
          _api.get('/customer/jobs'),
          _api.get('/customer/invoices'),
        ]);
        garage = GarageInfo(Map<String, dynamic>.from(r[0] as Map));
        me = Map<String, dynamic>.from(r[1] as Map);
        vehicles = [for (final v in r[2] as List) CVehicle(Map<String, dynamic>.from(v as Map))];
        bookings = [for (final b in r[3] as List) Booking(Map<String, dynamic>.from(b as Map))]
          ..sort((a, b) => b.sortKey.compareTo(a.sortKey));
        jobs = [for (final j in r[4] as List) CJob(Map<String, dynamic>.from(j as Map))]..sort((a, b) => b.date.compareTo(a.date));
        invoices = [for (final i in r[5] as List) CInvoice(Map<String, dynamic>.from(i as Map))];
      });
      error = null;
    } catch (e) {
      error = '$e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  CVehicle? vehicle(String id) {
    for (final v in vehicles) {
      if (v.id == id) return v;
    }
    return null;
  }

  CInvoice? invoiceForJob(String jobId) {
    for (final i in invoices) {
      if (i.jobId == jobId) return i;
    }
    return null;
  }

  List<Booking> get upcoming {
    final today = garage?.today ?? '';
    return bookings.where((b) => b.isOpen && b.date.compareTo(today) >= 0).toList()..sort((a, b) => a.sortKey.compareTo(b.sortKey));
  }

  List<CJob> get inWorkshop => jobs.where((j) => j.status != 'Delivered').toList();

  /* ---------- changes ---------- */

  Future<void> saveVehicle({String? id, String? reg, required String make, required String model, int? year, required String fuel, int? odo}) async {
    await _guard(() async {
      final body = {'make': make, 'model': model, 'year': year, 'fuel': fuel, 'odo': odo};
      if (id == null) {
        await _api.send('POST', '/customer/vehicles', body: {'id': newId(), 'reg': reg, ...body}, opId: newId());
      } else {
        await _api.patch('/customer/vehicles/$id', body);
      }
    });
    await refresh();
  }

  Future<Map<String, dynamic>> availability(String date) async =>
      _guard(() async => Map<String, dynamic>.from(await _api.get('/customer/availability?date=$date') as Map));

  Future<void> book({required String vehicleId, required String kind, String? serviceType, required String date, required String start, String? note}) async {
    await _guard(() => _api.send('POST', '/customer/appointments',
        body: {'id': newId(), 'vehicleId': vehicleId, 'kind': kind, 'serviceType': serviceType, 'date': date, 'start': start, 'note': note},
        opId: newId()));
    await refresh();
  }

  Future<void> cancel(String id) async {
    await _guard(() => _api.post('/customer/appointments/$id/cancel'));
    await refresh();
  }

  Future<void> accept(String id) async {
    await _guard(() => _api.post('/customer/appointments/$id/accept'));
    await refresh();
  }

  Future<void> updateProfile({required String name, required String phone, required String address}) async {
    await _guard(() => _api.patch('/customer/me', {'name': name, 'phone': phone, 'address': address}));
    await refresh();
  }

  Future<void> changePassword(String current, String password) async {
    final res = await _guard(() => _api.post('/customer/me/password', {'current': current, 'password': password}));
    await session.acceptToken(res as Map);
  }

  Future<void> deleteAccount(String password) async {
    await _guard(() => _api.post('/customer/me/delete', {'password': password}));
    clear();
    await session.signOut();
  }

  void clear() {
    garage = null;
    me = {};
    vehicles = [];
    bookings = [];
    jobs = [];
    invoices = [];
    error = null;
    notifyListeners();
  }
}

final CustomerData customerData = CustomerData();
