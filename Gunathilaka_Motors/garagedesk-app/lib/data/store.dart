import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/ids.dart';
import '../core/session.dart';
import 'local_db.dart';
import 'models.dart';

/// A change the phone can't make, e.g. not enough stock.
class StoreException implements Exception {
  StoreException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The phone's working copy of the garage.
///
/// How offline work happens:
/// 1. Every change is applied to the local copy straight away (so the screen updates even with no
///    connection), saved in SQLite, and added to the outbox.
/// 2. Sync sends the outbox to the server in order, each change with its own id (Idempotency-Key), so a
///    change sent twice is applied once. A change the server refuses is marked failed and shown on the
///    Sync screen; the rest carry on.
/// 3. When the outbox is empty, the phone downloads a fresh copy (/api/sync), which replaces its local one.
/// Sync runs every 30 seconds, after each change, and when the app comes back to the foreground.
class Store extends ChangeNotifier {
  Store(this.db, this.session);

  final LocalDb db;
  final Session session;

  Garage garage = Garage();
  List<Tech> techs = [];
  List<Customer> customers = [];
  List<Vehicle> vehicles = [];
  List<Part> parts = [];
  List<Job> jobs = [];
  List<Invoice> invoices = [];
  Map<String, List<String>> services = {};
  int syncDays = 120;

  List<OutboxOp> outbox = [];
  DateTime? lastSync;
  bool syncing = false;
  bool online = true;
  String? lastError;
  bool get hasData => lastSync != null;

  Timer? _timer;
  Timer? _soon;

  int get pendingCount => outbox.where((o) => o.state == 'pending').length;
  List<OutboxOp> get failedOps => outbox.where((o) => o.state == 'failed').toList();

  /* ===================== lookups ===================== */

  Customer? customer(String? id) => _find(customers, id, (c) => c.id);
  Vehicle? vehicle(String? id) => _find(vehicles, id, (v) => v.id);
  Tech? tech(String? id) => _find(techs, id, (t) => t.id);
  Part? part(String? id) => _find(parts, id, (p) => p.id);
  Job? job(String? id) => _find(jobs, id, (j) => j.id);
  Invoice? invoice(String? id) => _find(invoices, id, (i) => i.id);

  static T? _find<T>(List<T> list, String? id, String Function(T) key) {
    if (id == null) return null;
    for (final x in list) {
      if (key(x) == id) return x;
    }
    return null;
  }

  List<Vehicle> vehiclesOf(String customerId) => vehicles.where((v) => v.customerId == customerId).toList();

  /* ===================== start-up ===================== */

  Future<void> load() async {
    final all = await db.loadAll();
    List<Map<String, dynamic>> k(String kind) => all[kind] ?? const [];
    garage = Garage.fromJson(k('garage').isEmpty ? null : k('garage').first);
    techs = k('tech').map(Tech.fromJson).toList();
    customers = k('customer').map(Customer.fromJson).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    vehicles = k('vehicle').map(Vehicle.fromJson).toList();
    parts = k('part').map(Part.fromJson).toList();
    jobs = k('job').map(Job.fromJson).toList();
    invoices = k('invoice').map(Invoice.fromJson).toList();
    final svc = await db.getMeta('services');
    services = svc == null ? {} : _servicesFrom(jsonDecode(svc));
    final ls = await db.getMeta('lastSync');
    lastSync = ls == null ? null : DateTime.tryParse(ls);
    outbox = await db.outbox();
    notifyListeners();
  }

  /// Called after sign-in. A different person on this phone starts with an empty copy.
  Future<void> signedInAs(String userId) async {
    final previous = await db.getMeta('userId');
    if (previous != null && previous != userId) {
      await db.clear();
      await load();
    }
    await db.setMeta('userId', userId);
    start();
  }

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => sync());
    scheduleSync(const Duration(milliseconds: 200));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _soon?.cancel();
  }

  void scheduleSync([Duration delay = const Duration(milliseconds: 700)]) {
    _soon?.cancel();
    _soon = Timer(delay, () => sync());
  }

  /// Sign out: stop syncing and remove this garage's data from the phone.
  Future<void> wipe() async {
    stop();
    await db.clear();
    garage = Garage();
    techs = [];
    customers = [];
    vehicles = [];
    parts = [];
    jobs = [];
    invoices = [];
    services = {};
    outbox = [];
    lastSync = null;
    notifyListeners();
  }

  /* ===================== sync ===================== */

  Future<void> sync() async {
    if (syncing || !session.signedIn) return;
    syncing = true;
    notifyListeners();
    var clean = false;
    try {
      final allSent = await _push();
      if (allSent) await _pull();
      online = true;
      lastError = null;
      clean = true;
    } on OfflineException catch (e) {
      online = false;
      lastError = e.message;
    } on ApiException catch (e) {
      lastError = e.message;
      if (e.status == 401) {
        stop();
        await session.expire(e.message);
      }
    } catch (e) {
      lastError = '$e';
    } finally {
      syncing = false;
      notifyListeners();
    }
    // Changes made while this sync was running go out straight away. After an error the
    // 30-second timer retries, so a server problem is not hammered with requests.
    if (clean && session.signedIn && pendingCount > 0) scheduleSync(const Duration(seconds: 1));
  }

  /// Sends waiting changes in order. Returns true when nothing is left waiting.
  Future<bool> _push() async {
    final api = session.api;
    for (final op in List<OutboxOp>.of(outbox)) {
      if (op.state != 'pending') continue;
      try {
        final res = await api.send(op.method, op.path, body: op.body, opId: op.opId);
        await _applyResponse(res);
        await db.deleteOp(op.seq!);
        outbox.remove(op);
      } on ApiException catch (e) {
        if (!e.isRejection) rethrow; // signed out, busy or server error: keep it and try later
        op.state = 'failed';
        op.error = e.message;
        await db.updateOp(op);
      }
      notifyListeners();
    }
    return pendingCount == 0;
  }

  /// Downloads a fresh copy and replaces the local one.
  Future<void> _pull() async {
    final data = await session.api.get('/sync') as Map;
    if (pendingCount > 0) return; // a change was made meanwhile: send it first, pull next time
    garage = Garage.fromJson(data['garage'] == null ? null : Map<String, dynamic>.from(data['garage'] as Map));
    techs = _maps(data['techs']).map(Tech.fromJson).toList();
    customers = _maps(data['customers']).map(Customer.fromJson).toList();
    vehicles = _maps(data['vehicles']).map(Vehicle.fromJson).toList();
    parts = _maps(data['parts']).map(Part.fromJson).toList();
    jobs = _maps(data['jobs']).map(Job.fromJson).toList();
    invoices = _maps(data['invoices']).map(Invoice.fromJson).toList();
    services = _servicesFrom(data['services']);
    syncDays = (data['syncDays'] as num?)?.toInt() ?? 120;
    lastSync = DateTime.now();
    await db.replaceAll({
      'garage': [{...garage.toJson(), 'id': 'garage'}],
      'tech': techs.map((e) => e.toJson()).toList(),
      'customer': customers.map((e) => e.toJson()).toList(),
      'vehicle': vehicles.map((e) => e.toJson()).toList(),
      'part': parts.map((e) => e.toJson()).toList(),
      'job': jobs.map((e) => e.toJson()).toList(),
      'invoice': invoices.map((e) => e.toJson()).toList(),
    });
    await db.setMeta('services', jsonEncode(services));
    await db.setMeta('lastSync', lastSync!.toIso8601String());
  }

  static List<Map<String, dynamic>> _maps(dynamic v) =>
      v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

  static Map<String, List<String>> _servicesFrom(dynamic v) {
    final out = <String, List<String>>{};
    if (v is Map) {
      v.forEach((k, items) => out['$k'] = items is List ? items.map((e) => '$e').toList() : <String>[]);
    }
    return out;
  }

  /// Puts the records a server reply carries into the local copy.
  Future<void> _applyResponse(dynamic res) async {
    if (res is! Map) return;
    Map<String, dynamic>? m(String key) => res[key] is Map ? Map<String, dynamic>.from(res[key] as Map) : null;
    if (m('job') != null) await _saveJob(Job.fromJson(m('job')!), notify: false);
    if (m('part') != null) await _savePart(Part.fromJson(m('part')!), notify: false);
    if (res['parts'] is List) {
      for (final p in _maps(res['parts'])) {
        await _savePart(Part.fromJson(p), notify: false);
      }
    }
    if (m('vehicle') != null) await _saveVehicle(Vehicle.fromJson(m('vehicle')!), notify: false);
    if (m('customer') != null) await _saveCustomer(Customer.fromJson(m('customer')!), notify: false);
    if (m('invoice') != null) await _saveInvoice(Invoice.fromJson(m('invoice')!), notify: false);
    if (m('tech') != null) await _saveTech(Tech.fromJson(m('tech')!), notify: false);
    if (m('garage') != null) {
      garage = Garage.fromJson(m('garage'));
      await db.put('garage', 'garage', {...garage.toJson(), 'id': 'garage'});
    }
  }

  /* ===================== local saves ===================== */

  static void _upsert<T>(List<T> list, T item, String Function(T) key) {
    final i = list.indexWhere((x) => key(x) == key(item));
    if (i >= 0) {
      list[i] = item;
    } else {
      list.add(item);
    }
  }

  Future<void> _saveJob(Job j, {bool notify = true}) async {
    _upsert(jobs, j, (x) => x.id);
    await db.put('job', j.id, j.toJson());
    if (notify) notifyListeners();
  }

  Future<void> _savePart(Part p, {bool notify = true}) async {
    _upsert(parts, p, (x) => x.id);
    await db.put('part', p.id, p.toJson());
    if (notify) notifyListeners();
  }

  Future<void> _saveVehicle(Vehicle v, {bool notify = true}) async {
    _upsert(vehicles, v, (x) => x.id);
    await db.put('vehicle', v.id, v.toJson());
    if (notify) notifyListeners();
  }

  Future<void> _saveCustomer(Customer c, {bool notify = true}) async {
    _upsert(customers, c, (x) => x.id);
    await db.put('customer', c.id, c.toJson());
    if (notify) notifyListeners();
  }

  Future<void> _saveInvoice(Invoice i, {bool notify = true}) async {
    _upsert(invoices, i, (x) => x.id);
    await db.put('invoice', i.id, i.toJson());
    if (notify) notifyListeners();
  }

  Future<void> _saveTech(Tech t, {bool notify = true}) async {
    _upsert(techs, t, (x) => x.id);
    await db.put('tech', t.id, t.toJson());
    if (notify) notifyListeners();
  }

  /// Adds a change to the outbox and starts sending it.
  Future<void> _queue(String method, String path, Map<String, dynamic>? body, String label) async {
    final op = OutboxOp(opId: newId(), method: method, path: path, body: body, label: label, createdAt: nowStamp());
    op.seq = await db.addOp(op);
    outbox.add(op);
    notifyListeners();
    scheduleSync();
  }

  String get _me => session.user?.name ?? '';
  bool get _office => session.user?.isOffice ?? false;

  /* ===================== changes that work offline ===================== */

  /// Book a job. Pass an existing customer and vehicle, or new ones (they are created too).
  Future<Job> bookJob({
    Customer? newCustomer,
    String? customerId,
    Vehicle? newVehicle,
    String? vehicleId,
    required String type,
    String? techId,
    required String date,
    required String start,
    required double hours,
    required int odoIn,
    required String complaint,
  }) async {
    final cid = newCustomer?.id ?? customerId!;
    if (newCustomer != null) await _saveCustomer(newCustomer, notify: false);
    final vid = newVehicle?.id ?? vehicleId!;
    if (newVehicle != null) await _saveVehicle(newVehicle, notify: false);
    final v = vehicle(vid);
    if (v != null && odoIn > v.odo) {
      v.odo = odoIn;
      await _saveVehicle(v, notify: false);
    }
    final job = Job(
      id: newId(), customerId: cid, vehicleId: vid, techId: techId, type: type, date: date, start: start,
      hours: hours, odoIn: odoIn, complaint: complaint,
      checklist: (services[type] ?? const <String>[]).map((t) => ChecklistItem(text: t)).toList(),
      history: [HistoryEntry(status: 'Booked', author: _me, at: nowStamp())],
    );
    await _saveJob(job);
    await _queue('POST', '/jobs', {
      'id': job.id,
      if (newCustomer != null)
        'newCustomer': {'id': newCustomer.id, 'name': newCustomer.name, 'phone': newCustomer.phone, 'email': newCustomer.email, 'address': newCustomer.address}
      else
        'customerId': cid,
      if (newVehicle != null)
        'newVehicle': {'id': newVehicle.id, 'reg': newVehicle.reg, 'make': newVehicle.make, 'model': newVehicle.model, 'year': newVehicle.year, 'fuel': newVehicle.fuel}
      else
        'vehicleId': vid,
      'type': type, 'techId': techId, 'date': date, 'start': start, 'hours': hours, 'odoIn': odoIn, 'complaint': complaint,
    }, 'Book $type for ${newVehicle?.reg ?? v?.reg ?? 'vehicle'}');
    return job;
  }

  Future<void> editJob(Job j, {required String type, String? techId, required String date, required String start, required double hours, required int odoIn, required String complaint}) async {
    final typeChanged = type != j.type;
    j
      ..type = type
      ..techId = techId
      ..date = date
      ..start = start
      ..hours = hours
      ..odoIn = odoIn
      ..complaint = complaint;
    if (typeChanged && j.checkListUntouched) {
      j.checklist = (services[type] ?? const <String>[]).map((t) => ChecklistItem(text: t)).toList();
    }
    await _saveJob(j);
    await _queue('PATCH', '/jobs/${j.id}',
        {'type': type, 'techId': techId, 'date': date, 'start': start, 'hours': hours, 'odoIn': odoIn, 'complaint': complaint},
        'Edit ${j.label}');
  }

  Future<void> setStatus(Job j, String status) async {
    if (status == 'Delivered' && !_office) throw StoreException('Only the office can hand over a vehicle');
    j.status = status;
    j.history.add(HistoryEntry(status: status, author: _me, at: nowStamp()));
    if (status == 'Delivered') {
      final v = vehicle(j.vehicleId);
      if (v != null && j.odoIn > v.odo) {
        v.odo = j.odoIn;
        await _saveVehicle(v, notify: false);
      }
    }
    await _saveJob(j);
    await _queue('POST', '/jobs/${j.id}/status', {'status': status}, '${j.label}: $status');
  }

  Future<void> toggleChecklist(Job j, int index, bool done) async {
    j.checklist[index].done = done;
    await _saveJob(j);
    // The position is the same on the phone and on the server, even for a job booked offline.
    await _queue('PATCH', '/jobs/${j.id}/checklist/$index', {'done': done}, '${j.label}: checklist');
  }

  void _checkUnlocked(Job j) {
    if (j.invoiceId != null && invoice(j.invoiceId)?.status != 'Void') {
      throw StoreException('This job is invoiced. Void the invoice to change parts or labour.');
    }
  }

  Future<void> addPart(Job j, Part p, double quantity, {double? price}) async {
    _checkUnlocked(j);
    if (p.stock < quantity) throw StoreException('Only ${qty(p.stock)} ${p.unit} of ${p.name} in stock');
    final usePrice = _office && price != null ? price : p.price;
    final line = PartLine(id: newId(), partId: p.id, name: p.name, qty: quantity, price: usePrice);
    j.parts.add(line);
    p.stock -= quantity;
    await _savePart(p, notify: false);
    await _saveJob(j);
    await _queue('POST', '/jobs/${j.id}/parts', {'id': line.id, 'partId': p.id, 'qty': quantity, if (_office && price != null) 'price': price},
        '${j.label}: add ${p.name}');
  }

  Future<void> removePart(Job j, PartLine line) async {
    _checkUnlocked(j);
    j.parts.removeWhere((l) => l.id == line.id);
    final p = part(line.partId);
    if (p != null) {
      p.stock += line.qty;
      await _savePart(p, notify: false);
    }
    await _saveJob(j);
    await _queue('DELETE', '/jobs/${j.id}/parts/${line.id}', null, '${j.label}: remove ${line.name}');
  }

  Future<void> addLabour(Job j, String desc, double hours, {double? rate}) async {
    _checkUnlocked(j);
    final useRate = _office && rate != null ? rate : garage.labourRate;
    final line = LabourLine(id: newId(), desc: desc, hours: hours, rate: useRate);
    j.labour.add(line);
    await _saveJob(j);
    await _queue('POST', '/jobs/${j.id}/labour', {'id': line.id, 'desc': desc, 'hours': hours, if (_office && rate != null) 'rate': rate},
        '${j.label}: labour');
  }

  Future<void> removeLabour(Job j, LabourLine line) async {
    _checkUnlocked(j);
    j.labour.removeWhere((l) => l.id == line.id);
    await _saveJob(j);
    await _queue('DELETE', '/jobs/${j.id}/labour/${line.id}', null, '${j.label}: remove labour');
  }

  Future<void> addNote(Job j, String text) async {
    final note = Note(id: newId(), text: text, author: _me, at: nowStamp());
    j.notes.add(note);
    await _saveJob(j);
    await _queue('POST', '/jobs/${j.id}/notes', {'id': note.id, 'text': text}, '${j.label}: note');
  }

  /// [dataUrl] = "data:image/jpeg;base64,...". Kept on the phone until sent.
  Future<void> addPhoto(Job j, String dataUrl) async {
    final photo = Photo(id: newId(), dataUrl: dataUrl);
    j.photos.add(photo);
    await _saveJob(j);
    await _queue('POST', '/jobs/${j.id}/photos', {'id': photo.id, 'dataUrl': dataUrl}, '${j.label}: photo');
  }

  Future<void> removePhoto(Job j, Photo photo) async {
    j.photos.removeWhere((p) => p.id == photo.id);
    await _saveJob(j);
    await _queue('DELETE', '/jobs/${j.id}/photos/${photo.id}', null, '${j.label}: remove photo');
  }

  Future<void> setSignature(Job j, String? dataUrl) async {
    j.signature = dataUrl;
    j.signedAt = dataUrl == null ? null : nowStamp();
    if (dataUrl != null) j.notes.add(Note(id: newId(), text: 'Customer signed off.', author: _me, at: nowStamp()));
    await _saveJob(j);
    await _queue('PUT', '/jobs/${j.id}/signature', {'dataUrl': dataUrl}, '${j.label}: signature');
  }

  Future<Invoice> createInvoice(Job j, double discount) async {
    if (!_office) throw StoreException('Only the office can create invoices');
    _checkUnlocked(j);
    if (j.parts.isEmpty && j.labour.isEmpty) throw StoreException('Add parts or labour before creating an invoice');
    if (discount < 0 || discount > j.total) throw StoreException('Discount must be between 0 and the subtotal');
    final inv = Invoice(
      id: newId(), jobId: j.id, date: todayIso(), tax: garage.taxRate, discount: discount,
      items: [
        ...j.parts.map((p) => InvoiceItem(desc: p.name, qty: p.qty, price: p.price)),
        ...j.labour.map((l) => InvoiceItem(desc: 'Labour: ${l.desc}', qty: l.hours, price: l.rate)),
      ],
    );
    await _saveInvoice(inv, notify: false);
    j.invoiceId = inv.id;
    await _saveJob(j);
    await _queue('POST', '/jobs/${j.id}/invoice', {'id': inv.id, 'discount': discount}, 'Invoice for ${j.label}');
    return inv;
  }

  Future<void> payInvoice(Invoice inv, String method) async {
    if (!_office) throw StoreException('Only the office can record payments');
    inv
      ..status = 'Paid'
      ..method = method
      ..paidAt = todayIso();
    await _saveInvoice(inv);
    await _queue('POST', '/invoices/${inv.id}/pay', {'method': method}, '${inv.label}: paid by $method');
  }

  Future<Customer> saveCustomer({Customer? existing, required String name, required String phone, String email = '', String address = ''}) async {
    if (existing == null) {
      final c = Customer(id: newId(), name: name, phone: phone, email: email, address: address, createdAt: nowStamp());
      await _saveCustomer(c);
      await _queue('POST', '/customers', {'id': c.id, 'name': name, 'phone': phone, 'email': email, 'address': address}, 'New customer $name');
      return c;
    }
    existing
      ..name = name
      ..phone = phone
      ..email = email
      ..address = address;
    await _saveCustomer(existing);
    await _queue('PATCH', '/customers/${existing.id}', {'name': name, 'phone': phone, 'email': email, 'address': address}, 'Edit customer $name');
    return existing;
  }

  Future<Vehicle> addVehicle(String customerId, {required String reg, String make = '', String model = '', int? year, String fuel = 'Petrol', int odo = 0}) async {
    final r = reg.trim().toUpperCase();
    if (vehicles.any((v) => v.reg == r)) throw StoreException('A vehicle with this registration number already exists');
    final v = Vehicle(id: newId(), customerId: customerId, reg: r, make: make, model: model, year: year, fuel: fuel, odo: odo);
    await _saveVehicle(v);
    await _queue('POST', '/vehicles', {...v.toJson()}, 'New vehicle $r');
    return v;
  }

  Future<void> clock(Tech t) async {
    final me = session.user;
    if (me != null && me.isTechnician && me.techId != t.id) throw StoreException('You can only clock yourself in or out');
    t.clockedIn = !t.clockedIn;
    await _saveTech(t);
    await _queue('POST', '/technicians/${t.id}/clock', null, '${t.name}: clock ${t.clockedIn ? 'in' : 'out'}');
  }

  Future<void> adjustStock(Part p, double change, String reason) async {
    if (!_office) throw StoreException('Only the office can change stock');
    if (p.stock + change < 0) throw StoreException('Only ${qty(p.stock)} in stock');
    p.stock += change;
    await _savePart(p);
    await _queue('POST', '/parts/${p.id}/adjust', {'change': change, 'reason': reason}, '${p.name}: stock ${change > 0 ? '+' : ''}${qty(change)}');
  }

  Future<Part> savePart({Part? existing, required String sku, required String name, required String cat, required String unit,
      required double price, required double cost, required double reorder, double openingStock = 0}) async {
    if (!_office) throw StoreException('Only the office can change parts');
    final s = sku.trim().toUpperCase();
    if (parts.any((p) => p.sku == s && p.id != existing?.id)) throw StoreException('A part with this SKU already exists');
    if (existing == null) {
      final p = Part(id: newId(), sku: s, name: name, cat: cat, unit: unit, price: price, cost: cost, stock: openingStock, reorder: reorder);
      await _savePart(p);
      await _queue('POST', '/parts', {...p.toJson()}, 'New part $name');
      return p;
    }
    existing
      ..sku = s
      ..name = name
      ..cat = cat
      ..unit = unit
      ..price = price
      ..cost = cost
      ..reorder = reorder;
    await _savePart(existing);
    await _queue('PATCH', '/parts/${existing.id}',
        {'sku': s, 'name': name, 'cat': cat, 'unit': unit, 'price': price, 'cost': cost, 'reorder': reorder}, 'Edit part $name');
    return existing;
  }

  /* ===================== changes that need the server ===================== */
  // These are rare office tasks whose result must be checked by the server first.

  Future<void> _online(Future<dynamic> Function(Api api) call) async {
    if (pendingCount > 0) await sync();
    final res = await call(session.api);
    await _applyResponse(res);
    notifyListeners();
  }

  Future<void> deleteJob(Job j) => _online((api) async {
        final res = await api.delete('/jobs/${j.id}');
        jobs.removeWhere((x) => x.id == j.id);
        await db.remove('job', j.id);
        return res;
      });

  Future<void> voidInvoice(Invoice inv) => _online((api) => api.post('/invoices/${inv.id}/void'));

  Future<void> saveGarage(Map<String, dynamic> fields) => _online((api) => api.patch('/settings', fields));

  Future<void> addTechnician(String name, String role, String phone) =>
      _online((api) => api.post('/technicians', {'name': name, 'role': role, 'phone': phone}));

  Future<void> deletePart(Part p) => _online((api) async {
        final res = await api.delete('/parts/${p.id}');
        parts.removeWhere((x) => x.id == p.id);
        await db.remove('part', p.id);
        return res;
      });

  /* ===================== the Sync screen ===================== */

  Future<void> retry(OutboxOp op) async {
    op
      ..state = 'pending'
      ..error = null;
    await db.updateOp(op);
    notifyListeners();
    await sync();
  }

  /// Drops a refused change. The next sync restores the server's version of the record.
  Future<void> discard(OutboxOp op) async {
    if (op.seq != null) await db.deleteOp(op.seq!);
    outbox.remove(op);
    notifyListeners();
    await sync();
  }
}

extension on Job {
  bool get checkListUntouched => checklist.every((c) => !c.done);
}
