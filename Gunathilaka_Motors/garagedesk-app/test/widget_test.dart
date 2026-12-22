// Run with: flutter test
import 'package:flutter_test/flutter_test.dart';
import 'package:garagedesk/core/api.dart';
import 'package:garagedesk/core/format.dart';
import 'package:garagedesk/core/ids.dart';
import 'package:garagedesk/data/models.dart';

void main() {
  test('money and quantities', () {
    expect(money(1234567.4), 'Rs 1,234,567');
    expect(money2(18100), '18,100.00');
    expect(money2(2.5), '2.50');
    expect(qty(2.0), '2');
    expect(qty(1.5), '1.5');
  });

  test('dates and times', () {
    expect(niceDate('2026-12-03'), '3 Dec 2026');
    expect(endTime('08:30', 2.5), '11:00');
    expect(addDaysIso('2026-12-31', 1), '2027-01-01');
  });

  test('server address is tidied', () {
    expect(Api.normalise('192.168.1.10:8080'), 'http://192.168.1.10:8080');
    expect(Api.normalise('http://192.168.1.10:8080/api/'), 'http://192.168.1.10:8080');
    // Internet addresses default to https
    expect(Api.normalise('garage.example.lk'), 'https://garage.example.lk');
    expect(Api.normalise('https://garage.example.lk/'), 'https://garage.example.lk');
  });

  test('only garage-network addresses may use plain http', () {
    expect(Api.isLocalHost('192.168.1.20'), isTrue);
    expect(Api.isLocalHost('10.0.0.5'), isTrue);
    expect(Api.isLocalHost('172.20.1.1'), isTrue);
    expect(Api.isLocalHost('172.40.1.1'), isFalse);
    expect(Api.isLocalHost('garage.example.lk'), isFalse);
    expect(Api.isLocalHost('8.8.8.8'), isFalse);
  });

  test('ids are random version-4 UUIDs', () {
    final a = newId();
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(a), isTrue);
    expect(newId() == a, isFalse);
  });

  test('a job survives the trip to the local database and back', () {
    final job = Job(
      id: newId(),
      customerId: 'c1',
      vehicleId: 'v1',
      type: 'Oil Change',
      date: '2026-12-03',
      checklist: [ChecklistItem(text: 'Drain oil', done: true)],
      parts: [PartLine(id: 'l1', partId: 'p1', name: 'Oil filter', qty: 2, price: 2400)],
      labour: [LabourLine(id: 'b1', desc: 'Oil change', hours: 1, rate: 2500)],
    );
    final copy = Job.fromJson(job.toJson());
    expect(copy.total, 7300);
    expect(copy.checklistDone, 1);
    expect(copy.label, 'New job');
  });

  test('invoice totals with discount and VAT', () {
    final inv = Invoice(id: 'i1', date: '2026-12-03', tax: 18, discount: 300, items: [
      InvoiceItem(desc: 'Oil filter', qty: 2, price: 2400),
      InvoiceItem(desc: 'Labour', qty: 1, price: 2500),
    ]);
    expect(inv.subtotal, 7300);
    expect(inv.total, closeTo((7300 - 300) * 1.18, 0.001));
  });
}
