import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

void main() {
  final morning = readMusicXml(
    File('../cantus_core/example/morning.musicxml').readAsStringSync(),
  );
  final organ = morning.voices.singleWhere((v) => v.part == 'POrg');
  final lead = morning.voices.first;

  test('independent visible, solo, volume and lyric selections in a chord', () {
    final control = CantusController(morning)
      ..followVoice = lead
      ..setVisible(organ, false)
      ..setSolo(organ, true);
    // Keep the three simultaneous piano attacks below the limiter.
    final r = CantusRenderer(control, ambience: 0, masterGain: .35);
    expect(r.audibleNotes.first.program, 20);
    expect(r.audibleNotes.where((n) => n.startFrame == 0), hasLength(3));
    expect(control.at(Duration.zero).lyrics.single.note.voice, lead);
    final full = r.open().read(5000);
    expect(full.any((s) => s.abs() > .01), isTrue);
    control.setVolume(organ, .5);
    final half = r.open().read(5000);
    for (int i = 0; i < half.length; i += 29) {
      expect(half[i], closeTo(full[i] * .5, .000001));
    }
    control.setSolo(lead, true);
    expect(r.audibleNotes.map((n) => n.voice).toSet(), {lead, organ});
    control.setMuted(organ, true);
    expect(r.audibleNotes.map((n) => n.voice).toSet(), {lead});
    control.setMuted(lead, true);
    expect(r.open().read(1024).every((s) => s == 0), isTrue);
  });

  test(
    'tempo changes affect duration while speed and pitch remain independent',
    () {
      final score = readMusicXml('''<score-partwise><part id="P"><measure>
      <attributes><divisions>2</divisions><transpose><chromatic>-2</chromatic></transpose></attributes>
      <sound tempo="60"><offset>2</offset></sound>
      <note><pitch><step>B</step><octave>4</octave></pitch><duration>6</duration></note>
      </measure></part></score-partwise>''');
      final control = CantusController(score);
      final r = CantusRenderer(control, sampleRate: 24000, ambience: 0);
      final fast = r.withSettings(speed: 2);
      final high = fast.withSettings(transpose: 12);
      expect(r.notes.single.hz, 440);
      expect(r.notes.single.endFrame, 60000);
      expect(fast.notes.single.endFrame, 30000);
      expect(high.notes.single.hz, 880);
      expect(high.frameCount, fast.frameCount);
      expect(fast.open().read(12000), orderedEquals(r.open().read(12000)));
      // Check the actual fundamental in the output, independently of the schedule.
      double power(CantusRenderer renderer, int hz) {
        final pcm = renderer.open().read(12000);
        double a = 0, b = 0;
        for (int i = 0; i < 12000; i++) {
          final phase = 2 * math.pi * hz * i / 24000;
          a += pcm[2 * i] * math.sin(phase);
          b += pcm[2 * i] * math.cos(phase);
        }
        return a * a + b * b;
      }

      expect(power(r, 440), greaterThan(power(r, 445) * 10));
      expect(power(high, 880), greaterThan(power(high, 440) * 50));
    },
  );

  test(
    'written dynamics, note override and MIDI volume and pan reach the mix',
    () {
      final s = readMusicXml('''<score-partwise>
      <part-list><score-part id="P"><part-name>Keys</part-name>
        <midi-instrument id="A"><midi-program>20</midi-program><volume>50</volume><pan>-90</pan></midi-instrument>
      </score-part></part-list>
      <part id="P"><measure><attributes><divisions>1</divisions></attributes>
        <sound dynamics="80"/>
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>1</duration></note>
        <note dynamics="100"><pitch><step>A</step><octave>4</octave></pitch><duration>1</duration></note>
      </measure><measure>
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>1</duration></note>
      </measure></part></score-partwise>''');
      final r = CantusRenderer(CantusController(s), ambience: 0);
      expect(r.notes.map((n) => n.velocity), [72, 90, 72]);
      expect(r.notes.every((n) => n.program == 20), isTrue);
      final samples = r.open().read(4000);
      expect(samples.any((s) => s != 0), isTrue);
      for (int i = 1; i < samples.length; i += 2) {
        expect(samples[i], 0);
      }
      final selected = CantusController(
        s,
        plan: PerformancePlan([const PerformanceSection(1, 2, verse: '1')]),
      );
      expect(CantusRenderer(selected).notes.single.velocity, 72);
    },
  );

  test('same-tick voice dynamics follow the part defaults in source order', () {
    final parts = List.generate(
      20,
      (i) =>
          '''
        <part id="P$i"><measure>
          <attributes><divisions>1</divisions></attributes>
          <sound dynamics="60"/>
          <direction><direction-type><dynamics><f/></dynamics></direction-type>
            <voice>1</voice><sound dynamics="100"/></direction>
          <note><pitch><step>A</step><octave>4</octave></pitch>
            <duration>1</duration><voice>1</voice></note>
        </measure></part>''',
    );
    final score = readMusicXml(
      '<score-partwise>${parts.join()}</score-partwise>',
    );
    final r = CantusRenderer(CantusController(score));
    expect(r.notes.map((n) => n.velocity), List.filled(parts.length, 90));
  });

  test(
    'local PCM samples honor root, looping, voice program and random access',
    () {
      final patch = SampleInstrument(
        Float32List.fromList([1, 0, -1, 0]),
        sampleRate: 48000,
        rootHz: 220,
        loopStart: 0,
      );
      final mono = Float64List(5);
      patch.render(mono, 48000, 440, 1, 71);
      expect(mono, orderedEquals([-1, 1, -1, 1, -1]));
      final control = CantusController(morning)..setSolo(lead, true);
      final muted = SampleInstrument(
        Float32List(2),
        sampleRate: 24000,
        rootHz: 440,
      );
      final r = CantusRenderer(
        control,
        programs: {lead: 4},
        bank: InstrumentBank(programs: {4: muted}),
      );
      expect(r.audibleNotes.first.program, 4);
      expect(r.open().read(2400).every((s) => s == 0), isTrue);
    },
  );

  test('invalid rates, patches and positions fail before starting audio', () {
    final c = CantusController(morning);
    expect(() => CantusRenderer(c, sampleRate: 0), throwsRangeError);
    expect(() => CantusRenderer(c, speed: 0), throwsArgumentError);
    expect(
      () => CantusRenderer(c, masterGain: double.infinity),
      throwsArgumentError,
    );
    expect(() => CantusRenderer(c, programs: {lead: 129}), throwsRangeError);
    for (final program in [0, 129]) {
      expect(
        () => InstrumentBank(programs: {program: const Piano()}),
        throwsRangeError,
      );
    }
    expect(
      () => SampleInstrument(Float32List(0), sampleRate: 1, rootHz: 1),
      throwsArgumentError,
    );
    final r = CantusRenderer(c);
    expect(() => r.open(startFrame: -1), throwsRangeError);
    final eof = r.open(startFrame: r.frameCount);
    expect(eof.read(0), isEmpty);
    expect(() => eof.read(1), throwsRangeError);
  });
}
