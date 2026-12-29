import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/widgets.dart';

import 'canvas.dart';
import 'layout.dart';

// SMuFL specifies four staff spaces per em. Align the glyph's baseline
// directly to its staff position, independently of platform line metrics.
class MusicGlyphs {
  MusicGlyphs(this.canvas, this.unit, this.color);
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

  void dispose() {
    for (final p in _cache.values) {
      p.dispose();
    }
  }
}

// Ink bounds of the bundled Bravura glyphs in staff spaces (250 units).
// top is the distance from the alphabetic baseline to the upper ink edge.
typedef _Glyph = ({int code, double width, double height, double top});

_Glyph _glyph(NoteMark mark) {
  final (code, width, height, top) = switch (mark.kind) {
    NoteMarkKind.tremolo1 => (0xe220, 300, 187, 94),
    NoteMarkKind.tremolo2 => (0xe221, 300, 374, 187),
    NoteMarkKind.tremolo3 => (0xe222, 300, 558, 278),
    NoteMarkKind.staccato => (0xe4a2, 84, 84, 84),
    NoteMarkKind.accent => (0xe4a0, 339, 244, 245),
    NoteMarkKind.tenuto => (0xe4a4, 339, 48, 48),
    NoteMarkKind.breathMark => (0xe4ce, 152, 249, 251),
    NoteMarkKind.fermata => (0xe4c0, 608, 332, 329),
    NoteMarkKind.veryShortFermata => (0xe4c2, 726, 449, 449),
    NoteMarkKind.shortFermata => (0xe4c4, 604, 341, 341),
    NoteMarkKind.longFermata => (0xe4c6, 603, 334, 333),
    NoteMarkKind.veryLongFermata => (0xe4c8, 715, 408, 408),
    NoteMarkKind.trill => (0xe566, 521, 400, 390),
    NoteMarkKind.turn => (0xe567, 460, 218, 218),
    NoteMarkKind.invertedTurn => (0xe568, 460, 218, 218),
    NoteMarkKind.invertedMordent => (0xe56c, 725, 245, 245),
    NoteMarkKind.mordent => (0xe56d, 728, 392, 319),
  };
  final inverted = mark.below && code >= 0xe4a0 && code < 0xe4ce;
  return (
    code: inverted ? code + 1 : code,
    width: width / 250,
    height: height / 250,
    top: inverted ? 0 : top / 250,
  );
}

/// Each chord shares one stack. Repeated marks on its heads print once.
class MarkStack {
  static const gap = .32;
  final _marks = <NoteMark, _Glyph>{};
  double halfWidth = 0, above = 0, below = 0;

  int? stemTremolo;
  void add(List<NoteMark> marks, {bool onStem = false}) {
    for (final mark in marks) {
      if (_marks.containsKey(mark)) continue;
      final g = _glyph(mark);
      if (onStem && g.code >= 0xe220 && g.code <= 0xe222) {
        stemTremolo = g.code;
        halfWidth = math.max(halfWidth, 1.3);
        continue;
      }
      _marks[mark] = g;
      halfWidth = math.max(halfWidth, g.width / 2 + .15);
      if (mark.below) {
        below += g.height + gap;
      } else {
        above += g.height + gap;
      }
    }
  }

  void place(
    double x,
    double upper,
    double lower,
    double unit,
    void Function(int, double, double, double) draw,
  ) {
    _marks.forEach((mark, g) {
      final y = mark.below
          ? lower + gap * unit
          : upper - (g.height + gap) * unit;
      // Bravura tremolo glyphs are centered on their stem.
      final centered = g.code >= 0xe220 && g.code <= 0xe222;
      draw(
        g.code,
        centered ? x : x - g.width * unit / 2,
        y + g.top * unit,
        unit,
      );
      if (mark.below) {
        lower = y + g.height * unit;
      } else {
        upper = y;
      }
    });
  }
}
