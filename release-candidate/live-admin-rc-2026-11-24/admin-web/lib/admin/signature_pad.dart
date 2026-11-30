import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import 'admin_ui.dart';

/// A signature = a list of pen strokes drawn on a fixed 600 x 160 canvas.
/// It is stored as a tiny JSON string in users/{uid}.signature, so no image upload is needed.
class SignatureData {
  static const double w = 600, h = 160;
  final List<List<Offset>> strokes;
  const SignatureData(this.strokes);

  bool get isEmpty => strokes.every((s) => s.isEmpty);

  String toJson() => jsonEncode({
        'w': w.toInt(),
        'h': h.toInt(),
        's': [
          for (final s in strokes)
            [
              for (final p in s) ...[p.dx.round(), p.dy.round()]
            ]
        ],
      });

  static SignatureData? parse(String? json) {
    if (json == null || json.isEmpty) return null;
    try {
      final m = jsonDecode(json);
      if (m is! Map || m['s'] is! List) return null;
      final strokes = <List<Offset>>[];
      for (final s in m['s'] as List) {
        if (s is! List) continue;
        final pts = <Offset>[];
        for (var i = 0; i + 1 < s.length; i += 2) {
          final x = s[i], y = s[i + 1];
          if (x is num && y is num) pts.add(Offset(x.toDouble(), y.toDouble()));
        }
        if (pts.isNotEmpty) strokes.add(pts);
      }
      return strokes.isEmpty ? null : SignatureData(strokes);
    } catch (_) {
      return null;
    }
  }
}

class _SignaturePainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final double strokeDesign; // pen width in 600-wide design units
  const _SignaturePainter(this.strokes, this.strokeDesign);

  @override
  void paint(Canvas canvas, Size size) {
    final k = min(size.width / SignatureData.w, size.height / SignatureData.h);
    final dx = (size.width - SignatureData.w * k) / 2;
    final dy = (size.height - SignatureData.h * k) / 2;
    Offset map(Offset p) => Offset(dx + p.dx * k, dy + p.dy * k);

    final line = Paint()
      ..color = const Color(0xFF1F2937)
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.0, strokeDesign * k)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dot = Paint()..color = const Color(0xFF1F2937);

    for (final s in strokes) {
      if (s.isEmpty) continue;
      if (s.length == 1) {
        canvas.drawCircle(map(s.first), max(0.8, strokeDesign * k / 2), dot);
        continue;
      }
      final path = Path()..moveTo(map(s.first).dx, map(s.first).dy);
      for (final p in s.skip(1)) {
        final q = map(p);
        path.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter old) => true;
}

/// Shows a saved signature (e.g. on the receipt or in Settings).
class SignatureView extends StatelessWidget {
  final SignatureData data;
  final double height;
  final double strokeDesign;
  const SignatureView(
      {super.key, required this.data, this.height = 60, this.strokeDesign = 4});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child:
          CustomPaint(painter: _SignaturePainter(data.strokes, strokeDesign)),
    );
  }
}

class SignaturePadController extends ChangeNotifier {
  final List<List<Offset>> strokes = [];
  bool get isEmpty => strokes.isEmpty;

  void clear() {
    strokes.clear();
    notifyListeners();
  }

  void changed() => notifyListeners();
}

/// Draw with a finger or the mouse.
class SignaturePad extends StatelessWidget {
  final SignaturePadController controller;
  const SignaturePad({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, cons) {
      final width = cons.maxWidth;
      final height = width * SignatureData.h / SignatureData.w;
      final k = SignatureData.w / width; // screen px -> design units

      Offset toDesign(Offset p) => Offset(
          (p.dx * k).clamp(0.0, SignatureData.w).toDouble(),
          (p.dy * k).clamp(0.0, SignatureData.h).toDouble());

      return SizedBox(
        width: width,
        height: height,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) => ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: CustomPaint(
              foregroundPainter: DashedBorderPainter(),
              child: Container(
                color: const Color(0xFFFCFCFC),
                child: MouseRegion(
                  cursor: SystemMouseCursors.precise,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) {
                      controller.strokes.add([toDesign(d.localPosition)]);
                      controller.changed();
                    },
                    onPanUpdate: (d) {
                      if (controller.strokes.isEmpty) return;
                      final cur = controller.strokes.last;
                      final p = toDesign(d.localPosition);
                      if ((p - cur.last).distance < 2.5) return;
                      cur.add(p);
                      controller.changed();
                    },
                    onTapUp: (d) {
                      controller.strokes.add([toDesign(d.localPosition)]);
                      controller.changed();
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (controller.isEmpty)
                          const Center(
                              child: Text('Sign here with your finger or mouse',
                                  style: TextStyle(
                                      fontSize: 12.5, color: Colors.black38))),
                        CustomPaint(
                            painter:
                                _SignaturePainter(controller.strokes, 3.6)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
