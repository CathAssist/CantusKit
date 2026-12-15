import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_synthesis.dart';
import 'package:test/test.dart';

void main() {
  const choir = SampledChoir();

  test('all 15 stereo pairs sustain and agree with the mono fold-down', () {
    for (var key = 39; key <= 81; key += 3) {
      final hz = 440 * math.pow(2, (key - 69) / 12).toDouble();
      final left = Float64List(512);
      final right = Float64List(512);
      final mono = Float64List(512);
      const offset = 44100 * 12 + 109;
      choir.renderStereo(left, right, 44100, hz, offset);
      choir.render(mono, 44100, hz, offset, 80);
      expect(left.any((x) => x.abs() > .05), isTrue);
      expect(right.any((x) => x.abs() > .05), isTrue);
      expect(left, isNot(orderedEquals(right)));
      expect(
        mono,
        orderedEquals(List.generate(512, (i) => (left[i] + right[i]) / 2)),
      );
    }
  });

  test('the C4 loop returns to the authored start, including after seeking', () {
    // Root 60 with +12 cents correction gives one source frame per output frame.
    final root = 440 * math.pow(2, (60 - 69 - .12) / 12).toDouble();
    const start = 41654, end = 81848;
    final seam = Float64List(256);
    final head = Float64List(128);
    final later = Float64List(256);
    choir.render(seam, 32000, root, end - 128, 80);
    choir.render(head, 32000, root, start, 80);
    choir.render(later, 32000, root, end - 128 + 7 * (end - start), 80);
    expect(seam.sublist(128), orderedEquals(head));
    expect(later, orderedEquals(seam));
    expect((seam[128] - seam[127]).abs(), lessThan(.2));
  });

  test('large stereo reads match split reads through loops and release', () {
    final score = readMusicXml('''<score-partwise>
      <part id="P"><measure><attributes><divisions>1</divisions></attributes>
        <sound tempo="60"/>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>5</duration></note>
        <note><chord/><pitch><step>G</step><octave>4</octave></pitch><duration>5</duration></note>
        <note><rest/><duration>2</duration></note>
      </measure></part></score-partwise>''');
    final renderer = CantusRenderer(
      CantusController(score),
      programs: {score.voices.single: BuiltInTone.choir.program},
      sampleRate: 22050,
      ambience: 0,
    );
    final full = renderer.open().read(renderer.frameCount);
    final split = renderer.open();
    while (split.remaining > 0) {
      final start = split.frame * 2;
      final block = split.read(math.min(997, split.remaining));
      expect(block, orderedEquals(full.sublist(start, start + block.length)));
    }
  });

  test('stereo, panning and release survive a seek into a rest', () {
    CantusRenderer render(int pan) {
      final score = readMusicXml('''<score-partwise>
        <part-list><score-part id="P"><part-name>Vocal</part-name>
        <midi-instrument id="I"><midi-program>53</midi-program><pan>$pan</pan></midi-instrument>
        </score-part></part-list>
        <part id="P"><measure><attributes><divisions>1</divisions></attributes>
          <sound tempo="60"/>
          <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note>
          <note><rest/><duration>3</duration></note>
        </measure></part></score-partwise>''');
      return CantusRenderer(
        CantusController(score),
        sampleRate: 22050,
        ambience: 0,
      );
    }

    final renderer = render(0);
    final all = renderer.open().read(renderer.frameCount);
    final tail = renderer.open(startFrame: 33075).read(1024);
    expect(tail, orderedEquals(all.sublist(66150, 66150 + 2048)));
    expect(tail.any((x) => x.abs() > .001), isTrue);
    expect(all.skip(3 * 22050 * 2).every((x) => x == 0), isTrue);
    final left = render(-90).open(startFrame: 11025).read(512);
    expect(left.any((x) => x.abs() > .01), isTrue);
    for (var i = 1; i < left.length; i += 2) {
      expect(left[i], 0);
    }
    expect(
      List.generate(
        512,
        (i) => all[22050 + 2 * i] - all[22051 + 2 * i],
      ).any((d) => d.abs() > .01),
      isTrue,
    );
  });
}
