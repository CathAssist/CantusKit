import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

// A host instrument must be called on every read, even when it delegates
// to the same built-in patch and the request is repeated.
final class _Patch implements PlaybackInstrument {
  _Patch(this.instrument);
  final PlaybackInstrument instrument;
  int calls = 0;

  @override
  void render(
    Float64List mono,
    int sampleRate,
    double hz,
    int offset,
    int velocity,
  ) {
    calls++;
    instrument.render(mono, sampleRate, hz, offset, velocity);
  }
}

double _error(List<double> a, List<double> b) {
  expect(a.length, b.length);
  var peak = 0.0;
  for (var i = 0; i < a.length; i++) {
    peak = math.max(peak, (a[i] - b[i]).abs());
  }
  return peak;
}

void main() {
  final score = readMusicXml(
    File('../cantus_core/example/morning.musicxml').readAsStringSync(),
  );

  test('aligned double lanes match scalar synthesis at arbitrary offsets', () {
    for (final instrument in [const Piano(), const PipeOrgan()]) {
      for (final rate in [8000, 44100, 48000, 96000, 192000]) {
        for (final hz in [27.5, 220.0, 331.7, rate / 8]) {
          final block = Float64List(1024);
          final scalar = Float64List(1025);
          instrument.render(block, rate, hz, 119, 91);
          instrument.render(scalar, rate, hz, 119, 91);
          expect(
            _error(block, scalar.sublist(0, block.length)),
            lessThan(1e-7),
          );
        }
      }
    }
  });

  test('read boundaries, fresh rooms, and independent readers agree', () {
    for (final rate in [8000, 44100, 48000, 192000]) {
      final renderer = CantusRenderer(
        CantusController(score),
        sampleRate: rate,
      );
      final a = renderer.open(startFrame: 123);
      final b = renderer.open(startFrame: 123);
      final total = rate ~/ 3;
      final delay = (.0179 * rate).round();
      final block = a.read(total);
      final split = <double>[];
      for (final n in [0, 1, delay - 1, 511, 1024, 5]) {
        split.addAll(b.read(n));
      }
      split.addAll(b.read(123 + total - b.frame));
      expect(_error(block, split), lessThan(1e-7));
      block.fillRange(0, block.length, 0);
      expect(_error(renderer.open(startFrame: 123).read(total), split), 0);
    }
  });

  test('seeking after tone cache eviction preserves phase and pan', () {
    final sustained = readMusicXml('''<score-partwise>
      <part-list><score-part id="P"><part-name>Organ</part-name>
        <midi-instrument id="O"><midi-program>20</midi-program><pan>-90</pan></midi-instrument>
      </score-part></part-list>
      <part id="P"><measure><attributes><divisions>1</divisions></attributes>
        <sound tempo="60"/>
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>48</duration></note>
      </measure></part></score-partwise>''');
    final renderer = CantusRenderer(CantusController(sustained), ambience: 0);
    // Cross a page boundary and save the original output. Touch more than
    // 16 MiB of distinct samples without holding the whole waveform.
    const start = 1000;
    final original = renderer.open(startFrame: start).read(720);
    expect(original.any((s) => s.abs() > .01), isTrue);
    for (var i = 1; i < original.length; i += 2) {
      expect(original[i], 0);
    }
    for (var frame = 2048; frame < renderer.frameCount; frame += 1024) {
      renderer.open(startFrame: frame).read(1);
    }
    expect(renderer.open(startFrame: start).read(720), orderedEquals(original));
  });

  test('mix changes and seeks agree with uncached host instruments', () {
    final controller = CantusController(score);
    final piano = _Patch(const Piano()), organ = _Patch(const PipeOrgan());
    final normal = CantusRenderer(controller);
    final reference = CantusRenderer(
      controller,
      bank: InstrumentBank(fallback: piano, programs: {1: piano, 20: organ}),
    );
    final lead = score.voices.first;
    for (final start in [0, 17021, 32500, 0, 17021, 32500]) {
      final muted = controller.isMuted(lead);
      controller.setMuted(lead, !muted);
      controller.setVolume(score.voices.last, muted ? .25 : 1);
      final a = normal.open(startFrame: start);
      final b = reference.open(startFrame: start);
      final count = piano.calls + organ.calls;
      for (final n in [115, 711, 1025, 1957]) {
        expect(_error(a.read(n), b.read(n)), lessThan(1e-5));
      }
      expect(piano.calls + organ.calls, greaterThan(count));
    }
  });
}
