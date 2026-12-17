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
class StaffStyle implements ScoreTypography {
  const StaffStyle({
    this.space = 8.25,
    this.lyricFamily,
    this.showHarmonies = true,
    this.noteFamily,
    this.ink = const Color(0xff17202a),
    this.lyricInk = const Color(0xff283039),
    this.secondary = const Color(0xff52616c),
    this.highlight = const Color(0xff186235),
    this.playhead = const Color(0xff56bf42),
  }) : assert(space > 0);

  final double space;
  @override
  final String? lyricFamily;
  @override
  final String? noteFamily;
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
  });
  final StaffSymbol? symbol;
}

/// Use the same controller, timeline and playback position as the numbered
/// view. Visibility never changes the performance or selects a soloist.
class StaffView extends ScoreViewport<StaffHit, StaffSystem> {
  const StaffView({
    super.key,
    required super.score,
    super.voices,
    this.lyricMode = JianpuLyricMode.automatic,
    this.lyricVoice,
    this.style = const StaffStyle(),
    super.scale,
    super.onScaleChanged,
    super.onTap,
    super.onMeasureTap,
    super.timeline,
    super.position,
    super.followPlayback,
    super.padding,
    super.scrollController,
    super.showHeader,
  });
  final JianpuLyricMode lyricMode;

  /// Optional visible singing voice to follow for shared or automatic lyrics.
  final Voice? lyricVoice;
  final StaffStyle style;

  @override
  Object get layoutOptions => (lyricMode, lyricVoice, style);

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
