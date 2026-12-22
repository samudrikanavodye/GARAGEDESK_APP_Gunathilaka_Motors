import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../core/api.dart';
import '../data/store.dart';
import '../screens/sync_screen.dart';

/* ---------- messages ---------- */

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

/// Shows an error in words a person can act on.
void showError(BuildContext context, Object e) {
  final String text;
  if (e is OfflineException) {
    text = 'This needs a connection to the server. ${e.message}.';
  } else if (e is ApiException || e is StoreException) {
    text = '$e';
  } else {
    text = 'Something went wrong: $e';
  }
  showMessage(context, text);
}

/// Runs an action from a button and shows any error. Returns true when it worked.
Future<bool> attempt(BuildContext context, Future<void> Function() action, {String? done}) async {
  try {
    await action();
    if (done != null && context.mounted) showMessage(context, done);
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

Future<bool> confirm(BuildContext context, {required String title, required String message, String ok = 'OK', bool danger = false}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return result ?? false;
}

/* ---------- phone actions ---------- */

Future<void> callNumber(BuildContext context, String phone) async {
  final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.isEmpty) return;
  final ok = await launchUrl(Uri(scheme: 'tel', path: digits), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showMessage(context, 'Could not open the dialer');
}

/// Sri Lankan numbers: 077 123 4567 -> 94771234567
Future<void> whatsApp(BuildContext context, String phone, String text) async {
  var digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('0')) digits = '94${digits.substring(1)}';
  final uri = Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(text)}');
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showMessage(context, 'Could not open WhatsApp');
}

Future<void> shareText(String text, {String? subject}) => SharePlus.instance.share(ShareParams(text: text, subject: subject));

/* ---------- small widgets ---------- */

const Map<String, Color> statusColors = {
  'Booked': Color(0xFF5B6E8C),
  'In Progress': Color(0xFF1F6FD1),
  'Waiting Parts': Color(0xFFC2410C),
  'Quality Check': Color(0xFF7C4DCC),
  'Ready': Color(0xFF15803D),
  'Delivered': Color(0xFF6B7A7F),
  // bookings
  'Requested': Color(0xFF1F6FD1),
  'Proposed': Color(0xFFB45309),
  'Confirmed': Color(0xFF15803D),
  'Arrived': Color(0xFF6B7A7F),
  'Declined': Color(0xFFB91C1C),
  'Cancelled': Color(0xFFB91C1C),
  'NoShow': Color(0xFFB91C1C),
  // invoices
  'Unpaid': Color(0xFFC2410C),
  'Paid': Color(0xFF15803D),
};

/// Words for booking statuses shown to people.
String statusText(String s) => const {
      'Requested': 'Waiting for the garage',
      'Proposed': 'New time offered',
      'Confirmed': 'Confirmed',
      'Arrived': 'At the garage',
      'Declined': 'Not accepted',
      'Cancelled': 'Cancelled',
      'NoShow': 'Missed',
    }[s] ??
    s;

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.label});
  final String status;

  /// Text to show instead of the status itself (the colour still follows the status).
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = statusColors[status] ?? Colors.grey;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
      child: Text(label ?? status, style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

/// A number plate look for registration numbers.
class Plate extends StatelessWidget {
  const Plate(this.reg, {super.key});
  final String reg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.onSurface, width: 1.3),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(reg, style: const TextStyle(fontFamily: 'monospace', fontSize: 12, letterSpacing: 0.5)),
    );
  }
}

/// A titled card section.
class Section extends StatelessWidget {
  const Section({super.key, required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              if (trailing != null) trailing!,
            ]),
            const SizedBox(height: 4),
            Padding(padding: const EdgeInsets.only(right: 8), child: child),
          ],
        ),
      ),
    );
  }
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor))),
      );
}

/// A dropdown with a label, built from standard widgets.
class LabeledDropdown<T> extends StatelessWidget {
  const LabeledDropdown({super.key, required this.label, required this.value, required this.items, required this.onChanged});
  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(value: value, items: items, onChanged: onChanged, isExpanded: true),
      ),
    );
  }
}

/// Shows an image from a data URL ("data:image/png;base64,...").
Widget dataUrlImage(String dataUrl, {BoxFit fit = BoxFit.cover, double? height}) {
  final comma = dataUrl.indexOf(',');
  final bytes = base64Decode(comma >= 0 ? dataUrl.substring(comma + 1) : dataUrl);
  return Image.memory(bytes, fit: fit, height: height, gaplessPlayback: true);
}

/// The cloud icon in every app bar: sync state and unsent changes. Tap for details.
class SyncButton extends StatelessWidget {
  const SyncButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final failed = store.failedOps.length;
        final pending = store.pendingCount;
        IconData icon;
        String tip;
        if (failed > 0) {
          icon = Icons.sync_problem;
          tip = '$failed change${failed == 1 ? '' : 's'} refused';
        } else if (store.syncing) {
          icon = Icons.sync;
          tip = 'Syncing';
        } else if (!store.online) {
          icon = Icons.cloud_off;
          tip = 'Offline';
        } else if (pending > 0) {
          icon = Icons.cloud_upload_outlined;
          tip = '$pending change${pending == 1 ? '' : 's'} waiting';
        } else {
          icon = Icons.cloud_done_outlined;
          tip = 'Up to date';
        }
        final count = failed > 0 ? failed : pending;
        return IconButton(
          tooltip: tip,
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SyncScreen())),
          icon: Badge(isLabelVisible: count > 0, label: Text('$count'), child: Icon(icon)),
        );
      },
    );
  }
}

/// A thin strip under the app bar while offline.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (store.online) return const SizedBox.shrink();
        final pending = store.pendingCount;
        return Material(
          color: Theme.of(context).colorScheme.tertiaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              const Icon(Icons.cloud_off, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(pending == 0
                    ? 'Offline. Showing the copy saved on this phone.'
                    : 'Offline. $pending change${pending == 1 ? '' : 's'} will be sent when the server is reachable.'),
              ),
            ]),
          ),
        );
      },
    );
  }
}
