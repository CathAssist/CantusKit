import 'package:flutter/widgets.dart';

/// Static score drawing in logical pixels, with the origin at top left.
/// Text is already laid out. Music glyphs use their alphabetic baseline.
abstract interface class ScoreCanvas {
  void save();
  void restore();
  void translate(double x, double y);
  void scale(double factor);
  void drawRect(Rect rect, Paint paint);
  void drawRRect(RRect rect, Paint paint);
  void drawCircle(Offset center, double radius, Paint paint);
  void drawLine(Offset start, Offset end, Paint paint);
  void drawPath(ScorePath path, Paint paint);
  void drawText(TextPainter painter, Offset origin);
}

/// Retain the original Bezier controls for targets without Flutter paths.
class ScorePath {
  final _commands = <void Function(_Sink)>[];
  double _x = 0, _y = 0;

  void addRect(Rect rect) => _commands.add((s) => s.addRect(rect));
  void moveTo(double x, double y) {
    _commands.add((s) => s.moveTo(x, y));
    _x = x;
    _y = y;
  }

  void lineTo(double x, double y) {
    _commands.add((s) => s.lineTo(x, y));
    _x = x;
    _y = y;
  }

  void quadraticBezierTo(double u, double v, double x, double y) => cubicTo(
    (_x + 2 * u) / 3,
    (_y + 2 * v) / 3,
    (x + 2 * u) / 3,
    (y + 2 * v) / 3,
    x,
    y,
  );
  void cubicTo(double a, double b, double c, double d, double x, double y) {
    _commands.add((s) => s.cubicTo(a, b, c, d, x, y));
    _x = x;
    _y = y;
  }

  void close() => _commands.add((s) => s.close());

  void replay({
    required void Function(Rect) addRect,
    required void Function(double, double) moveTo,
    required void Function(double, double) lineTo,
    required void Function(double, double, double, double, double, double)
    cubicTo,
    required VoidCallback close,
  }) {
    final sink = (
      addRect: addRect,
      moveTo: moveTo,
      lineTo: lineTo,
      cubicTo: cubicTo,
      close: close,
    );
    for (final command in _commands) {
      command(sink);
    }
  }
}

typedef _Sink = ({
  void Function(Rect) addRect,
  void Function(double, double) moveTo,
  void Function(double, double) lineTo,
  void Function(double, double, double, double, double, double) cubicTo,
  VoidCallback close,
});

class FlutterScoreCanvas implements ScoreCanvas {
  FlutterScoreCanvas(this.canvas);
  final Canvas canvas;
  @override
  void save() => canvas.save();
  @override
  void restore() => canvas.restore();
  @override
  void translate(double x, double y) => canvas.translate(x, y);
  @override
  void scale(double factor) => canvas.scale(factor);
  @override
  void drawRect(Rect rect, Paint paint) => canvas.drawRect(rect, paint);
  @override
  void drawRRect(RRect rect, Paint paint) => canvas.drawRRect(rect, paint);
  @override
  void drawCircle(Offset center, double radius, Paint paint) =>
      canvas.drawCircle(center, radius, paint);
  @override
  void drawLine(Offset start, Offset end, Paint paint) =>
      canvas.drawLine(start, end, paint);
  @override
  void drawPath(ScorePath path, Paint paint) {
    final p = Path();
    path.replay(
      addRect: p.addRect,
      moveTo: p.moveTo,
      lineTo: p.lineTo,
      cubicTo: p.cubicTo,
      close: p.close,
    );
    canvas.drawPath(p, paint);
  }

  @override
  void drawText(TextPainter painter, Offset origin) =>
      painter.paint(canvas, origin);
}
