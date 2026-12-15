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
    for (final tone in BuiltInTone.values) {
      final instrument = tone.instrument;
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

  test(
    'the default bank has distinct, seekable tones and allows overrides',
    () {
      final bank = InstrumentBank();
      expect(BuiltInTone.values, [BuiltInTone.piano, BuiltInTone.choir]);
      expect(bank.programs.keys, [1, 53]);
      expect(bank[53], isA<SampledChoir>());
      for (final id in [3, 5, 11, 20, 25, 47, 49, 54, 55, 74, 90, 128]) {
        expect(bank[id], isA<Piano>());
        expect(BuiltInTone.fromProgram(id), isNull);
      }
      final custom = _Patch(const Piano());
      expect(InstrumentBank(programs: {74: custom})[74], same(custom));

      final others = <Float64List>[];
      for (final tone in BuiltInTone.values) {
        expect(BuiltInTone.fromProgram(tone.program), tone);
        final patch = bank[tone.program];
        expect(patch, same(tone.instrument));
        final full = Float64List(8192);
        final slice = Float64List(1536);
        patch.render(full, 22050, 440, 0, 72);
        patch.render(slice, 22050, 440, 4261, 72);
        expect(
          _error(slice, full.sublist(4261, 4261 + slice.length)),
          lessThan(1e-6),
        );
        expect(slice.any((x) => x.abs() > .03), isTrue, reason: tone.name);
        for (final other in others) {
          expect(_error(full, other), greaterThan(.1), reason: tone.name);
        }
        others.add(full);
      }
    },
  );

  test('sampled choir resumes during both attack and sustain', () {
    final choir = BuiltInTone.choir.instrument;
    for (final rate in [8000, 44100, 48000]) {
      final note = Float64List(rate * 2);
      choir.render(note, rate, 196, 0, 75);
      for (final start in [17, rate ~/ 10, rate + 129]) {
        final slice = Float64List(1024);
        choir.render(slice, rate, 196, start, 75);
        expect(slice, orderedEquals(note.sublist(start, start + slice.length)));
      }
    }
  });

  test('piano and choir on one pitch stay independent when soloed', () {
    final unison = readMusicXml('''<score-partwise>
      <part id="P"><measure><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice></note>
        <backup><duration>2</duration></backup>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><voice>2</voice></note>
      </measure></part></score-partwise>''');
    final control = CantusController(unison);
    final programs = {unison.voices.first: 1, unison.voices.last: 53};
    final mixed = CantusRenderer(control, programs: programs);
    for (final voice in unison.voices) {
      control.setSolo(voice, true);
      final isolated = CantusRenderer(
        control,
        programs: {voice: programs[voice]!},
      );
      final actual = mixed.open(startFrame: 1261).read(8000);
      final expected = isolated.open(startFrame: 1261).read(8000);
      expect(_error(actual, expected), lessThan(1e-5));
      control.setSolo(voice, false);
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
      <part-list><score-part id="P"><part-name>Piano</part-name>
        <midi-instrument id="O"><midi-program>1</midi-program><pan>-90</pan></midi-instrument>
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
    final piano = _Patch(const Piano());
    final normal = CantusRenderer(controller);
    final reference = CantusRenderer(
      controller,
      bank: InstrumentBank(programs: {20: piano}),
    );
    final lead = score.voices.first;
    for (final start in [0, 17021, 32500, 0, 17021, 32500]) {
      final muted = controller.isMuted(lead);
      controller.setMuted(lead, !muted);
      controller.setVolume(score.voices.last, muted ? .25 : 1);
      final a = normal.open(startFrame: start);
      final b = reference.open(startFrame: start);
      final count = piano.calls;
      for (final n in [115, 711, 1025, 1957]) {
        expect(_error(a.read(n), b.read(n)), lessThan(1e-5));
      }
      expect(piano.calls, greaterThan(count));
    }
  });
}
