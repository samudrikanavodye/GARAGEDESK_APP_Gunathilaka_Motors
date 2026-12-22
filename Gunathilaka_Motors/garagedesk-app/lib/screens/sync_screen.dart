import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../data/models.dart';
import '../widgets/common.dart';

/// Sync status, changes waiting to be sent, and changes the server refused.
class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final pending = store.outbox.where((o) => o.state == 'pending').toList();
        final failed = store.failedOps;
        final t = Theme.of(context).textTheme;
        return Scaffold(
          appBar: AppBar(title: const Text('Sync')),
          body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            Section(
              title: store.syncing ? 'Syncing...' : (store.online ? 'Connected' : 'Offline'),
              trailing: Icon(store.online ? Icons.cloud_done_outlined : Icons.cloud_off),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Server: ${session.server}'),
                if (store.lastSync != null) Text('Last full sync: ${whenText(store.lastSync!.toUtc().toIso8601String())}'),
                if (!store.online && store.lastError != null) Text(store.lastError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                const SizedBox(height: 8),
                Text('Work carries on offline. Changes are saved on this phone and sent in order when the server can be reached.',
                    style: t.bodySmall),
                const SizedBox(height: 8),
                FilledButton.icon(onPressed: store.syncing ? null : store.sync, icon: const Icon(Icons.sync), label: const Text('Sync now')),
              ]),
            ),
            if (failed.isNotEmpty)
              Section(
                title: 'Refused by the server (${failed.length})',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('These changes were not saved. The server shows the correct state of the records. '
                      'Discard them, or fix the cause and try again.', style: t.bodySmall),
                  ...failed.map((op) => _OpTile(op: op, failed: true)),
                ]),
              ),
            Section(
              title: 'Waiting to be sent (${pending.length})',
              child: pending.isEmpty ? const EmptyNote('Nothing waiting. Everything is on the server.') : Column(children: pending.map((op) => _OpTile(op: op)).toList()),
            ),
          ]),
        );
      },
    );
  }
}

class _OpTile extends StatelessWidget {
  const _OpTile({required this.op, this.failed = false});
  final OutboxOp op;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(failed ? Icons.error_outline : Icons.schedule, color: failed ? Theme.of(context).colorScheme.error : null),
      title: Text(op.label),
      subtitle: Text(failed ? '${op.error}\n${whenText(op.createdAt)}' : whenText(op.createdAt)),
      isThreeLine: failed,
      trailing: failed
          ? PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'retry') {
                  await store.retry(op);
                } else if (context.mounted &&
                    await confirm(context, title: 'Discard this change?', message: op.label, ok: 'Discard', danger: true)) {
                  await store.discard(op);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'retry', child: Text('Try again')),
                PopupMenuItem(value: 'discard', child: Text('Discard')),
              ],
            )
          : null,
    );
  }
}
