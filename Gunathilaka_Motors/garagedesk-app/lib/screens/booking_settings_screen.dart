import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/api.dart';
import '../core/format.dart';
import '../widgets/common.dart';

/// The owner sets when customers can book: opening hours, bays, slot length, notice, days ahead, holidays.
class BookingSettingsScreen extends StatefulWidget {
  const BookingSettingsScreen({super.key});

  @override
  State<BookingSettingsScreen> createState() => _BookingSettingsScreenState();
}

class _Day {
  _Day(this.weekday, this.name, this.open, this.opens, this.closes);
  final int weekday;
  final String name;
  bool open;
  String opens;
  String closes;
}

class _BookingSettingsScreenState extends State<BookingSettingsScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  bool _enabled = false;
  int _bays = 1;
  int _slot = 60;
  int _lead = 2;
  int _ahead = 30;
  int _maxOpen = 3;
  List<_Day> _days = [];
  List<Map<String, dynamic>> _closed = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _int(Object? v, int d) => v is num ? v.toInt() : int.tryParse('$v') ?? d;

  void _apply(Map s) {
    _enabled = s['enabled'] == true;
    _bays = _int(s['bays'], 1);
    _slot = _int(s['slotMinutes'], 60);
    _lead = _int(s['leadHours'], 2);
    _ahead = _int(s['daysAhead'], 30);
    _maxOpen = _int(s['maxOpenRequests'], 3);
    _days = [
      for (final h in (s['hours'] as List? ?? const []))
        _Day(_int((h as Map)['weekday'], 1), '${h['day']}', h['open'] == true, '${h['opens']}', '${h['closes']}'),
    ];
    _closed = [for (final c in (s['closedDates'] as List? ?? const [])) Map<String, dynamic>.from(c as Map)];
  }

  Future<void> _load() async {
    try {
      final s = await session.api.get('/booking-settings') as Map;
      if (!mounted) return;
      setState(() {
        _apply(s);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.status == 401) await session.expire(e.message);
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await attempt(context, () async {
      final s = await session.api.put('/booking-settings', {
        'enabled': _enabled,
        'bays': _bays,
        'slotMinutes': _slot,
        'leadHours': _lead,
        'daysAhead': _ahead,
        'maxOpenRequests': _maxOpen,
        'hours': [for (final d in _days) {'weekday': d.weekday, 'open': d.open, 'opens': d.opens, 'closes': d.closes}],
      }) as Map;
      setState(() => _apply(s));
    }, done: 'Booking settings saved');
    if (mounted) setState(() => _busy = false);
  }

  Future<String?> _pickTime(String current) async {
    final p = current.split(':');
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
    return t == null ? null : '${pad2(t.hour)}:${pad2(t.minute)}';
  }

  Future<void> _addClosed() async {
    final today = DateTime.parse(todayIso());
    final d = await showDatePicker(context: context, initialDate: today, firstDate: today, lastDate: today.add(const Duration(days: 365)));
    if (d == null || !mounted) return;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Closed on ${niceDate(isoDate(d))}'),
        content: TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason (shown to customers)', hintText: 'Poya day')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await attempt(context, () async {
      final s = await session.api.post('/closed-dates', {'date': isoDate(d), 'reason': reason.text.trim()}) as Map;
      setState(() => _apply(s));
    });
  }

  Future<void> _removeClosed(String date) async {
    await attempt(context, () async {
      final s = await session.api.delete('/closed-dates/$date') as Map;
      setState(() => _apply(s));
    });
  }

  Widget _number(String label, int value, int min, int max, ValueChanged<int> set, {int step = 1, String unit = ''}) {
    return ListTile(
      title: Text(label),
      subtitle: unit.isEmpty ? null : Text(unit),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: value - step < min ? null : () => setState(() => set(value - step))),
        SizedBox(width: 40, child: Text('$value', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: value + step > max ? null : () => setState(() => set(value + step))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = session.user?.isOwner == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Booking settings')),
      bottomNavigationBar: _loading || !isOwner
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving...' : 'Save')),
              ),
            ),
      body: _error != null
          ? EmptyNote('Booking settings need a connection to the server.\n$_error')
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(children: [
                  SwitchListTile(
                    title: const Text('Customers can book in the app'),
                    subtitle: const Text('Turn off to stop new requests (for example when fully booked)'),
                    value: _enabled,
                    onChanged: isOwner ? (v) => setState(() => _enabled = v) : null,
                  ),
                  const Divider(),
                  _number('Service bays', _bays, 1, 50, (v) => _bays = v, unit: 'Vehicles that can be worked on at the same time'),
                  ListTile(
                    title: const Text('Slot length'),
                    subtitle: const Text('Booking times are offered at this step'),
                    trailing: DropdownButton<int>(
                      value: _slot,
                      items: [for (final m in const [15, 30, 45, 60, 90, 120, 180, 240]) DropdownMenuItem(value: m, child: Text('$m min'))],
                      onChanged: isOwner ? (v) => setState(() => _slot = v ?? 60) : null,
                    ),
                  ),
                  _number('Notice needed', _lead, 0, 168, (v) => _lead = v, unit: 'Hours between booking and the visit'),
                  _number('Book ahead', _ahead, 1, 180, (v) => _ahead = v, unit: 'Days into the future customers can book'),
                  _number('Open requests per customer', _maxOpen, 1, 20, (v) => _maxOpen = v, unit: 'Stops one person filling the diary'),
                  const Divider(),
                  Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Text('Opening hours', style: Theme.of(context).textTheme.titleSmall)),
                  for (final d in _days)
                    ListTile(
                      leading: Switch(value: d.open, onChanged: isOwner ? (v) => setState(() => d.open = v) : null),
                      title: Text(d.name),
                      subtitle: d.open ? null : const Text('Closed'),
                      trailing: !d.open
                          ? null
                          : Row(mainAxisSize: MainAxisSize.min, children: [
                              TextButton(
                                onPressed: !isOwner ? null : () async {
                                  final t = await _pickTime(d.opens);
                                  if (t != null) setState(() => d.opens = t);
                                },
                                child: Text(d.opens),
                              ),
                              const Text('–'),
                              TextButton(
                                onPressed: !isOwner ? null : () async {
                                  final t = await _pickTime(d.closes);
                                  if (t != null) setState(() => d.closes = t);
                                },
                                child: Text(d.closes),
                              ),
                            ]),
                    ),
                  const Divider(),
                  ListTile(
                    title: Text('Closed days', style: Theme.of(context).textTheme.titleSmall),
                    subtitle: const Text('Holidays and days off: no bookings'),
                    trailing: isOwner ? IconButton(icon: const Icon(Icons.add), onPressed: _addClosed) : null,
                  ),
                  for (final c in _closed)
                    ListTile(
                      dense: true,
                      title: Text(niceDate('${c['date']}')),
                      subtitle: '${c['reason']}'.isEmpty ? null : Text('${c['reason']}'),
                      trailing: isOwner ? IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _removeClosed('${c['date']}')) : null,
                    ),
                  const SizedBox(height: 24),
                ]),
    );
  }
}
