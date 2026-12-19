import 'package:flutter/material.dart';
import 'ui.dart';

const _green = Color(0xFF12724A);

class TrendChart extends StatelessWidget {
  const TrendChart(this.saved, this.spent, this.months, {super.key});
  final List<int> saved, spent;
  final List<DateTime> months;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final names = tr('Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec', 'Ene Peb Mar Abr May Hun Hul Ago Set Okt Nob Dis').split(' ');
    Widget dot(Color c, String t) => Row(children: [Icon(Icons.circle, size: 10, color: c), const SizedBox(width: 4), Text(t, style: const TextStyle(fontSize: 12)), const SizedBox(width: 16)]);
    return Column(children: [
      SizedBox(height: 170, width: double.infinity,
          child: CustomPaint(painter: _Painter(saved, spent, [for (final m in months) names[m.month - 1]], s))),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [dot(_green, tr('Savings', 'Ipon')), dot(s.error, tr('Spending', 'Gastos'))]),
    ]);
  }
}

class _Painter extends CustomPainter {
  _Painter(this.a, this.b, this.labels, this.s);
  final List<int> a, b;
  final List<String> labels;
  final ColorScheme s;

  @override
  void paint(Canvas c, Size size) {
    final h = size.height - 22, w = size.width;
    var top = 1;
    for (final v in [...a, ...b]) {
      if (v > top) top = v;
    }
    Offset pt(int i, int v) => Offset(w * (i + .5) / a.length, h - (h - 8) * (v < 0 ? 0 : v) / top);
    final grid = Paint()..color = s.outlineVariant;
    for (final f in [0.0, .5, 1.0]) {
      c.drawLine(Offset(0, h - (h - 8) * f), Offset(w, h - (h - 8) * f), grid);
    }
    void line(List<int> v, Color col) {
      final path = Path()..moveTo(pt(0, v[0]).dx, pt(0, v[0]).dy);
      for (var i = 1; i < v.length; i++) {
        path.lineTo(pt(i, v[i]).dx, pt(i, v[i]).dy);
      }
      c.drawPath(path, Paint()..color = col..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round);
      for (var i = 0; i < v.length; i++) {
        c.drawCircle(pt(i, v[i]), 4, Paint()..color = col);
      }
    }
    line(a, _green);
    line(b, s.error);
    for (var i = 0; i < labels.length; i++) {
      final t = TextPainter(text: TextSpan(text: labels[i], style: TextStyle(fontSize: 11, color: s.onSurfaceVariant)), textDirection: TextDirection.ltr)..layout();
      t.paint(c, Offset(pt(i, 0).dx - t.width / 2, h + 4));
    }
  }

  @override
  bool shouldRepaint(_Painter o) => true;
}
