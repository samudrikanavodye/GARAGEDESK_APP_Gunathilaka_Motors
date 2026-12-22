// The workshop records. Each class reads the API's JSON and writes the same
// shape back, which is also how it is stored in the phone's SQLite database.

double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
String _s(dynamic v) => v == null ? '' : '$v';
String? _sn(dynamic v) => v == null || '$v'.isEmpty ? null : '$v';
List<Map<String, dynamic>> _list(dynamic v) =>
    v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

const List<String> jobStatuses = ['Booked', 'In Progress', 'Waiting Parts', 'Quality Check', 'Ready', 'Delivered'];
const List<String> jobFlow = ['Booked', 'In Progress', 'Quality Check', 'Ready', 'Delivered'];
const List<String> fuels = ['Petrol', 'Diesel', 'Hybrid', 'Electric'];
const List<String> paymentMethods = ['Cash', 'Card', 'Bank transfer'];

class Garage {
  Garage({this.name = 'Garage', this.tagline = '', this.address = '', this.phone = '', this.email = '', this.reg = '', this.taxRate = 0, this.labourRate = 0});

  factory Garage.fromJson(Map<String, dynamic>? j) => j == null
      ? Garage()
      : Garage(
          name: _s(j['name']),
          tagline: _s(j['tagline']),
          address: _s(j['address']),
          phone: _s(j['phone']),
          email: _s(j['email']),
          reg: _s(j['reg']),
          taxRate: _d(j['taxRate']),
          labourRate: _d(j['labourRate']),
        );

  String name, tagline, address, phone, email, reg;
  double taxRate, labourRate;

  Map<String, dynamic> toJson() => {
        'name': name, 'tagline': tagline, 'address': address, 'phone': phone,
        'email': email, 'reg': reg, 'taxRate': taxRate, 'labourRate': labourRate,
      };
}

class Tech {
  Tech({required this.id, required this.name, this.role = 'Mechanic', this.phone = '', this.clockedIn = false, this.active = true});

  factory Tech.fromJson(Map<String, dynamic> j) => Tech(
        id: _s(j['id']), name: _s(j['name']), role: _s(j['role']), phone: _s(j['phone']),
        clockedIn: j['clockedIn'] == true, active: j['active'] != false,
      );

  final String id;
  String name, role, phone;
  bool clockedIn, active;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'role': role, 'phone': phone, 'clockedIn': clockedIn, 'active': active};
}

class Customer {
  Customer({required this.id, required this.name, required this.phone, this.email = '', this.address = '', this.createdAt});

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        id: _s(j['id']), name: _s(j['name']), phone: _s(j['phone']),
        email: _s(j['email']), address: _s(j['address']), createdAt: _sn(j['createdAt']),
      );

  final String id;
  String name, phone, email, address;
  String? createdAt;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'phone': phone, 'email': email, 'address': address, 'createdAt': createdAt};
}

class Vehicle {
  Vehicle({required this.id, required this.customerId, required this.reg, this.make = '', this.model = '', this.year, this.fuel = 'Petrol', this.odo = 0});

  factory Vehicle.fromJson(Map<String, dynamic> j) => Vehicle(
        id: _s(j['id']), customerId: _s(j['customerId']), reg: _s(j['reg']), make: _s(j['make']),
        model: _s(j['model']), year: j['year'] == null ? null : _i(j['year']), fuel: _s(j['fuel']), odo: _i(j['odo']),
      );

  final String id;
  String customerId, reg, make, model, fuel;
  int? year;
  int odo;

  String get title => [make, model].where((s) => s.isNotEmpty).join(' ');

  Map<String, dynamic> toJson() =>
      {'id': id, 'customerId': customerId, 'reg': reg, 'make': make, 'model': model, 'year': year, 'fuel': fuel, 'odo': odo};
}

class Part {
  Part({required this.id, required this.sku, required this.name, this.cat = 'Other', this.unit = 'pc', this.price = 0, this.cost = 0, this.stock = 0, this.reorder = 0});

  factory Part.fromJson(Map<String, dynamic> j) => Part(
        id: _s(j['id']), sku: _s(j['sku']), name: _s(j['name']), cat: _s(j['cat']), unit: _s(j['unit']),
        price: _d(j['price']), cost: _d(j['cost']), stock: _d(j['stock']), reorder: _d(j['reorder']),
      );

  final String id;
  String sku, name, cat, unit;
  double price, cost, stock, reorder;

  bool get isLow => stock <= reorder;

  Map<String, dynamic> toJson() =>
      {'id': id, 'sku': sku, 'name': name, 'cat': cat, 'unit': unit, 'price': price, 'cost': cost, 'stock': stock, 'reorder': reorder};
}

class ChecklistItem {
  ChecklistItem({this.id, required this.text, this.done = false});
  factory ChecklistItem.fromJson(Map<String, dynamic> j) => ChecklistItem(id: _sn(j['id']), text: _s(j['t']), done: j['done'] == true);
  final String? id;
  final String text;
  bool done;
  Map<String, dynamic> toJson() => {'id': id, 't': text, 'done': done};
}

class PartLine {
  PartLine({required this.id, this.partId, required this.name, required this.qty, required this.price});
  factory PartLine.fromJson(Map<String, dynamic> j) =>
      PartLine(id: _s(j['id']), partId: _sn(j['partId']), name: _s(j['name']), qty: _d(j['qty']), price: _d(j['price']));
  final String id;
  final String? partId;
  final String name;
  final double qty, price;
  double get amount => qty * price;
  Map<String, dynamic> toJson() => {'id': id, 'partId': partId, 'name': name, 'qty': qty, 'price': price};
}

class LabourLine {
  LabourLine({required this.id, required this.desc, required this.hours, required this.rate});
  factory LabourLine.fromJson(Map<String, dynamic> j) => LabourLine(id: _s(j['id']), desc: _s(j['desc']), hours: _d(j['hours']), rate: _d(j['rate']));
  final String id;
  final String desc;
  final double hours, rate;
  double get amount => hours * rate;
  Map<String, dynamic> toJson() => {'id': id, 'desc': desc, 'hours': hours, 'rate': rate};
}

class Note {
  Note({required this.id, required this.text, this.author = '', required this.at});
  factory Note.fromJson(Map<String, dynamic> j) => Note(id: _s(j['id']), text: _s(j['text']), author: _s(j['author']), at: _s(j['at']));
  final String id, text, author, at;
  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'author': author, 'at': at};
}

/// A job photo: on the server (url) or taken on this phone and not sent yet (dataUrl).
class Photo {
  Photo({required this.id, this.url, this.dataUrl});
  factory Photo.fromJson(Map<String, dynamic> j) => Photo(id: _s(j['id']), url: _sn(j['url']), dataUrl: _sn(j['dataUrl']));
  final String id;
  final String? url;
  final String? dataUrl;
  Map<String, dynamic> toJson() => {'id': id, 'url': url, 'dataUrl': dataUrl};
}

class HistoryEntry {
  HistoryEntry({required this.status, this.author = '', required this.at});
  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(status: _s(j['s']), author: _s(j['author']), at: _s(j['at']));
  final String status, author, at;
  Map<String, dynamic> toJson() => {'s': status, 'author': author, 'at': at};
}

class Job {
  Job({
    required this.id, this.no, required this.customerId, required this.vehicleId, this.techId, required this.type,
    this.status = 'Booked', required this.date, this.start = '09:00', this.hours = 1, this.odoIn = 0, this.complaint = '',
    this.signature, this.signedAt, this.invoiceId, List<ChecklistItem>? checklist, List<PartLine>? parts,
    List<LabourLine>? labour, List<Note>? notes, List<Photo>? photos, List<HistoryEntry>? history, this.updatedAt,
  })  : checklist = checklist ?? [],
        parts = parts ?? [],
        labour = labour ?? [],
        notes = notes ?? [],
        photos = photos ?? [],
        history = history ?? [];

  factory Job.fromJson(Map<String, dynamic> j) => Job(
        id: _s(j['id']),
        no: j['no'] == null ? null : _i(j['no']),
        customerId: _s(j['customerId']),
        vehicleId: _s(j['vehicleId']),
        techId: _sn(j['techId']),
        type: _s(j['type']),
        status: _s(j['status']),
        date: _s(j['date']),
        start: _s(j['start']).isEmpty ? '09:00' : _s(j['start']),
        hours: _d(j['hours']),
        odoIn: _i(j['odoIn']),
        complaint: _s(j['complaint']),
        signature: _sn(j['signature']),
        signedAt: _sn(j['signedAt']),
        invoiceId: _sn(j['invoiceId']),
        checklist: _list(j['checklist']).map(ChecklistItem.fromJson).toList(),
        parts: _list(j['parts']).map(PartLine.fromJson).toList(),
        labour: _list(j['labour']).map(LabourLine.fromJson).toList(),
        notes: _list(j['notes']).map(Note.fromJson).toList(),
        photos: _list(j['photos']).map(Photo.fromJson).toList(),
        history: _list(j['history']).map(HistoryEntry.fromJson).toList(),
        updatedAt: _sn(j['updatedAt']),
      );

  final String id;
  int? no;
  String customerId, vehicleId, type, status, date, start, complaint;
  String? techId, signature, signedAt, invoiceId, updatedAt;
  double hours;
  int odoIn;
  List<ChecklistItem> checklist;
  List<PartLine> parts;
  List<LabourLine> labour;
  List<Note> notes;
  List<Photo> photos;
  List<HistoryEntry> history;

  /// "JC-1043", or "New job" until the server has numbered it.
  String get label => no == null ? 'New job' : 'JC-$no';
  bool get isOpen => status != 'Delivered';
  double get partsTotal => parts.fold(0, (a, p) => a + p.amount);
  double get labourTotal => labour.fold(0, (a, l) => a + l.amount);
  double get total => partsTotal + labourTotal;
  int get checklistDone => checklist.where((c) => c.done).length;

  Map<String, dynamic> toJson() => {
        'id': id, 'no': no, 'customerId': customerId, 'vehicleId': vehicleId, 'techId': techId, 'type': type,
        'status': status, 'date': date, 'start': start, 'hours': hours, 'odoIn': odoIn, 'complaint': complaint,
        'signature': signature, 'signedAt': signedAt, 'invoiceId': invoiceId, 'updatedAt': updatedAt,
        'checklist': checklist.map((e) => e.toJson()).toList(),
        'parts': parts.map((e) => e.toJson()).toList(),
        'labour': labour.map((e) => e.toJson()).toList(),
        'notes': notes.map((e) => e.toJson()).toList(),
        'photos': photos.map((e) => e.toJson()).toList(),
        'history': history.map((e) => e.toJson()).toList(),
      };
}

class InvoiceItem {
  InvoiceItem({required this.desc, required this.qty, required this.price});
  factory InvoiceItem.fromJson(Map<String, dynamic> j) => InvoiceItem(desc: _s(j['desc']), qty: _d(j['qty']), price: _d(j['price']));
  final String desc;
  final double qty, price;
  double get amount => qty * price;
  Map<String, dynamic> toJson() => {'desc': desc, 'qty': qty, 'price': price};
}

class Invoice {
  Invoice({required this.id, this.no, this.jobId, required this.date, this.tax = 0, this.discount = 0, this.status = 'Unpaid', this.method, this.paidAt, List<InvoiceItem>? items})
      : items = items ?? [];

  factory Invoice.fromJson(Map<String, dynamic> j) => Invoice(
        id: _s(j['id']), no: j['no'] == null ? null : _i(j['no']), jobId: _sn(j['jobId']), date: _s(j['date']),
        tax: _d(j['tax']), discount: _d(j['discount']), status: _s(j['status']), method: _sn(j['method']),
        paidAt: _sn(j['paidAt']), items: _list(j['items']).map(InvoiceItem.fromJson).toList(),
      );

  final String id;
  int? no;
  String? jobId, method, paidAt;
  String date, status;
  double tax, discount;
  List<InvoiceItem> items;

  String get label => no == null ? 'New invoice' : 'INV-$no';
  double get subtotal => items.fold(0, (a, i) => a + i.amount);
  double get taxAmount => (subtotal - discount) * tax / 100;
  double get total => subtotal - discount + taxAmount;

  Map<String, dynamic> toJson() => {
        'id': id, 'no': no, 'jobId': jobId, 'date': date, 'tax': tax, 'discount': discount, 'status': status,
        'method': method, 'paidAt': paidAt, 'items': items.map((e) => e.toJson()).toList(),
      };
}

/// A change made on this phone that is waiting to be sent to the server.
class OutboxOp {
  OutboxOp({this.seq, required this.opId, required this.method, required this.path, this.body, required this.label, required this.createdAt, this.state = 'pending', this.error});

  int? seq;
  final String opId, method, path, label, createdAt;
  final Map<String, dynamic>? body;

  /// pending: waiting to be sent. failed: the server refused it (see error).
  String state;
  String? error;
}
