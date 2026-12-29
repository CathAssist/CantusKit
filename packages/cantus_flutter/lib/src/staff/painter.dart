part of 'staff.dart';

/// Draws the static contents of one staff system, with no playback state.
class StaffSystemPainter extends SystemPainter<StaffSystem> {
  const StaffSystemPainter(super.system);
  const StaffSystemPainter._cached(super.system) : super.cached();

  /// Draw without the screen cache or playback overlays.
  @override
  void draw(ScoreCanvas canvas) {
    paintEndings(canvas, system._endings);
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
}

class _Music extends MusicGlyphs {
  _Music(super.canvas, super.unit, super.color);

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
        align: hit._align,
      );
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
