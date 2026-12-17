/// Numbered notation for Flutter. All positions refer to the written score.
library;

import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../shared/cache.dart';
import '../shared/canvas.dart';
import '../shared/harmony.dart';
import '../shared/header.dart';
import '../shared/layout.dart';
import '../shared/links.dart';
import '../shared/lyrics.dart';
import '../shared/marks.dart';
import '../shared/reflow.dart';
import '../shared/system.dart';
import '../shared/view.dart';

part 'notation.dart';
part 'layout.dart';
part 'system.dart';
part 'painter.dart';
part 'view.dart';

/// Default sizes are logical pixels. The view's scale changes the notation
/// size and reflows measures, keeping the screen width fixed.
@immutable
class JianpuStyle implements ScoreTypography {
  const JianpuStyle({
    this.size = 20,
    this.octaveShift = 0,
    this.noteFamily,
    this.lyricFamily,
    this.showHarmonies = true,
    this.ink = const Color(0xff17202a),
    this.lyricInk = const Color(0xff283039),
    this.secondary = const Color(0xff52616c),
    this.highlight = const Color(0xff186235),
    this.playhead = const Color(0xff56bf42),
  }) : assert(size > 0);

  final double size;

  /// Octaves added to printed pitches only. Playback and staff notation
  /// always use the original score. The supported range is −9 to 9.
  final int octaveShift;
  @override
  final String? noteFamily;
  @override
  final String? lyricFamily;
  @override
  final Color ink;
  final Color lyricInk;
  @override
  final Color secondary;
  final Color highlight;

  /// Tint for the current measure and the vertical playback cursor.
  final Color playhead;

  /// Show chord symbols from the visible source parts above each system.
  final bool showHarmonies;
}

/// Each tone in a chord has a separate target. Continuations carry the
/// original note ID and their own tick within the measure.
@immutable
class JianpuHit extends ScoreHit {
  const JianpuHit._(
    super.rect,
    super.note,
    super.measure,
    super.tick, {
    this.symbol,
    super.lyricLine,
  });

  final JianpuSymbol? symbol;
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
