import 'package:flutter/material.dart';

import '../core/format.dart';
import '../widgets/common.dart';
import 'customer_data.dart';
import 'vehicles_tab.dart';

/// Ask for a service, inspection or repair at a free time. The garage confirms it.
class BookScreen extends StatefulWidget {
  const BookScreen({super.key, this.vehicleId});
  final String? vehicleId;

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  late String? _vehicleId = widget.vehicleId ?? (customerData.vehicles.isEmpty ? null : customerData.vehicles.first.id);
  String _kind = 'Service';
  String? _type;
  String? _date;
  String? _start;
  final _note = TextEditingController();
  Map<String, dynamic>? _slots;
  bool _loadingSlots = false;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  GarageInfo get _g => customerData.garage!;

  Future<void> _pickDate() async {
    final today = DateTime.parse(_g.today);
    final last = today.add(Duration(days: _g.daysAhead));
    var initial = _date == null ? today : DateTime.parse(_date!);
    while (!_g.isOpenOn(initial) && initial.isBefore(last)) {
      initial = initial.add(const Duration(days: 1));
    }
    if (!_g.isOpenOn(initial)) {
      showMessage(context, 'The garage has no open days for booking. Please call the garage.');
      return;
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: last,
      selectableDayPredicate: _g.isOpenOn,
      helpText: 'Choose a day',
    );
    if (picked == null) return;
    setState(() {
      _date = isoDate(picked);
      _start = null;
      _slots = null;
      _loadingSlots = true;
    });
    try {
      final s = await customerData.availability(_date!);
      if (mounted) setState(() => _slots = s);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loadingSlots = false);
    }
  }

  Future<void> _send() async {
    if (_vehicleId == null || _date == null || _start == null) {
      showMessage(context, 'Choose the vehicle, a day and a time');
      return;
    }
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => customerData.book(
          vehicleId: _vehicleId!, kind: _kind, serviceType: _type, date: _date!, start: _start!, note: _note.text.trim()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Request sent'),
        content: Text('${_g.name} will confirm your $_kind on ${niceDate(_date)} at $_start, or suggest another time. '
            'You can see the answer under Bookings.'),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final g = customerData.garage;
    if (g == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!g.bookingsEnabled) {
      return Scaffold(
        appBar: AppBar(title: const Text('Book')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Text('Online booking is not open at the moment. Please call the garage.'),
            const SizedBox(height: 12),
            if (g.phone.isNotEmpty) FilledButton.icon(onPressed: () => callNumber(context, g.phone), icon: const Icon(Icons.call), label: Text(g.phone)),
          ]),
        ),
      );
    }
    final slots = [for (final s in (_slots?['slots'] as List? ?? const [])) Map<String, dynamic>.from(s as Map)];
    return Scaffold(
      appBar: AppBar(title: const Text('Book a visit')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Vehicle', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          if (customerData.vehicles.isEmpty)
            OutlinedButton.icon(
              onPressed: () async {
                await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const VehicleForm()));
                if (mounted) setState(() => _vehicleId = customerData.vehicles.isEmpty ? null : customerData.vehicles.first.id);
              },
              icon: const Icon(Icons.add),
              label: const Text('Add your vehicle first'),
            )
          else
            LabeledDropdown<String>(
              label: 'Vehicle',
              value: _vehicleId,
              items: [for (final v in customerData.vehicles) DropdownMenuItem(value: v.id, child: Text('${v.reg}  ${v.title}'))],
              onChanged: (v) => setState(() => _vehicleId = v),
            ),
          const SizedBox(height: 16),
          Text('What do you need?', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              for (final k in g.kinds)
                ButtonSegment(
                    value: k,
                    label: Text(k),
                    icon: Icon(k == 'Service' ? Icons.oil_barrel_outlined : k == 'Inspection' ? Icons.fact_check_outlined : Icons.build_outlined)),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() {
              _kind = s.first;
              _type = null;
            }),
          ),
          const SizedBox(height: 12),
          LabeledDropdown<String?>(
            label: 'Type (optional)',
            value: _type,
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Not sure / let the garage decide')),
              for (final t in g.serviceTypes) DropdownMenuItem<String?>(value: t, child: Text(t)),
            ],
            onChanged: (v) => setState(() => _type = v),
          ),
          const SizedBox(height: 16),
          Text('When', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.event),
            label: Text(_date == null ? 'Choose a day' : niceDate(_date)),
          ),
          const SizedBox(height: 8),
          if (_loadingSlots) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
          if (_slots?['closed'] != null) Text('${_slots!['closed']}', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (slots.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in slots)
                  ChoiceChip(
                    label: Text('${s['start']}'),
                    selected: _start == s['start'],
                    onSelected: (_) => setState(() => _start = '${s['start']}'),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Tell us more (optional)',
              hintText: 'Noise, warning light, what you would like checked...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _busy ? null : _send, child: Text(_busy ? 'Sending...' : 'Send booking request')),
          const SizedBox(height: 8),
          const EmptyNote('The garage confirms each booking. You will see the answer in the app.'),
        ],
      ),
    );
  }
}
