import 'dart:io';
import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_synthesis.dart';
import 'package:test/test.dart';

double _peak(Iterable<double> samples) =>
    samples.fold(0.0, (peak, x) => math.max(peak, x.abs()));

void main() {
  final score = readMusicXml(
    File('../cantus_core/example/choir.musicxml').readAsStringSync(),
  );

  test('one dry pulse per beat across changes of tempo, repeats and speed', () {
    final control = CantusController(score);
    for (final voice in score.voices) {
      control.setMuted(voice, true);
    }
    control.setSolo(score.voices.first, true);
    final r = CantusRenderer(control, sampleRate: 22050, ambience: 1);
    expect(r.metronomeGain, 0);
    expect(_peak(r.open().read(1000)), 0);
    r.metronomeGain = 1;
    final strong = r.open().read(1000);
    final weak = r.open(startFrame: 11025).read(1000);
    expect(_peak(weak), greaterThan(.1));
    expect(_peak(strong), greaterThan(_peak(weak)));
    expect(r.audibleNotes, isEmpty);
    for (final speed in [1.0, 1.3, 2.0]) {
      final fast = r.withSettings(speed: speed, transpose: 7);
      expect(fast.metronomeGain, 1);
      final pcm = fast.open().read(fast.frameCount);
      var cursor = 0;
      for (final offset in [0, 5000]) {
        for (final ms in [0, 500, 1000, 1500, 2000, 2750, 3500, 4250]) {
          final start = ((offset + ms) * 22.05 / speed).round() * 2;
          expect(_peak(pcm.sublist(cursor, start)), 0);
          final expected = ms == 0 || ms == 2000 ? strong : weak;
          cursor = start + expected.length;
          expect(pcm.sublist(start, cursor), orderedEquals(expected));
        }
      }
      expect(_peak(pcm.skip(cursor)), 0);
    }
  });

  test('free verses have no clicks, including seeks and D.C. returns', () {
    final s = readMusicXml(
      File('../../testdata/support/free_time.musicxml').readAsStringSync(),
    );
    final control = CantusController(s);
    for (final v in s.voices) {
      control.setMuted(v, true);
    }
    for (final speed in [1.0, 1.3]) {
      final r = CantusRenderer(
        control,
        sampleRate: 8000,
        speed: speed,
        metronomeGain: 1,
      );
      final pcm = r.open().read(r.frameCount);
      for (final v in control.timeline.visits) {
        final start = r.frameAt(v.start);
        final end = r.frameAt(v.end);
        final samples = pcm.sublist(start * 2, end * 2);
        if (s.measures[v.measure].freeTime) {
          expect(_peak(samples), 0);
          expect(_peak(r.open(startFrame: start).read(end - start)), 0);
        } else {
          expect(_peak(samples.take(400)), greaterThan(.1));
        }
      }
    }
  });

  test('only a free-time boundary cuts short a metronome click', () {
    const staff = (part: 'P', staff: '1');
    final s = Score(100, 1, [
      Measure(1, 120, []),
      Measure(1, 120, []),
      Measure(
        100,
        120,
        [],
        staves: const {staff: StaffAttributes(freeTime: true)},
      ),
    ]);
    final r = CantusRenderer(
      CantusController(s),
      sampleRate: 8000,
      metronomeGain: 1,
    );
    final pcm = r.open().read(500);
    expect(_peak(pcm.take(80)), greaterThan(.1));
    // At frame 40 the second click starts at zero, but the first one
    // should still be sounding. Both must stop at frame 80.
    final reference = CantusRenderer(
      CantusController(Score(100, 1, [Measure(100, 120, [])])),
      sampleRate: 8000,
      metronomeGain: 1,
    );
    expect(pcm[80], reference.open(startFrame: 40).read(1).first);
    expect(_peak(pcm.skip(160)), 0);
    expect(_peak(r.open(startFrame: 80).read(400)), 0);
  });

  test('gain, seeks and block boundaries preserve click phase and master', () {
    final control = CantusController(Score(1, 1, [Measure(4, 120, [])]));
    final r = CantusRenderer(control, sampleRate: 8000, metronomeGain: 1);
    final original = r.open().read(4500);
    final reader = r.open();
    expect([
      ...reader.read(53),
      ...reader.read(4000),
      ...reader.read(447),
    ], orderedEquals(original));
    expect(
      r.open(startFrame: 4053).read(447),
      orderedEquals(original.skip(8106)),
    );
    final half = r.withSettings(metronomeGain: .5);
    expect(half.open().read(4500), orderedEquals(original.map((x) => x / 2)));
    final silent = CantusRenderer(control, masterGain: 0, metronomeGain: 1);
    expect(_peak(silent.open().read(1000)), 0);
    for (final gain in [-.1, 1.1, double.nan, double.infinity]) {
      expect(() => r.metronomeGain = gain, throwsArgumentError);
    }
    expect(r.metronomeGain, 1);
    r.metronomeGain = 0;
    expect(_peak(reader.read(4000)), 0);
  });

  test('mixing adds one centered click and leaves the score untouched', () {
    final control = CantusController(score);
    final r = CantusRenderer(control, sampleRate: 8000, masterGain: .25);
    final original = r.open().read(4000);
    r.metronomeGain = .5;
    final mix = r.open().read(4000);
    expect(mix.take(500), isNot(orderedEquals(original.take(500))));
    expect(mix.skip(800), orderedEquals(original.skip(800)));
    for (var i = 0; i < 800; i += 2) {
      expect(mix[i] - original[i], closeTo(mix[i + 1] - original[i + 1], 1e-6));
    }
    r.metronomeGain = 0;
    expect(r.open().read(4000), orderedEquals(original));
  });
}
