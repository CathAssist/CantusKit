part of '../cantus_jianpu.dart';

/// Paint one measured group. Consumers with a custom scroll view can reuse
/// the same system and hit testing as [JianpuView].
class JianpuSystemPainter extends CustomPainter {
  const JianpuSystemPainter(this.system);
  final JianpuSystem system;

  @override
  void paint(Canvas canvas, Size size) {
    final fonts = system._fonts;
    final em = fonts.em;
    final ink = Paint()..color = fonts.style.ink;
    final pen = Paint()
      ..color = ink.color
      ..style = PaintingStyle.stroke;

    void stroke(double x, double y, double x2, double y2, double weight) {
      pen.strokeWidth = weight * em;
      canvas.drawLine(Offset(x, y), Offset(x2, y2), pen);
    }

    for (final label in system._labels) {
      _center(
        canvas,
        label.center,
        label.text,
        label.style,
        label.width,
        ellipsis: true,
      );
    }

    for (final b in system._bars) {
      final x = b.x;
      final isFinal = system._final && b == system._bars.last;
      final heavy = isFinal || b.repeatStart || b.repeatEnd;
      for (final y in system._rows) {
        void vertical(double d, double w) =>
            stroke(x + d * em, y - em * .48, x + d * em, y + em * .48, w);
        vertical(0, heavy ? .115 : .065);
        if (isFinal || b.repeatEnd) vertical(-.18, .05);
        if (b.repeatStart) vertical(.18, .05);
        for (final side in [if (b.repeatEnd) -1, if (b.repeatStart) 1]) {
          for (final delta in [-.16, .16]) {
            canvas.drawCircle(
              Offset(x + side * .37 * em, y + delta * em),
              em * .065,
              ink,
            );
          }
        }
      }
    }
    if (system._rows.length > 1) {
      final x = system._gutter;
      final first = system._rows.first - .48 * em;
      final last = system._rows.last + .48 * em;
      stroke(x, first, x, last, .04);
      stroke(x - .22 * em, first, x - .22 * em, last, .13);
      for (final (y, s) in [(first, -1), (last, 1)]) {
        final path = Path()
          ..moveTo(x - .28 * em, y)
          ..quadraticBezierTo(x, y, x + .13 * em, y + s * .16 * em)
          ..quadraticBezierTo(
            x,
            y - s * .06 * em,
            x - .28 * em,
            y - s * .06 * em,
          )
          ..close();
        canvas.drawPath(path, ink);
      }
    }
    for (final line in system._beams) {
      stroke(line.x, line.y, line.end, line.y, .057);
    }
    for (final hit in system.hits) {
      _paintHit(canvas, fonts, hit);
    }
    for (final arc in system._arcs) {
      final line = arc.line;
      final a = line.x, b = line.end, y = line.y;
      final w = b - a;
      final height = math.min(.38 * em, w * .24);
      final count = arc.count;
      final gap = count == null
          ? 0.0
          : math.min(w * .35, em * (.1 + .28 * count.length));
      final radius = math.min((w / 2 - gap) * .96, em * .84);
      final path = Path();
      if (arc.left) {
        path.moveTo(a, y);
        path.cubicTo(
          a + radius * .24,
          y - height * .85,
          a + radius * .59,
          y - height,
          a + radius,
          y - height,
        );
      } else {
        path.moveTo(a, y - height);
      }
      if (count != null) {
        final mid = (a + b) / 2;
        path.lineTo(mid - gap, y - height);
        path.moveTo(mid + gap, y - height);
        _center(
          canvas,
          Offset(mid, y - height),
          count,
          fonts.index,
          double.infinity,
        );
      }
      path.lineTo(arc.right ? b - radius : b, y - height);
      if (arc.right) {
        path.cubicTo(
          b - radius * .59,
          y - height,
          b - radius * .24,
          y - height * .85,
          b,
          y,
        );
      }
      pen.strokeWidth = em * .058;
      canvas.drawPath(path, pen);
    }
  }

  @override
  bool shouldRepaint(JianpuSystemPainter oldDelegate) =>
      system != oldDelegate.system;
}

void _center(
  Canvas canvas,
  Offset center,
  String text,
  TextStyle style,
  double width, {
  bool ellipsis = false,
}) {
  final painter = _textPainter(text, style, width, ellipsis: ellipsis);
  painter.paint(canvas, center - painter.size.center(Offset.zero));
  painter.dispose();
}

void _paintHit(Canvas canvas, _Fonts fonts, JianpuHit hit, [Color? color]) {
  final em = fonts.em;
  final c = hit.rect.center;
  final s = hit.symbol;
  if (s == null) {
    _center(
      canvas,
      c,
      hit.note.lyrics[hit.lyricLine]!.text,
      fonts.lyric.copyWith(color: color),
      hit.rect.width + .01,
    );
    return;
  }
  final ink = Paint()..color = color ?? fonts.style.ink;
  if (s.digit == '–') {
    canvas.drawRect(
      Rect.fromCenter(center: c, width: em * .52, height: em * .082),
      ink,
    );
    return;
  }
  _center(
    canvas,
    c,
    s.digit,
    fonts.digit.copyWith(color: color),
    double.infinity,
  );
  for (int i = 0; i < s.octave.abs(); i++) {
    final offset = .61 + (s.octave < 0 ? s.lines * .14 : 0) + .205 * i;
    canvas.drawCircle(
      c.translate(0, -s.octave.sign * em * offset),
      em * .078,
      ink,
    );
  }
  for (int i = 0; i < s.dots; i++) {
    canvas.drawCircle(
      c.translate(em * (.43 + .245 * i), em * .21),
      em * .083,
      ink,
    );
  }
  for (int i = 0; i < s.accidental.length; i++) {
    _accidental(
      canvas,
      c.translate(-em * (.495 + .4 * i), -em * .16),
      em,
      s.accidental[i],
      ink.color,
    );
  }
}

// Draw the signs as paths so they work even without a music font.
void _accidental(
  Canvas canvas,
  Offset center,
  double em,
  String sign,
  Color color,
) {
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.scale(em);
  final pen = Paint()
    ..color = color
    ..style = PaintingStyle.stroke;
  void stroke(double x, double y, double u, double v, double width) {
    pen.strokeWidth = width;
    canvas.drawLine(Offset(x, y), Offset(u, v), pen);
  }

  switch (sign) {
    case '♯':
      for (final offset in [-.075, .075]) {
        stroke(offset, -.31 - offset * .24, offset, .31 - offset * .24, .037);
      }
      for (final offset in [-.108, .108]) {
        stroke(-.166, offset + .05, .166, offset - .05, .078);
      }
    case '♮':
      stroke(-.093, -.33, -.093, .16, .04);
      stroke(.093, -.16, .093, .33, .04);
      for (final offset in [-.11, .11]) {
        stroke(-.11, offset + .035, .11, offset - .035, .077);
      }
    case '♭':
      stroke(-.09, -.36, -.09, .23, .043);
      final path = Path()
        ..moveTo(-.09, .01)
        ..cubicTo(.15, -.22, .3, .04, -.09, .23);
      pen.strokeWidth = .06;
      canvas.drawPath(path, pen);
  }
  canvas.restore();
}

class _PlayingPainter extends CustomPainter {
  _PlayingPainter(this.system, this.timeline, this.position)
    : super(repaint: position);
  final JianpuSystem system;
  final Timeline timeline;
  final ValueListenable<Duration> position;

  @override
  void paint(Canvas canvas, Size size) {
    final active = timeline.activeAt(position.value);
    final ids = {for (final e in active) e.note.id};
    final words = {
      for (final e in active) (e.lyricSourceId, timeline.lyricLineOf(e)),
    };
    final fonts = system._fonts;
    final color = fonts.style.highlight;
    final wash = Paint()..color = color.withValues(alpha: .12);
    for (final hit in system.hits) {
      if (hit.symbol == null
          ? !words.contains((hit.note.id, hit.lyricLine))
          : !ids.contains(hit.note.id)) {
        continue;
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(hit.rect, Radius.circular(fonts.em * .16)),
        wash,
      );
      _paintHit(canvas, fonts, hit, color);
    }
  }

  @override
  bool shouldRepaint(_PlayingPainter oldDelegate) =>
      oldDelegate.system != system ||
      oldDelegate.timeline != timeline ||
      oldDelegate.position != position;
}
