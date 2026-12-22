import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Full-screen signature pad. Returns a PNG data URL, or null if cancelled.
class SignatureScreen extends StatefulWidget {
  const SignatureScreen({super.key, required this.name, required this.jobLabel});
  final String name;
  final String jobLabel;

  @override
  State<SignatureScreen> createState() => _SignatureScreenState();
}

class _SignatureScreenState extends State<SignatureScreen> {
  final List<List<Offset>> _strokes = [];
  Size _size = Size.zero;
  bool _saving = false;

  Future<void> _save() async {
    if (_strokes.every((s) => s.length < 2)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ask the customer to sign in the box')));
      return;
    }
    setState(() => _saving = true);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & _size, Paint()..color = Colors.white);
    _SignaturePainter.paintStrokes(canvas, _strokes);
    final image = await recorder.endRecording().toImage(_size.width.ceil(), _size.height.ceil());
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (!mounted || png == null) return;
    Navigator.pop(context, 'data:image/png;base64,${base64Encode(png.buffer.asUint8List())}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customer signature'),
        actions: [
          TextButton(onPressed: () => setState(_strokes.clear), child: const Text('Clear')),
          TextButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text('${widget.name} signs to accept the work on ${widget.jobLabel} and the condition of the vehicle.'),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(8)),
            child: ClipRect(
              child: LayoutBuilder(builder: (context, constraints) {
                _size = Size(constraints.maxWidth, constraints.maxHeight);
                return GestureDetector(
                  onPanStart: (d) => setState(() => _strokes.add([d.localPosition])),
                  onPanUpdate: (d) => setState(() => _strokes.last.add(d.localPosition)),
                  child: CustomPaint(painter: _SignaturePainter(_strokes), size: Size.infinite),
                );
              }),
            ),
          ),
        ),
      ]),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes);
  final List<List<Offset>> strokes;

  static void paintStrokes(Canvas canvas, List<List<Offset>> strokes) {
    final paint = Paint()
      ..color = const Color(0xFF10202A)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length < 2) continue;
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (final p in s.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) => paintStrokes(canvas, strokes);

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
