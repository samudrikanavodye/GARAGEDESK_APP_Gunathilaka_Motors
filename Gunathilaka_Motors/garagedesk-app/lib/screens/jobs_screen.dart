import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'job_detail_screen.dart';
import 'job_form_screen.dart';

/// All job cards on the phone, with search and status filters.
class JobsScreen extends StatefulWidget {
  const JobsScreen({super.key});

  @override
  State<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends State<JobsScreen> {
  String _filter = session.user?.isTechnician == true ? 'Mine' : 'Open';
  String _query = '';

  bool _matches(Job j) {
    switch (_filter) {
      case 'Mine':
        return j.isOpen && j.techId != null && j.techId == session.user?.techId;
      case 'Open':
        return j.isOpen;
      case 'All':
        return true;
      default:
        return j.status == _filter;
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = session.user!;
    final filters = [if (me.techId != null) 'Mine', 'Open', ...jobStatuses, 'All'];
    return Scaffold(
      appBar: AppBar(title: const Text('Job cards'), actions: const [SyncButton()]),
      floatingActionButton: me.isOffice
          ? FloatingActionButton(
              tooltip: 'New job',
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const JobFormScreen())),
              child: const Icon(Icons.add),
            )
          : null,
      body: Column(children: [
        const OfflineBanner(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Job no., plate, customer or phone',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: filters
                .map((f) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(f == 'Mine' ? 'My jobs' : f),
                        selected: _filter == f,
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                    ))
                .toList(),
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: store,
            builder: (context, _) {
              var list = store.jobs.where(_matches).toList();
              if (_query.isNotEmpty) {
                list = list.where((j) {
                  final v = store.vehicle(j.vehicleId);
                  final c = store.customer(j.customerId);
                  final hay = [j.label, j.type, v?.reg, v?.make, v?.model, c?.name, c?.phone].join(' ').toLowerCase();
                  return hay.contains(_query);
                }).toList();
              }
              final newestFirst = _filter == 'Delivered' || _filter == 'All';
              list.sort((a, b) => (a.date + a.start).compareTo(b.date + b.start) * (newestFirst ? -1 : 1));
              if (list.isEmpty) return const EmptyNote('No job cards match.');
              return RefreshIndicator(
                onRefresh: store.sync,
                child: ListView.separated(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final j = list[i];
                    final v = store.vehicle(j.vehicleId);
                    final c = store.customer(j.customerId);
                    final t = store.tech(j.techId);
                    return ListTile(
                      title: Text('${j.type} · ${v?.title ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${j.label} · ${v?.reg ?? ''}\n${c?.name ?? ''} · ${j.date == todayIso() ? 'Today' : shortDate(j.date)} ${j.start} · '
                        '${t == null ? 'Unassigned' : firstName(t.name)}',
                      ),
                      isThreeLine: true,
                      trailing: StatusChip(j.status),
                      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JobDetailScreen(jobId: j.id))),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
