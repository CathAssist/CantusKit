part of 'timeline.dart';

/// Resolve only measures containing grace notes. Durations are taken from
/// the performed interval (after tempo changes), never from the score cursor.
final class _GraceTiming {
  final starts = <String, Duration>{};
  final ends = <String, Duration>{};
  final hosts = <String, ScoreNote>{};
  final ordered = <ScoreNote>[];

  _GraceTiming(
    Score score,
    Measure bar,
    _MeasureClock clock,
    int pass,
    int index,
  ) {
    final groups = <(Voice, int), List<ScoreNote>>{};
    final attacks = <(Voice, int), List<ScoreNote>>{};
    final releases = <(Voice, int), List<ScoreNote>>{};
    final order = <String, int>{};
    for (final note in bar.notes) {
      if (score.notation[note.id]?.passes?.contains(pass) == false) continue;
      order[note.id] = ordered.length;
      ordered.add(note);
      final onset = (note.voice, note.start);
      if (note.length == 0) {
        (groups[onset] ??= []).add(note);
      } else {
        (attacks[onset] ??= []).add(note);
        (releases[(note.voice, note.start + note.length)] ??= []).add(note);
      }
    }

    for (final entry in groups.entries) {
      final key = entry.key;
      final grace = entry.value;
      final previous = releases[key];
      final following = attacks[key];
      Never fail(String reason) => throw UnsupportedError(
        '${key.$1.part}/$index: Grace ${grace.first.id}: $reason',
      );
      final slices = <List<ScoreNote>>[];
      final before = <double>{}, after = <double>{};
      for (final note in grace) {
        final detail = score.notation[note.id];
        final mark = detail?.grace;
        if (mark == null) fail('missing notation');
        if (mark.stealPrevious != null) before.add(mark.stealPrevious!);
        if (mark.stealFollowing != null) after.add(mark.stealFollowing!);
        if (detail!.chordRootId == null) {
          slices.add([note]);
        } else {
          if (slices.isEmpty || slices.last.first.id != detail.chordRootId) {
            fail('missing chord root');
          }
          slices.last.add(note);
        }
      }
      if (before.length > 1 || after.length > 1) {
        fail('conflicting percentages');
      }
      final at = clock.at(key.$2);
      int borrow(List<ScoreNote>? donors, double? percent) {
        if (percent == 0) return 0;
        if (donors == null) fail('no adjacent note in this voice and measure');
        // Move all pitches of a chord together, keeping the shortest alive.
        final available = donors
            .map(
              (n) => (clock.at(n.start + n.length) - clock.at(n.start))
                  .inMicroseconds,
            )
            .reduce(math.min);
        if (percent != null) return (available * percent / 100).round();
        return math.min(available ~/ 4, slices.length * 60000);
      }

      final automatic = before.isEmpty && after.isEmpty;
      final left = automatic && following == null
          ? borrow(previous, null)
          : borrow(previous, before.firstOrNull ?? 0);
      final right = automatic && following != null
          ? borrow(following, null)
          : borrow(following, after.firstOrNull ?? 0);
      final span = left + right;
      if (span < slices.length) fail('insufficient duration');
      Duration boundary(int i) =>
          at +
          Duration(microseconds: (span * i / slices.length).round() - left);
      if (left > 0) {
        for (final n in previous!) {
          ends[n.id] = boundary(0);
        }
      }
      if (right > 0) {
        for (final n in following!) {
          starts[n.id] = boundary(slices.length);
        }
      }
      for (final (i, slice) in slices.indexed) {
        for (final note in slice) {
          starts[note.id] = boundary(i);
          ends[note.id] = boundary(i + 1);
        }
        // As on a regular chord, only the root carries an implicit lyric.
        if (left == 0) hosts[slice.first.id] = following!.first;
      }
    }
    Duration start(ScoreNote n) => starts[n.id] ?? clock.at(n.start);
    for (final n in ordered) {
      if (start(n) >= (ends[n.id] ?? clock.at(n.start + n.length))) {
        throw UnsupportedError(
          '${n.voice.part}/$index: No time left for ${n.id}',
        );
      }
    }
    // Delayed main notes may now fall after an attack in a different voice.
    ordered.sort((a, b) {
      final cmp = start(a).compareTo(start(b));
      return cmp == 0 ? order[a.id]!.compareTo(order[b.id]!) : cmp;
    });
  }
}
