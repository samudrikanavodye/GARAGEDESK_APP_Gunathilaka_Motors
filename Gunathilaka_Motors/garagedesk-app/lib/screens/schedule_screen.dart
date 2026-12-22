import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'job_detail_screen.dart';

/// Bookings per day, grouped by technician.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  String _day = todayIso();

  @override
  Widget build(BuildContext context) {
    final today = todayIso();
    final days = List.generate(14, (i) => addDaysIso(today, i - 3));
    return Scaffold(
      appBar: AppBar(
        title: Text('Schedule · ${niceDate(_day)}'),
        actions: [
          IconButton(
            tooltip: 'Pick a date',
            icon: const Icon(Icons.event),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.parse(_day),
                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (d != null) setState(() => _day = isoDate(d));
            },
          ),
          const SyncButton(),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final jobs = store.jobs.where((j) => j.date == _day).toList()..sort((a, b) => a.start.compareTo(b.start));
          final groups = <String, List<Job>>{};
          for (final t in store.techs.where((t) => t.active)) {
            groups[t.id] = jobs.where((j) => j.techId == t.id).toList();
          }
          final unassigned = jobs.where((j) => store.tech(j.techId) == null).toList();
          return Column(children: [
            const OfflineBanner(),
            SizedBox(
              height: 72,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                children: days.map((d) {
                  final has = store.jobs.any((j) => j.date == d);
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      selected: d == _day,
                      onSelected: (_) => setState(() => _day = d),
                      label: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(d == today ? 'Today' : dayName(d), style: const TextStyle(fontSize: 11)),
                        Text(d.substring(8), style: TextStyle(fontWeight: has ? FontWeight.bold : FontWeight.normal)),
                      ]),
                    ),
                  );
                }).toList(),
              ),
            ),
            Expanded(
              child: jobs.isEmpty
                  ? const EmptyNote('Nothing booked on this day.')
                  : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                      for (final t in store.techs.where((t) => t.active))
                        if (groups[t.id]!.isNotEmpty) _lane(context, t.name, t.role, groups[t.id]!),
                      if (unassigned.isNotEmpty) _lane(context, 'Unassigned', '', unassigned),
                    ]),
            ),
          ]);
        },
      ),
    );
  }

  Widget _lane(BuildContext context, String name, String role, List<Job> jobs) {
    final hours = jobs.fold<double>(0, (a, j) => a + j.hours);
    return Section(
      title: name,
      trailing: Text('${qty(hours)} h'),
      child: Column(
        children: jobs.map((j) {
          final v = store.vehicle(j.vehicleId);
          final c = store.customer(j.customerId);
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SizedBox(width: 56, child: Text('${j.start}\n${endTime(j.start, j.hours)}', style: Theme.of(context).textTheme.bodySmall)),
            title: Text('${j.type} · ${v?.reg ?? ''}'),
            subtitle: Text(c?.name ?? ''),
            trailing: StatusChip(j.status),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JobDetailScreen(jobId: j.id))),
          );
        }).toList(),
      ),
    );
  }
}
