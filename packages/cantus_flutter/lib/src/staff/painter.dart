part of 'staff.dart';

/// Draws the static contents of one staff system, with no playback state.
class StaffSystemPainter extends CustomPainter {
  const StaffSystemPainter(this.system) : _cached = false;
  const StaffSystemPainter._cached(this.system) : _cached = true;
  final bool _cached;
  final StaffSystem system;

  @override
  void paint(Canvas canvas, Size size) {
    if (_cached) {
      ScoreRenderCache.instance.paint(system, canvas, _draw);
    } else {
      _draw(canvas);
    }
  }

  void _draw(Canvas canvas) => draw(FlutterScoreCanvas(canvas));

  /// Draw without the screen cache or playback overlays.
  void draw(ScoreCanvas canvas) {
    paintHarmonies(canvas, system.harmonies);
    final unit = system._unit;
    final ink = Paint()..color = system._style.ink;
    final music = _Music(canvas, unit, ink.color);
    for (final row in system._rows) {
      canvas.save();
      canvas.scale(unit);
      canvas.translate(0, row.y);
      canvas.drawPath(row.rules, ink);
      for (final shape in row.shapes) {
        canvas.drawPath(shape, ink);
      }
      canvas.restore();
      final shift = Offset(0, row.y);
      for (final mark in row.marks) {
        music.glyph(mark.code, (mark.origin + shift) * unit, mark.scale);
      }
      for (final label in row.labels) {
        paintScoreText(
          canvas,
          (label.center + shift) * unit,
          label.text,
          label.style,
          label.width * unit + .1,
          ellipsis: true,
        );
      }
    }
    for (final hit in system.hits) {
      music.hit(system, hit);
    }
    music.dispose();
  }

  @override
  bool shouldRepaint(StaffSystemPainter oldDelegate) =>
      oldDelegate.system != system;
}

// SMuFL specifies four staff spaces per em. Align the glyph's baseline
// directly to its staff position, independently of platform line metrics.
class _Music {
  _Music(this.canvas, this.unit, this.color);
  final ScoreCanvas canvas;
  final double unit;
  final Color color;
  final _cache = <(int, double), TextPainter>{};
  void glyph(int code, Offset origin, double scale) {
    final p = _cache.putIfAbsent(
      (code, scale),
      () => scoreTextPainter(
        String.fromCharCode(code),
        TextStyle(
          fontFamily: 'Bravura',
          package: 'cantus_flutter',
          fontSize: unit * 4 * scale,
          color: color,
        ),
        double.infinity,
      ),
    );
    canvas.drawText(
      p,
      origin.translate(
        0,
        -p.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
  }

  void hit(StaffSystem system, StaffHit hit, {bool active = false}) {
    final symbol = hit.symbol;
    if (symbol != null) {
      glyph(
        _glyph(symbol),
        hit.rect.centerLeft,
        hit.note.length == 0 ? _graceScale : 1,
      );
    } else {
      paintScoreText(
        canvas,
        hit.rect.center,
        hit.note.lyrics[hit.lyricLine]!.text,
        active ? system._lyrics.copyWith(color: color) : system._lyrics,
        hit.rect.width + .1,
      );
    }
  }

  void dispose() {
    for (final p in _cache.values) {
      p.dispose();
    }
  }
}

class _PlayingPainter extends PlayingPainter<StaffHit, StaffSystem> {
  _PlayingPainter(super.system, super.timeline, super.position);

  @override
  void paintHit(Canvas canvas, StaffHit hit) {
    final color = system._style.highlight, unit = system._unit;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        hit.rect.inflate(unit * .18),
        Radius.circular(unit * .36),
      ),
      Paint()
        ..color = color.withValues(alpha: hit.lyricLine == null ? .05 : .18),
    );
    final music = _Music(FlutterScoreCanvas(canvas), unit, color);
    music.hit(system, hit, active: true);
    music.dispose();
  }
}
