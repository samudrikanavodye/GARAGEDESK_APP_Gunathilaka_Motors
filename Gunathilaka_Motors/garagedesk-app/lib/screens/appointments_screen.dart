import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/api.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import 'booking_settings_screen.dart';

/// Booking requests from the customer app, answered by the owner. Needs a connection to the server.
class AppointmentsScreen extends StatefulWidget {
  const AppointmentsScreen({super.key});

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen> {
  String _tab = 'action';
  late Future<List<Map<String, dynamic>>> _rows = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final today = todayIso();
    final path = switch (_tab) {
      'upcoming' => '/appointments?status=open&from=$today&to=${addDaysIso(today, 60)}',
      'past' => '/appointments?from=${addDaysIso(today, -60)}&to=${addDaysIso(today, -1)}',
      _ => '/appointments?status=action',
    };
    try {
      final res = await session.api.get(path) as List;
      return [for (final r in res) Map<String, dynamic>.from(r as Map)];
    } on ApiException catch (e) {
      if (e.status == 401) await session.expire(e.message);
      rethrow;
    }
  }

  void _reload() => setState(() => _rows = _load());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bookings'),
        actions: [
          IconButton(
            tooltip: 'Booking settings',
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BookingSettingsScreen())),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'action', label: Text('To answer')),
              ButtonSegment(value: 'upcoming', label: Text('Upcoming')),
              ButtonSegment(value: 'past', label: Text('Past')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) {
              _tab = s.first;
              _reload();
            },
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _rows,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              if (snap.hasError) return EmptyNote('Bookings need a connection to the server.\n${snap.error}');
              final rows = snap.data!;
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(children: [
                  if (rows.isEmpty) const EmptyNote('Nothing here.'),
                  for (final a in rows)
                    Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        title: Text('${a['customerName']} · ${a['vehicleReg']}'),
                        subtitle: Text('${a['kind']} · ${niceDate('${a['date']}')} ${a['start']}'
                            '${'${a['customerNote']}'.isEmpty ? '' : '\n"${a['customerNote']}"'}'),
                        isThreeLine: '${a['customerNote']}'.isNotEmpty,
                        trailing: StatusChip('${a['status']}', label: statusText('${a['status']}')),
                        onTap: () async {
                          final changed = await showModalBottomSheet<bool>(
                            context: context,
                            isScrollControlled: true,
                            showDragHandle: true,
                            builder: (_) => _AnswerSheet(a),
                          );
                          if (changed == true) _reload();
                        },
                      ),
                    ),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _AnswerSheet extends StatefulWidget {
  const _AnswerSheet(this.a);
  final Map<String, dynamic> a;

  @override
  State<_AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<_AnswerSheet> {
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _id => '${widget.a['id']}';

  Future<void> _post(String action, Map<String, dynamic> body, String done) async {
    setState(() => _busy = true);
    final ok = await attempt(context, () => session.api.post('/appointments/$_id/$action', body), done: done);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      if (action == 'arrived') store.scheduleSync(const Duration(milliseconds: 100));
      Navigator.pop(context, true);
    }
  }

  Future<void> _propose() async {
    final a = widget.a;
    final today = DateTime.parse(todayIso());
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.parse('${a['date']}').isBefore(today) ? today : DateTime.parse('${a['date']}'),
      firstDate: today,
      lastDate: today.add(const Duration(days: 180)),
    );
    if (date == null || !mounted) return;
    final parts = '${a['start']}'.split(':');
    final time = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    if (time == null) return;
    await _post('propose', {'date': isoDate(date), 'start': '${pad2(time.hour)}:${pad2(time.minute)}', 'note': _note.text.trim()},
        'New time sent to the customer');
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final status = '${a['status']}';
    final open = status == 'Requested' || status == 'Proposed' || status == 'Confirmed';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: Text('APT-${a['no']} · ${a['customerName']}', style: Theme.of(context).textTheme.titleLarge)),
              StatusChip(status),
            ]),
            const SizedBox(height: 8),
            Text('${a['vehicleReg']} ${a['vehicleTitle']}'),
            Text('${a['kind']} (${a['serviceType']})'),
            Text('${niceDate('${a['date']}')} at ${a['start']}, ${a['minutes']} min', style: Theme.of(context).textTheme.titleMedium),
            if ('${a['customerNote']}'.isNotEmpty) Text('Customer: ${a['customerNote']}'),
            if ('${a['staffNote']}'.isNotEmpty) Text('Garage: ${a['staffNote']}'),
            Row(children: [
              TextButton.icon(onPressed: () => callNumber(context, '${a['customerPhone']}'), icon: const Icon(Icons.call), label: Text('${a['customerPhone']}')),
            ]),
            if (open) ...[
              TextField(controller: _note, decoration: const InputDecoration(labelText: 'Message to the customer (optional)')),
              const SizedBox(height: 12),
              if (status != 'Confirmed')
                FilledButton(
                  onPressed: _busy ? null : () => _post('confirm', {'note': _note.text.trim()}, 'Booking confirmed'),
                  child: const Text('Confirm this time'),
                ),
              OutlinedButton(onPressed: _busy ? null : _propose, child: const Text('Offer another time')),
              if (status != 'Confirmed')
                TextButton(
                  onPressed: _busy ? null : () => _post('decline', {'note': _note.text.trim()}, 'Request declined'),
                  child: const Text('Decline'),
                ),
              if (status == 'Confirmed') ...[
                FilledButton.tonal(
                  onPressed: _busy ? null : () => _post('arrived', {}, 'Job card opened'),
                  child: const Text('Car arrived: open job card'),
                ),
                TextButton(onPressed: _busy ? null : () => _post('no-show', {}, 'Marked as no-show'), child: const Text('No-show')),
                TextButton(
                  onPressed: _busy ? null : () => _post('cancel', {'note': _note.text.trim()}, 'Booking cancelled'),
                  child: const Text('Cancel booking'),
                ),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}

/// Count of booking requests waiting for an answer, shown in the More list.
class WaitingBadge extends StatefulWidget {
  const WaitingBadge({super.key});

  @override
  State<WaitingBadge> createState() => _WaitingBadgeState();
}

class _WaitingBadgeState extends State<WaitingBadge> {
  int _n = 0;

  @override
  void initState() {
    super.initState();
    session.api.get('/booking-settings').then((r) {
      if (mounted) setState(() => _n = ((r as Map)['waiting'] as num?)?.toInt() ?? 0);
    }).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) => _n == 0 ? const SizedBox.shrink() : Badge(label: Text('$_n'));
}

/// On the dashboard: "3 booking requests to answer", when there are any.
class WaitingRequestsCard extends StatefulWidget {
  const WaitingRequestsCard({super.key});

  @override
  State<WaitingRequestsCard> createState() => _WaitingRequestsCardState();
}

class _WaitingRequestsCardState extends State<WaitingRequestsCard> {
  int _n = 0;

  @override
  void initState() {
    super.initState();
    _check();
  }

  void _check() {
    session.api.get('/booking-settings').then((r) {
      if (mounted) setState(() => _n = ((r as Map)['waiting'] as num?)?.toInt() ?? 0);
    }).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    if (_n == 0) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: ListTile(
        leading: const Icon(Icons.event_note),
        title: Text('$_n booking request${_n == 1 ? '' : 's'} to answer'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AppointmentsScreen()));
          _check();
        },
      ),
    );
  }
}
