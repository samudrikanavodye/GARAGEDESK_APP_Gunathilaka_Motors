import 'package:flutter/material.dart';

import '../core/format.dart';
import '../widgets/common.dart';
import 'book_screen.dart';
import 'customer_data.dart';

class BookingsTab extends StatelessWidget {
  const BookingsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: customerData,
      builder: (context, _) {
        final upcoming = customerData.upcoming;
        final past = customerData.bookings.where((b) => !upcoming.contains(b)).toList();
        return Scaffold(
          appBar: AppBar(title: const Text('My bookings')),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BookScreen())),
            icon: const Icon(Icons.event_available),
            label: const Text('Book'),
          ),
          body: RefreshIndicator(
            onRefresh: customerData.refresh,
            child: ListView(
              children: [
                if (customerData.bookings.isEmpty) const EmptyNote('No bookings yet. Tap Book to ask for a visit.'),
                if (upcoming.isNotEmpty) const _Header('Coming up'),
                for (final b in upcoming) BookingTile(b),
                if (past.isNotEmpty) const _Header('Earlier'),
                for (final b in past) BookingTile(b),
                const SizedBox(height: 80),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text(text, style: Theme.of(context).textTheme.titleSmall));
}

class BookingTile extends StatelessWidget {
  const BookingTile(this.b, {super.key});
  final Booking b;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        title: Text('${b.kind} · ${b.vehicleReg}'),
        subtitle: Text('${niceDate(b.date)} at ${b.start}'),
        trailing: StatusChip(b.status, label: statusText(b.status)),
        onTap: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => BookingSheet(b)),
      ),
    );
  }
}

class BookingSheet extends StatefulWidget {
  const BookingSheet(this.b, {super.key});
  final Booking b;

  @override
  State<BookingSheet> createState() => _BookingSheetState();
}

class _BookingSheetState extends State<BookingSheet> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f, String done) async {
    setState(() => _busy = true);
    final ok = await attempt(context, f, done: done);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.b;
    final moved = b.requestedDate != b.date || b.requestedTime != b.start;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: Text('Booking APT-${b.no}', style: Theme.of(context).textTheme.titleLarge)),
              StatusChip(b.status, label: statusText(b.status)),
            ]),
            const SizedBox(height: 12),
            Text('${b.kind}${b.serviceType.isEmpty ? '' : ' (${b.serviceType})'}'),
            Text('${b.vehicleReg} ${b.vehicleTitle}'),
            Text('${niceDate(b.date)} at ${b.start}', style: Theme.of(context).textTheme.titleMedium),
            if (moved && b.status == 'Proposed') Text('You asked for ${niceDate(b.requestedDate)} at ${b.requestedTime}.'),
            if (b.customerNote.isNotEmpty) ...[const SizedBox(height: 8), Text('Your note: ${b.customerNote}')],
            if (b.staffNote.isNotEmpty)
              Card(
                margin: const EdgeInsets.only(top: 12),
                child: Padding(padding: const EdgeInsets.all(12), child: Text('From the garage: ${b.staffNote}')),
              ),
            const SizedBox(height: 16),
            if (b.status == 'Proposed')
              FilledButton(
                onPressed: _busy ? null : () => _run(() => customerData.accept(b.id), 'New time accepted'),
                child: const Text('Accept the new time'),
              ),
            if (b.isOpen)
              TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        if (await confirm(context, title: 'Cancel this booking?', message: 'The garage will see that you cancelled.', ok: 'Cancel booking', danger: true)) {
                          await _run(() => customerData.cancel(b.id), 'Booking cancelled');
                        }
                      },
                child: const Text('Cancel booking'),
              ),
          ],
        ),
      ),
    );
  }
}
