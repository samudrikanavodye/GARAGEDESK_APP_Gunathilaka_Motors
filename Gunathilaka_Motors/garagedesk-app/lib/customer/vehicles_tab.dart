import 'package:flutter/material.dart';

import '../data/models.dart';
import '../widgets/common.dart';
import 'customer_data.dart';

class VehiclesTab extends StatelessWidget {
  const VehiclesTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: customerData,
      builder: (context, _) {
        final list = customerData.vehicles;
        return Scaffold(
          appBar: AppBar(title: const Text('My vehicles')),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const VehicleForm())),
            icon: const Icon(Icons.add),
            label: const Text('Add vehicle'),
          ),
          body: RefreshIndicator(
            onRefresh: customerData.refresh,
            child: ListView(
              children: [
                if (list.isEmpty) const EmptyNote('Add your vehicle so you can book it in.'),
                for (final v in list)
                  Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: ListTile(
                      leading: Plate(v.reg),
                      title: Text(v.title.isEmpty ? v.reg : v.title),
                      subtitle: Text([if (v.year != null) '${v.year}', v.fuel, if (v.odo > 0) '${v.odo} km'].join(' · ')),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => VehicleForm(vehicle: v))),
                    ),
                  ),
                const SizedBox(height: 80),
              ],
            ),
          ),
        );
      },
    );
  }
}

class VehicleForm extends StatefulWidget {
  const VehicleForm({super.key, this.vehicle});
  final CVehicle? vehicle;

  @override
  State<VehicleForm> createState() => _VehicleFormState();
}

class _VehicleFormState extends State<VehicleForm> {
  final _form = GlobalKey<FormState>();
  late final _reg = TextEditingController(text: widget.vehicle?.reg ?? '');
  late final _make = TextEditingController(text: widget.vehicle?.make ?? '');
  late final _model = TextEditingController(text: widget.vehicle?.model ?? '');
  late final _year = TextEditingController(text: widget.vehicle?.year?.toString() ?? '');
  late final _odo = TextEditingController(text: (widget.vehicle?.odo ?? 0) > 0 ? '${widget.vehicle!.odo}' : '');
  late String _fuel = widget.vehicle?.fuel ?? 'Petrol';
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_reg, _make, _model, _year, _odo]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => customerData.saveVehicle(
        id: widget.vehicle?.id,
        reg: _reg.text.trim().toUpperCase(),
        make: _make.text.trim(),
        model: _model.text.trim(),
        year: int.tryParse(_year.text.trim()),
        fuel: _fuel,
        odo: int.tryParse(_odo.text.trim()),
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.vehicle != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Edit vehicle' : 'Add vehicle')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _reg,
              enabled: !editing,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Registration number',
                hintText: 'WP CAB-1234',
                helperText: editing ? 'Call the garage to change the registration number' : null,
                border: const OutlineInputBorder(),
              ),
              validator: (v) => (v ?? '').trim().length < 3 ? 'Enter the registration number' : null,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(controller: _make, decoration: const InputDecoration(labelText: 'Make', border: OutlineInputBorder()))),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(controller: _model, decoration: const InputDecoration(labelText: 'Model', border: OutlineInputBorder()))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _year,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Year', border: OutlineInputBorder()),
                  validator: (v) {
                    if ((v ?? '').trim().isEmpty) return null;
                    final y = int.tryParse(v!.trim());
                    return y == null || y < 1950 || y > 2030 ? 'Year 1950 to 2030' : null;
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LabeledDropdown<String>(
                  label: 'Fuel',
                  value: _fuel,
                  items: [for (final f in fuels) DropdownMenuItem(value: f, child: Text(f))],
                  onChanged: (v) => setState(() => _fuel = v ?? 'Petrol'),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _odo,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Odometer (km, optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving...' : 'Save')),
          ],
        ),
      ),
    );
  }
}
