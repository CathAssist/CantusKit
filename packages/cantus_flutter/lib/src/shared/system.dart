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
    Occurrence? leading;
    for (final event in timeline.eventsInMeasure(measure)) {
      // A lyric starts on its first highlighted grace. Noteheads still
      // seek to their own attacks, including the delayed principal note.
      if (event.note.id != note.id) {
        if (lyricLine != null &&
            event.note.length == 0 &&
            event.note.start == note.start &&
            event.lyricSourceId == note.id &&
            timeline.lyricLineOf(event) == lyricLine &&
            leading?.pass != event.pass) {
          leading = event;
        }
        continue;
      }
      if (lyricLine != null && timeline.lyricLineOf(event) != lyricLine) {
        continue;
      }
      final start = leading?.pass == event.pass ? leading!.start : event.start;
      if (start <= near && near < event.end) return start;
      if (best == null || (start - near).abs() < (best - near).abs()) {
        best = start;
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

// Share one selection across all mounted rows. A lyric can start on a
// different row from its current note, so keep both kinds of source ID.
class _Selection {
  _Selection(Timeline timeline, List<Occurrence> events)
    : notes = {for (final e in events) e.note.id},
      words = {
        for (final e in events)
          if (e.lyricSourceId != null)
            (e.lyricSourceId, timeline.lyricLineOf(e)),
      };
  final Set<String> notes;
  final Set<(String?, String?)> words;
}

class HighlightClock extends ValueNotifier<Duration> {
  HighlightClock(this.timeline, this.clock) : super(clock.value) {
    _refresh(value);
    clock.addListener(_update);
  }

  final Timeline timeline;
  final ValueListenable<Duration> clock;
  List<Occurrence>? _active;
  _Selection? _selection;
  _Selection get _current => _selection ??= _Selection(timeline, _active!);
  late Duration _from;
  Duration? _until;

  void _update() {
    final at = clock.value;
    // No allocations or timeline queries before the next attack or release.
    // A seek before the sampled interval always takes the full path.
    if (at >= _from && (_until == null || at < _until!)) return;
    _refresh(at);
  }

  void _refresh(Duration at) {
    final active = timeline.activeAt(at);
    final events = timeline.events;
    var lo = 0, hi = events.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (events[mid].start <= at) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    var next = lo == events.length ? null : events[lo].start;
    for (final e in active) {
      if (next == null || e.end < next) next = e.end;
    }
    _from = at;
    _until = next;
    if (listEquals(_active, active)) return;
    _active = active;
    _selection = null;
    value = at;
  }

  @override
  void dispose() {
    clock.removeListener(_update);
    super.dispose();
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
    final clock = position;
    final active = clock is HighlightClock && clock.timeline == timeline
        ? clock._current
        : _Selection(timeline, timeline.activeAt(clock.value));
    for (final hit in system.hits) {
      final line = hit.lyricLine;
      final selected = line == null
          ? active.notes.contains(hit.note.id)
          : active.words.contains((hit.note.id, line));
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
