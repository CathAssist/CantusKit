import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

import '../../../testdata/support/reference_midi.dart';

const _prefix = '../../testdata/victory/我已经战胜了世界中文版合唱谱';

// Observed differences from the supplied performance, for comparison only.
// (one-based bar, MIDI tick within bar, pitch). Keep duplicates significant.
// The Sibelius export changes voices on ties and has non-adjacent tie ends.
const _extra = {
  'P1': [
    (30, 0, 62),
    (36, 0, 64),
    (48, 0, 60),
    (49, 0, 60),
    (50, 0, 60),
    (80, 0, 64),
    (83, 2400, 65),
    (86, 1440, 60),
    (89, 2880, 60),
    (90, 0, 60),
    (90, 3360, 60),
    (91, 0, 60),
    (114, 0, 63),
    (115, 0, 63),
    (116, 0, 63),
    (117, 0, 63),
  ],
  'P2': [
    (31, 0, 43),
    (35, 1440, 55),
    (42, 1440, 57),
    (46, 0, 48),
    (47, 0, 48),
    (48, 0, 48),
    (48, 2400, 52),
    (49, 0, 48),
    (75, 0, 55),
    (89, 2880, 48),
    (90, 0, 48),
    (91, 0, 48),
    (116, 3360, 51),
    (120, 0, 51),
    (121, 0, 63),
  ],
};

void main() {
  final midi = ReferenceMidi(File('$_prefix.mid'));
  final source = File('$_prefix.musicxml').readAsStringSync();
  final score = readMusicXml(source);
  final controller = CantusController(score);
  final timeline = controller.timeline;

  test('matching the MIDI tempos aligns the last release before bar 122', () {
    expect(midi.ppq, 960);
    expect(midi.tracks.map((t) => t.length), [537, 550]);
    expect(midi.tempos, {
      0: 600000,
      376320: 857142,
      433920: 952380,
      449280: 952380,
    });
    final lastOff = midi.tracks
        .expand((t) => t)
        .map((n) => n.end)
        .reduce((a, b) => a > b ? a : b);
    expect(lastOff, 480 * midi.ppq);
    final changes = midi.tempos.keys.toList();
    var weightedTicks = 0;
    for (final (i, start) in changes.indexed) {
      final end = i + 1 == changes.length ? lastOff : changes[i + 1];
      weightedTicks += (end - start) * midi.tempos[start]!;
    }
    final micros = (weightedTicks / midi.ppq).round();
    expect(micros, 313295160);

    // The XML has no initial tempo or numeric value for Meno mosso.
    // Supply both in memory, leaving the reference file untouched.
    final adjusted = source.replaceFirstMapped(
      RegExp(r'<measure number="114"[^>]*>'),
      (match) => '${match[0]}<sound tempo="63"/>',
    );
    final timed = Timeline(readMusicXml(adjusted, defaultTempo: 100));
    final release = timed.soundingNotes
        .map((n) => n.end)
        .reduce((a, b) => a > b ? a : b);
    expect(release, timed.visits.last.start);
    expect(release.inMicroseconds, closeTo(micros, 100));
    expect(timed.duration, const Duration(microseconds: 316152381));
    expect(
      timed.soundingNotes.map((n) => n.attack.note.id),
      orderedEquals(timeline.soundingNotes.map((n) => n.attack.note.id)),
    );

    // The MIDI specifies Bright Piano (zero-based 1). The MusicXML has
    // a virtual name but no midi-program, so the default piano is used.
    expect(midi.tracks.expand((t) => t).map((n) => n.program), everyElement(1));
    expect(
      score.parts.values.map((p) => p.instruments.values.single.program),
      everyElement(isNull),
    );
  });

  test('all 1087 MIDI attacks occur on the correct track and beat', () {
    final renderer = CantusRenderer(controller);
    // Convert actual PCM frames back to beats, independently of the MIDI
    // clock. The XML runs at the default 120, then 70 from bar 99.
    int tick(int frame) {
      final seconds = frame / renderer.sampleRate;
      final quarters = seconds < 196
          ? 2 * seconds
          : 392 + (seconds - 196) * 70 / 60;
      return (quarters * midi.ppq).round();
    }

    expect(tick(renderer.frameCount), 483 * midi.ppq);
    for (final (i, track) in midi.tracks.indexed) {
      final part = 'P${i + 1}';
      final notes = renderer.audibleNotes.where((n) => n.voice.part == part);
      final starts = [for (final n in notes) (tick(n.startFrame), n.midi)];
      final ends = [for (final n in notes) (tick(n.endFrame), n.midi)];
      // A unison has no voice identity in the MIDI. Compare key-down and
      // key-up independently, consuming each reference event only once.
      var releases = 0;
      for (final n in track) {
        final pitch = n.pitch.toDouble();
        expect(
          starts.remove((n.start, pitch)),
          isTrue,
          reason: '$part missing $n',
        );
        if (ends.remove((n.end, pitch))) releases++;
      }
      // Allow known differences to disappear, never allow new ones.
      final known = [
        for (final (bar, offset, pitch) in _extra[part]!)
          (
            midi.ppq * (bar < 118 ? (bar - 1) * 4 : 468 + (bar - 118) * 3) +
                offset,
            pitch.toDouble(),
          ),
      ];
      final unexpected = starts.where((note) => !known.remove(note)).toList();
      expect(unexpected, isEmpty, reason: 'additional attacks in $part');
      expect(releases, greaterThanOrEqualTo(i == 0 ? 423 : 478));
      print(
        '$part: ${track.length} MIDI starts, ${starts.length} additional, '
        '$releases exact note-offs',
      );
    }
  });

  for (final (rate, speed) in [(48000, 1.0), (44100, 1.25)]) {
    test('audio boundaries and choral rests at $rate Hz, $speed×', () {
      final renderer = CantusRenderer(
        controller,
        sampleRate: rate,
        speed: speed,
      );
      int frame(Duration t) =>
          (t.inMicroseconds * rate / (1000000 * speed)).round();
      expect(renderer.frameCount, frame(const Duration(seconds: 274)));
      for (final e in timeline.events) {
        expect(renderer.positionAt(frame(e.start)), e.start);
        expect(renderer.positionAt(frame(e.end)), e.end);
      }
      for (final bar in [1, 6, 51, 92, 122]) {
        final at = timeline.visits[bar - 1].start;
        expect(controller.at(at).audible, isEmpty, reason: 'bar $bar');
        // Let the preceding piano notes decay before sampling the rest.
        final start = frame(at) + rate ~/ 2;
        expect(
          renderer.open(startFrame: start).read(1024).every((v) => v == 0),
          isTrue,
          reason: 'bar $bar',
        );
      }
      for (final bar in [2, 59, 99, 118, 121]) {
        final start = frame(timeline.visits[bar - 1].start);
        expect(
          renderer
              .open(startFrame: start)
              .read(1024)
              .any((v) => v.abs() > 1e-4),
          isTrue,
          reason: 'bar $bar',
        );
      }
    });
  }
}
