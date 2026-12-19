import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

String _score({
  String up = '1',
  bool written = true,
  bool tempo = false,
  bool staggered = false,
}) {
  String part(String id, String pitch, int octave, String dots) =>
      '<part id="$id"><measure number="1">'
      '<attributes><divisions>1</divisions><key><fifths>-2</fifths></key>'
      '<time><beats>1</beats><beat-type>4</beat-type></time></attributes>'
      '${tempo ? '<sound tempo="100"/>' : ''}'
      '<note><pitch><step>$pitch</step><octave>$octave</octave></pitch>'
      '<duration>1</duration>'
      '${written ? '<notations print-object="no"><other-notation type="single">'
                'cantuskit:jianpu-octave=$dots</other-notation></notations>' : ''}'
      '<lyric number="1"><text>${staggered && id == 'low' ? 'one!' : 'one'}</text></lyric></note></measure></part>';
  return '<score-partwise>'
      '${written ? '<identification><miscellaneous>'
                '<miscellaneous-field name="cantuskit:jianpu-lyrics-after-part">middle</miscellaneous-field>'
                '<miscellaneous-field name="cantuskit:jianpu-source-unmarked-tempo">yes</miscellaneous-field>'
                '<miscellaneous-field name="cantuskit:jianpu-shared-lyrics-part">top</miscellaneous-field>'
                '</miscellaneous></identification>' : ''}'
      '${part('top', 'F', 4, '0')}${part('middle', 'D', 4, up)}'
      '${part('low', 'F', 3, '-2')}</score-partwise>';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hidden follow voice yields to a visible written lyric source', () {
    final score = readMusicXml(_score(staggered: true));
    final hidden = score.voices.singleWhere((v) => v.part == 'middle');
    final layout = JianpuLayout(
      score,
      width: 450,
      voices: score.voices.where((v) => v != hidden).toSet(),
      lyricVoice: hidden,
    );
    expect(layout.lyricVoice?.part, 'top');
    final words = layout.systems.single.hits.where((h) => h.lyricLine != null);
    expect(words.single.note.voice.part, 'top');
  });

  List<(String, int)> printed(JianpuLayout layout) => [
    for (final system in layout.systems)
      for (final hit in system.hits)
        if (hit.symbol case final s?) (hit.note.voice.part, s.octave),
  ];
  Iterable<Object> sounding(Score score) => Timeline(score).soundingNotes.map(
    (note) => (note.midi, note.attack.start, note.end, note.attack.lyric),
  );

  test('source dots, including explicit zero, do not modify playback', () {
    final source = readMusicXml(_score());
    final legacy = readMusicXml(_score(written: false));
    for (final width in [290.0, 900.0]) {
      final auto = JianpuLayout(source, width: width);
      expect(printed(auto), [('top', 0), ('middle', 1), ('low', -2)]);
      expect(printed(JianpuLayout(legacy, width: width)), [
        ('top', -1),
        ('middle', -1),
        ('low', -2),
      ]);
      expect(
        printed(
          JianpuLayout(
            source,
            width: width,
            style: const JianpuStyle(octaveShift: 1),
          ),
        ),
        [('top', 1), ('middle', 2), ('low', -1)],
      );
      final hits = auto.systems.expand((sys) => sys.hits);
      final byPart = {
        for (final h in hits.where((h) => h.symbol != null))
          h.note.voice.part: h.rect.center.dy,
      };
      final lyric = hits.singleWhere((h) => h.lyricLine != null).rect.center.dy;
      expect(lyric, greaterThan(byPart['middle']!));
      expect(lyric, lessThan(byPart['low']!));
      final subset = JianpuLayout(
        source,
        width: width,
        voices: source.voices.where((v) => v.part != 'middle').toSet(),
      );
      final subsetHits = subset.systems.expand((sys) => sys.hits);
      expect(
        subsetHits.singleWhere((h) => h.lyricLine != null).rect.center.dy,
        greaterThan(
          subsetHits
              .singleWhere(
                (h) => h.symbol != null && h.note.voice.part == 'low',
              )
              .rect
              .center
              .dy,
        ),
      );
    }
    expect(sounding(source), sounding(legacy));
    expect(Timeline(source).visits, Timeline(legacy).visits);
    expect(source.measures.first.tempo, 120);
    expect(JianpuView(score: source).header(290).showTempo, isFalse);
    expect(StaffView(score: source).header(290).showTempo, isTrue);
    expect(JianpuView(score: legacy).header(290).showTempo, isTrue);
    final markedTempo = readMusicXml(_score(tempo: true));
    expect(markedTempo.measures.first.tempo, 100);
    expect(JianpuView(score: markedTempo).header(290).showTempo, isTrue);
  });

  test('explicit shared printed source may differ from practice anchors', () {
    final source = readMusicXml(_score(staggered: true));
    final layout = JianpuLayout(source, width: 450);
    expect(layout.lyricVoice?.part, 'top');
    final hits = layout.systems.single.hits;
    final shared = hits.singleWhere((h) => h.lyricLine != null);
    expect(shared.note.voice.part, 'top');
    expect(
      shared.rect.center.dy,
      greaterThan(
        hits.firstWhere((h) => h.note.voice.part == 'middle').rect.center.dy,
      ),
    );
    expect(
      JianpuLayout(
        source,
        width: 450,
        lyricMode: JianpuLyricMode.perVoice,
      ).systems.single.hits.where((h) => h.lyricLine != null),
      hasLength(3),
    );
    expect(Timeline(source).events.last.lyric, 'one!');
  });

  test('reused measure geometry keeps each printed octave', () {
    final xml = StringBuffer('<score-partwise><part id="only">');
    for (var i = 0; i < 30; i++) {
      xml.write('<measure number="${i + 1}">');
      if (i == 0) {
        xml.write(
          '<attributes><divisions>1</divisions>'
          '<time><beats>1</beats><beat-type>4</beat-type></time></attributes>',
        );
      }
      xml.write(
        '<note><pitch><step>C</step><octave>4</octave></pitch>'
        '<duration>1</duration><notations><other-notation type="single">'
        'cantuskit:jianpu-octave=${i % 2}'
        '</other-notation></notations></note></measure>',
      );
    }
    xml.write('</part></score-partwise>');
    final score = readMusicXml(xml.toString());
    final symbols = printed(JianpuLayout(score, width: 370));
    expect(symbols.map((sym) => sym.$2), List.generate(30, (i) => i % 2));
  });

  test('malformed or duplicate source metadata never changes playback', () {
    final bad = _score(up: '999');
    final dup = _score().replaceFirst(
      'cantuskit:jianpu-octave=1</other-notation>',
      'cantuskit:jianpu-octave=1</other-notation>'
          '<other-notation type="single">cantuskit:jianpu-octave=0</other-notation>',
    );
    for (final xml in [bad, dup]) {
      final score = readMusicXml(xml);
      expect(score.diagnostics.single.feature, 'jianpu-octave');
      expect(printed(JianpuLayout(score, width: 290))[1], ('middle', -1));
      expect(sounding(score), sounding(readMusicXml(_score())));
    }
  });
}
