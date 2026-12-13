/// Numbered notation for Flutter. All positions refer to the written score.
library;

import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

part 'src/notation.dart';
part 'src/layout.dart';
part 'src/system.dart';
part 'src/painter.dart';
part 'src/view.dart';

/// Default sizes are logical pixels. The view's scale changes the notation
/// size and reflows measures, keeping the screen width fixed.
@immutable
class JianpuStyle {
  const JianpuStyle({
    this.size = 20,
    this.noteFamily,
    this.lyricFamily,
    this.ink = const Color(0xff17202a),
    this.lyricInk = const Color(0xff283039),
    this.secondary = const Color(0xff52616c),
    this.highlight = const Color(0xff117c75),
  }) : assert(size > 0);

  final double size;
  final String? noteFamily;
  final String? lyricFamily;
  final Color ink;
  final Color lyricInk;
  final Color secondary;
  final Color highlight;
}

/// Each tone in a chord has a separate target. Continuations carry the
/// original note ID and their own tick within the measure.
@immutable
class JianpuHit {
  const JianpuHit._(
    this.rect,
    this.note,
    this.measure,
    this.tick, {
    this.symbol,
    this.lyricLine,
  });

  /// Local to the system, in logical pixels.
  final Rect rect;
  final ScoreNote note;
  final int measure;
  final int tick;
  final JianpuSymbol? symbol;
  final String? lyricLine;

  /// Locate this written note in a performance, preferring the visit nearest
  /// [near]. Tapping a verse outside the plan has no playback destination.
  Duration? positionIn(Timeline timeline, {Duration near = Duration.zero}) {
    Duration? best;
    for (final event in timeline.events) {
      if (event.note.id != note.id) continue;
      if (lyricLine != null && timeline.lyricLineOf(event) != lyricLine) {
        continue;
      }
      if (event.start <= near && near < event.end) return event.start;
      if (best == null || (event.start - near).abs() < (best - near).abs()) {
        best = event.start;
      }
    }
    return best;
  }
}

class _Fonts {
  _Fonts(this.style, this.em);
  final JianpuStyle style;
  final double em;

  late final digit = TextStyle(
    fontSize: em,
    fontFamily: style.noteFamily,
    height: 1,
    fontWeight: FontWeight.w600,
    color: style.ink,
  );
  late final lyric = TextStyle(
    fontSize: em * .8,
    fontFamily: style.lyricFamily,
    height: 1.16,
    color: style.lyricInk,
  );
  late final name = digit.copyWith(fontSize: em * .68, color: style.secondary);
  late final index = digit.copyWith(
    fontSize: em * .55,
    color: style.secondary,
    fontWeight: FontWeight.w500,
  );
  late final mark = digit.copyWith(fontSize: em * .7);
}

TextPainter _textPainter(
  String value,
  TextStyle style,
  double width, {
  bool ellipsis = false,
}) => TextPainter(
  text: TextSpan(text: value, style: style),
  textDirection: TextDirection.ltr,
  textAlign: TextAlign.center,
  maxLines: ellipsis ? 1 : null,
  ellipsis: ellipsis ? '…' : null,
)..layout(maxWidth: width);
