import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'harmony.dart';

/// A written note, rest, or a specific verse at that note.
@immutable
abstract class ScoreHit {
  const ScoreHit(
    this.rect,
    this.note,
    this.measure,
    this.tick, {
    this.lyricLine,
  });

  /// Local to the system, in logical pixels.
  final Rect rect;
  final ScoreNote note;
  final int measure;
  final int tick;
  final String? lyricLine;

  /// Locate this written note in a performance, preferring the visit nearest
  /// [near]. Tapping a verse outside the plan has no playback destination.
  Duration? positionIn(Timeline timeline, {Duration near = Duration.zero}) {
    Duration? best;
    for (final event in timeline.eventsInMeasure(measure)) {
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

/// Measured bounds and selection are shared by both score notations.
abstract class ScoreSystem<H extends ScoreHit> {
  ScoreSystem(this.harmonies);
  final List<HarmonyLabel> harmonies;
  Size get size;
  int get firstMeasure;
  int get lastMeasure;
  int get firstTick;
  int get lastTick;
  double get hitPadding;
  List<H> get hits;

  /// Prefer the printed bounds. Use the nearest center in the touch padding.
  H? hitTest(Offset point) {
    H? best;
    var distance = double.infinity;
    for (final hit in hits) {
      if (hit.rect.contains(point)) return hit;
      if (!hit.rect.inflate(hitPadding).contains(point)) continue;
      final d = (point - hit.rect.center).distanceSquared;
      if (d < distance) {
        distance = d;
        best = hit;
      }
    }
    return best;
  }
}

abstract class PlayingPainter<H extends ScoreHit, S extends ScoreSystem<H>>
    extends CustomPainter {
  PlayingPainter(this.system, this.timeline, this.position)
    : super(repaint: position);
  final S system;
  final Timeline timeline;
  final ValueListenable<Duration> position;

  @override
  void paint(Canvas canvas, Size size) {
    final active = timeline.activeAt(position.value);
    final ids = {for (final e in active) e.note.id};
    final words = {
      for (final e in active) (e.lyricSourceId, timeline.lyricLineOf(e)),
    };
    for (final hit in system.hits) {
      final line = hit.lyricLine;
      final selected = line == null
          ? ids.contains(hit.note.id)
          : words.contains((hit.note.id, line));
      if (selected) paintHit(canvas, hit);
    }
  }

  void paintHit(Canvas canvas, H hit);

  @override
  bool shouldRepaint(PlayingPainter<H, S> oldDelegate) =>
      oldDelegate.system != system ||
      oldDelegate.timeline != timeline ||
      oldDelegate.position != position;
}
