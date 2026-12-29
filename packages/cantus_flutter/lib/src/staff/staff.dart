/// Reflowable staff notation. One rehearsal staff per selected score voice.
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

/// [space] is the distance between adjacent staff lines in logical pixels.
/// The included music font is independent of the host's text fonts.
@immutable
class StaffStyle extends ScoreStyle {
  const StaffStyle({
    this.space = 8.25,
    super.noteFamily,
    super.lyricFamily,
    super.ink,
    super.lyricInk,
    super.secondary,
    super.highlight,
    super.playhead,
    super.showHarmonies,
  }) : assert(space > 0);

  final double space;
}

/// Written position in half-spaces from the bottom line (0), or null for
/// a rest. An accidental of 0 means a printed natural, null means no sign.
typedef StaffSymbol = ({
  int? step,
  String type,
  int dots,
  int? accidental,
  bool? stemUp,
  bool beamed,
});

/// A single notehead, rest or written lyric. Coordinates are local to
/// [StaffSystem]. Chord tones have separate targets and source IDs.
@immutable
class StaffHit extends ScoreHit {
  const StaffHit._(
    super.rect,
    super.note,
    super.measure,
    super.tick, {
    this.symbol,
    super.lyricLine,
    TextAlign align = TextAlign.center,
  }) : _align = align;
  final StaffSymbol? symbol;
  final TextAlign _align;
}

/// Use the same controller, timeline and playback position as the numbered
/// view. Visibility never changes the performance or selects a soloist.
class StaffView extends ScoreViewport<StaffHit, StaffSystem> {
  const StaffView({
    super.key,
    required super.score,
    super.voices,
    super.lyricMode,
    super.lyricVoice,
    this.style = const StaffStyle(),
    super.scale,
    super.onScaleChanged,
    super.onTap,
    super.onMeasureTap,
    super.layoutErrorBuilder,
    super.timeline,
    super.position,
    super.followPlayback,
    super.padding,
    super.scrollController,
    super.showHeader,
  });

  @override
  final StaffStyle style;

  @override
  List<StaffSystem> buildSystems(double width, Set<Voice>? voices) =>
      StaffLayout(
        score,
        width: width,
        voices: voices,
        lyricMode: lyricMode,
        lyricVoice: lyricVoice,
        style: style,
        scale: scale,
      ).systems;

  @override
  ScoreHeader header(double width) => ScoreHeader(score, style, width);

  @override
  CustomPainter painter(StaffSystem system) =>
      StaffSystemPainter._cached(system);

  @override
  CustomPainter highlight(
    StaffSystem system,
    Timeline timeline,
    ValueListenable<Duration> position,
  ) => _PlayingPainter(system, timeline, position);
}
