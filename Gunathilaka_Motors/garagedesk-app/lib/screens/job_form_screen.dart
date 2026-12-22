import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../core/ids.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../widgets/common.dart';
import 'job_detail_screen.dart';

/// Book a new job, or edit a booked one. Works offline.
class JobFormScreen extends StatefulWidget {
  const JobFormScreen({super.key, this.job, this.vehicleId});

  /// Editing this job (customer and vehicle can't change).
  final Job? job;

  /// Booking for this vehicle.
  final String? vehicleId;

  @override
  State<JobFormScreen> createState() => _JobFormScreenState();
}

class _JobFormScreenState extends State<JobFormScreen> {
  static const String _new = '__new';
  final _form = GlobalKey<FormState>();

  String? _customerId;
  String? _vehicleId;
  late String _type;
  String? _techId;
  late String _date;
  late String _start;
  final _hours = TextEditingController();
  final _odo = TextEditingController();
  final _complaint = TextEditingController();

  final _cName = TextEditingController();
  final _cPhone = TextEditingController();
  final _reg = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _year = TextEditingController();
  String _fuel = 'Petrol';
  bool _saving = false;

  bool get _editing => widget.job != null;

  @override
  void initState() {
    super.initState();
    final j = widget.job;
    final types = store.services.keys.toList();
    if (j != null) {
      _customerId = j.customerId;
      _vehicleId = j.vehicleId;
      _type = j.type;
      _techId = j.techId;
      _date = j.date;
      _start = j.start;
      _hours.text = qty(j.hours);
      _odo.text = j.odoIn == 0 ? '' : '${j.odoIn}';
      _complaint.text = j.complaint;
    } else {
      final v = store.vehicle(widget.vehicleId);
      _customerId = v?.customerId;
      _vehicleId = v?.id;
      _type = types.isNotEmpty ? types.first : 'Full Service';
      _date = todayIso();
      _start = '09:00';
      _hours.text = '1';
    }
  }

  @override
  void dispose() {
    for (final c in [_hours, _odo, _complaint, _cName, _cPhone, _reg, _make, _model, _year]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d != null) setState(() => _date = isoDate(d));
  }

  Future<void> _pickTime() async {
    final parts = _start.split(':');
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    if (t != null) setState(() => _start = '${pad2(t.hour)}:${pad2(t.minute)}');
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final custHasVehicles = _customerId != null && _customerId != _new && store.vehiclesOf(_customerId!).isNotEmpty;
    if (!_editing && custHasVehicles && _vehicleId == null) {
      showMessage(context, 'Choose the vehicle, or "+ New vehicle"');
      return;
    }
    setState(() => _saving = true);
    final hours = double.tryParse(_hours.text) ?? 1;
    final odo = int.tryParse(_odo.text) ?? 0;
    Job? created;
    final ok = await attempt(context, () async {
      if (_editing) {
        await store.editJob(widget.job!, type: _type, techId: _techId, date: _date, start: _start, hours: hours, odoIn: odo, complaint: _complaint.text.trim());
        return;
      }
      Customer? newCustomer;
      if (_customerId == _new) {
        newCustomer = Customer(id: newId(), name: _cName.text.trim(), phone: _cPhone.text.trim(), createdAt: nowStamp());
      }
      Vehicle? newVehicle;
      if (_vehicleId == null || _vehicleId == _new) {
        final reg = _reg.text.trim().toUpperCase();
        if (store.vehicles.any((v) => v.reg == reg)) throw StoreException('A vehicle with registration $reg already exists. Pick it from the list.');
        newVehicle = Vehicle(
          id: newId(), customerId: newCustomer?.id ?? _customerId!, reg: reg, make: _make.text.trim(),
          model: _model.text.trim(), year: int.tryParse(_year.text), fuel: _fuel, odo: odo,
        );
      }
      created = await store.bookJob(
        newCustomer: newCustomer,
        customerId: newCustomer == null ? _customerId : null,
        newVehicle: newVehicle,
        vehicleId: newVehicle == null ? _vehicleId : null,
        type: _type,
        techId: _techId,
        date: _date,
        start: _start,
        hours: hours,
        odoIn: odo,
        complaint: _complaint.text.trim(),
      );
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    if (created != null) {
      Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => JobDetailScreen(jobId: created!.id)));
      showMessage(context, 'Job booked');
    } else {
      Navigator.pop(context);
      showMessage(context, 'Job updated');
    }
  }

  String? _required(String? v) => v == null || v.trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final customers = List.of(store.customers)..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final custVehicles = _customerId == null || _customerId == _new ? <Vehicle>[] : store.vehiclesOf(_customerId!);
    final newCustomer = _customerId == _new;
    final newVehicle = !_editing && (newCustomer || _vehicleId == _new || (_customerId != null && custVehicles.isEmpty));
    const gap = SizedBox(height: 12);

    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit ${widget.job!.label}' : 'New job card')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            LabeledDropdown<String>(
              label: 'Customer',
              value: _customerId,
              onChanged: _editing
                  ? null
                  : (v) => setState(() {
                        _customerId = v;
                        _vehicleId = null;
                      }),
              items: [
                ...customers.map((c) => DropdownMenuItem(value: c.id, child: Text('${c.name} · ${c.phone}', overflow: TextOverflow.ellipsis))),
                const DropdownMenuItem(value: _new, child: Text('+ New customer')),
              ],
            ),
            if (newCustomer) ...[
              gap,
              TextFormField(controller: _cName, validator: _required, decoration: const InputDecoration(labelText: 'Customer name', border: OutlineInputBorder())),
              gap,
              TextFormField(
                controller: _cPhone,
                validator: _required,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Mobile', hintText: '07X XXX XXXX', border: OutlineInputBorder()),
              ),
            ],
            if (_customerId != null && !newCustomer && custVehicles.isNotEmpty) ...[
              gap,
              LabeledDropdown<String>(
                label: 'Vehicle',
                value: _vehicleId,
                onChanged: _editing ? null : (v) => setState(() => _vehicleId = v),
                items: [
                  ...custVehicles.map((v) => DropdownMenuItem(value: v.id, child: Text('${v.reg} · ${v.title}', overflow: TextOverflow.ellipsis))),
                  if (!_editing) const DropdownMenuItem(value: _new, child: Text('+ New vehicle')),
                ],
              ),
            ],
            if (newVehicle) ...[
              gap,
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: _reg,
                    validator: _required,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Registration no.', hintText: 'WP CAB-1234', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LabeledDropdown<String>(
                    label: 'Fuel',
                    value: _fuel,
                    onChanged: (v) => setState(() => _fuel = v ?? 'Petrol'),
                    items: fuels.map((f) => DropdownMenuItem(value: f, child: Text(f))).toList(),
                  ),
                ),
              ]),
              gap,
              Row(children: [
                Expanded(child: TextFormField(controller: _make, decoration: const InputDecoration(labelText: 'Make', border: OutlineInputBorder()))),
                const SizedBox(width: 12),
                Expanded(child: TextFormField(controller: _model, decoration: const InputDecoration(labelText: 'Model', border: OutlineInputBorder()))),
                const SizedBox(width: 12),
                SizedBox(
                  width: 90,
                  child: TextFormField(controller: _year, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Year', border: OutlineInputBorder())),
                ),
              ]),
            ],
            const Divider(height: 32),
            LabeledDropdown<String>(
              label: 'Service',
              value: store.services.containsKey(_type) ? _type : null,
              onChanged: (v) => setState(() => _type = v ?? _type),
              items: store.services.keys.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
            ),
            gap,
            LabeledDropdown<String?>(
              label: 'Technician',
              value: store.techs.any((t) => t.id == _techId && t.active) ? _techId : null,
              onChanged: (v) => setState(() => _techId = v),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Unassigned')),
                ...store.techs.where((t) => t.active).map((t) => DropdownMenuItem<String?>(value: t.id, child: Text(t.name))),
              ],
            ),
            gap,
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.event), label: Text(niceDate(_date)))),
              const SizedBox(width: 12),
              Expanded(child: OutlinedButton.icon(onPressed: _pickTime, icon: const Icon(Icons.schedule), label: Text(_start))),
            ]),
            gap,
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _hours,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    final h = double.tryParse(v ?? '');
                    return h == null || h <= 0 || h > 12 ? '0.5 to 12' : null;
                  },
                  decoration: const InputDecoration(labelText: 'Hours', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _odo,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Odometer in (km)', border: OutlineInputBorder()),
                ),
              ),
            ]),
            gap,
            TextFormField(
              controller: _complaint,
              maxLines: 3,
              decoration: const InputDecoration(labelText: "Customer's complaint / work requested", border: OutlineInputBorder()),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving || (!_editing && _customerId == null) ? null : _save,
              child: Text(_editing ? 'Save changes' : 'Create job card'),
            ),
          ],
        ),
      ),
    );
  }
}
