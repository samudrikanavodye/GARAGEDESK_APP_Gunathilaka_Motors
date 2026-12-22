import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'appointments_screen.dart';
import 'job_detail_screen.dart';
import 'job_form_screen.dart';
import 'parts_screen.dart';

/// Today at a glance. Worked out on the phone, so it also works offline.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.onOpenJobs});
  final VoidCallback onOpenJobs;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final me = session.user!;
        final today = todayIso();
        final month = today.substring(0, 7);
        final open = store.jobs.where((j) => j.isOpen).toList();
        final ready = store.jobs.where((j) => j.status == 'Ready').length;
        final todays = store.jobs.where((j) => j.date == today).toList()..sort((a, b) => a.start.compareTo(b.start));
        final unpaid = store.invoices.where((i) => i.status == 'Unpaid').toList();
        final collected = store.invoices
            .where((i) => i.status == 'Paid' && (i.paidAt ?? i.date).startsWith(month))
            .fold<double>(0, (a, i) => a + i.total);
        final low = store.parts.where((p) => p.isLow).toList();
        final mine = me.techId == null ? <Job>[] : open.where((j) => j.techId == me.techId).toList();
        final hour = DateTime.now().hour;
        final greet = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';

        return Scaffold(
          appBar: AppBar(title: Text(store.garage.name), actions: const [SyncButton()]),
          floatingActionButton: me.isOffice
              ? FloatingActionButton.extended(
                  onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const JobFormScreen())),
                  icon: const Icon(Icons.add),
                  label: const Text('New job'),
                )
              : null,
          body: Column(children: [
            const OfflineBanner(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: store.sync,
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text('$greet, ${firstName(me.name)}', style: Theme.of(context).textTheme.titleLarge),
                    ),
                    if (!store.hasData && store.syncing)
                      const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                    if (me.isOffice) const WaitingRequestsCard(),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        childAspectRatio: 1.9,
                        children: [
                          _Tile(label: 'Open jobs', value: '${open.length}', note: '${todays.length} today', onTap: onOpenJobs),
                          _Tile(label: 'Ready for pickup', value: '$ready', note: 'notify customers'),
                          if (me.isOffice) _Tile(label: 'Unpaid', value: money(unpaid.fold<double>(0, (a, i) => a + i.total)), note: '${unpaid.length} invoices'),
                          if (me.isOffice) _Tile(label: 'Collected this month', value: money(collected), note: 'paid invoices'),
                        ],
                      ),
                    ),
                    if (mine.isNotEmpty)
                      Section(
                        title: 'My jobs',
                        child: Column(children: mine.map((j) => JobTile(job: j)).toList()),
                      ),
                    Section(
                      title: "Today's board",
                      child: todays.isEmpty
                          ? const EmptyNote('No jobs booked for today.')
                          : Column(children: todays.map((j) => JobTile(job: j, showTime: true)).toList()),
                    ),
                    if (low.isNotEmpty)
                      Section(
                        title: 'Low stock',
                        trailing: TextButton(
                          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PartsScreen())),
                          child: const Text('Parts'),
                        ),
                        child: Column(
                          children: low
                              .map((p) => ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(p.name),
                                    subtitle: Text(p.sku),
                                    trailing: Text('${qty(p.stock)} left',
                                        style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
                                  ))
                              .toList(),
                        ),
                      ),
                    if (store.lastSync != null)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('Last synced ${whenText(store.lastSync!.toUtc().toIso8601String())}',
                            textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                      ),
                  ],
                ),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value, required this.note, this.onTap});
  final String label, value, note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(label, style: t.labelMedium),
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.bold))),
            Text(note, style: t.bodySmall),
          ]),
        ),
      ),
    );
  }
}

/// One job in a list: type, vehicle, customer, status.
class JobTile extends StatelessWidget {
  const JobTile({super.key, required this.job, this.showTime = false});
  final Job job;
  final bool showTime;

  @override
  Widget build(BuildContext context) {
    final v = store.vehicle(job.vehicleId);
    final c = store.customer(job.customerId);
    final t = store.tech(job.techId);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: showTime
          ? SizedBox(width: 48, child: Text('${job.start}\n${qty(job.hours)} h', style: Theme.of(context).textTheme.bodySmall))
          : null,
      title: Text('${job.type} · ${v?.title ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${job.label} · ${c?.name ?? ''} · ${t == null ? 'Unassigned' : firstName(t.name)}',
          maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: StatusChip(job.status),
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JobDetailScreen(jobId: job.id))),
    );
  }
}
