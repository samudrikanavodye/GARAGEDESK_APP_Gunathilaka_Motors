// Formatting helpers: money in LKR, dates and times.

const List<String> _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const List<String> _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _group(int n) {
  final s = n.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return (n < 0 ? '-' : '') + buf.toString();
}

/// Rs 12,345
String money(num v) => 'Rs ${_group(v.round())}';

/// 12,345.00
String money2(num v) {
  final cents = (v * 100).round();
  final whole = cents ~/ 100;
  final frac = (cents % 100).abs();
  final sign = cents < 0 && whole == 0 ? '-' : '';
  return '$sign${_group(whole)}.${frac.toString().padLeft(2, '0')}';
}

/// 2 instead of 2.0, 1.5 stays 1.5
String qty(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2).replaceAll(RegExp(r'0$'), '');

String pad2(int n) => n.toString().padLeft(2, '0');

/// 2026-12-03
String isoDate(DateTime d) => '${d.year}-${pad2(d.month)}-${pad2(d.day)}';

String todayIso() => isoDate(DateTime.now());

String addDaysIso(String iso, int days) => isoDate(DateTime.parse(iso).add(Duration(days: days)));

/// 3 Dec 2026
String niceDate(String? iso) {
  if (iso == null || iso.length < 10) return '-';
  final d = DateTime.parse(iso.substring(0, 10));
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// 3 Dec
String shortDate(String iso) {
  final d = DateTime.parse(iso.substring(0, 10));
  return '${d.day} ${_months[d.month - 1]}';
}

/// Mon
String dayName(String iso) => _days[DateTime.parse(iso.substring(0, 10)).weekday - 1];

/// 3 Dec 14:05 in the phone's time zone
String whenText(String? timestamp) {
  if (timestamp == null || timestamp.isEmpty) return '';
  final d = DateTime.tryParse(timestamp)?.toLocal();
  if (d == null) return timestamp;
  return '${d.day} ${_months[d.month - 1]} ${pad2(d.hour)}:${pad2(d.minute)}';
}

String nowStamp() => DateTime.now().toUtc().toIso8601String();

/// "HH:mm" + hours -> end time "HH:mm"
String endTime(String start, num hours) {
  final parts = start.split(':');
  final mins = int.parse(parts[0]) * 60 + int.parse(parts[1]) + (hours * 60).round();
  return '${pad2((mins ~/ 60) % 24)}:${pad2(mins % 60)}';
}

String firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

String initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
  return words.map((w) => w[0].toUpperCase()).join();
}
